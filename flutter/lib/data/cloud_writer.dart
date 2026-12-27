// The write side of the cloud, and what it is allowed to touch.
import '../core/customers.dart';
import '../core/js.dart';
import '../core/list_pay.dart';
import '../core/roles.dart';

const writableCollections = {'pharmacy_invoices', 'pharmacy_moves', 'pharmacy_stock', 'pharmacy_products', 'pharmacy_log'};

/// Throws unless [path] is one document of a writable collection. Ids starting
/// with `_` are settings documents and are never written.
void checkWritePath(String path) {
  final parts = path.split('/');
  if (parts.length != 2 || !writableCollections.contains(parts[0]) || parts[1].isEmpty || parts[1].startsWith('_')) {
    throw ArgumentError('write refused: $path');
  }
}

const _supplierPayFields = {'id', 'kind', 'createdTs', 'supplier', 'date', 'gross', 'pct', 'disc', 'net', 'by', 'no', 'note', 'stmt', 'upd', '_u'};

/// The only ledger document this app writes: a NEW supplier payment by the
/// manager. The ledger is not a writable collection for anything else.
void checkSupplierPay(Role by, Json pay) {
  num n(String k) => pay[k] is num && (pay[k] as num).isFinite ? pay[k] as num : double.nan;
  final ok = by.owner &&
      by.uid == ownerUid &&
      pay.keys.toSet().difference(_supplierPayFields).isEmpty &&
      pay.length == _supplierPayFields.length &&
      pay['id'] is String &&
      RegExp(r'^lg\d{10,16}$').hasMatch(pay['id'] as String) &&
      pay['kind'] == 'pay' &&
      pay['supplier'] is String &&
      (pay['supplier'] as String).trim().isNotEmpty &&
      pay['date'] is String &&
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(pay['date'] as String) &&
      n('net') > 0 &&
      n('disc') >= 0 &&
      (n('gross') - n('net') - n('disc')).abs() < 1e-6 &&
      const ['accounts', 'me'].contains(pay['by']) &&
      pay['stmt'] is bool;
  if (!ok) throw ArgumentError('write refused: supplier payment');
}

/// «تسديد» on purchase lists: the manager, one payment id, positive amounts on
/// named lists. What is written is decided by [listPayDecision].
void checkListPay(Role by, Json pay) {
  final parts = pay['parts'];
  final ids = <String>{};
  final ok = by.owner &&
      by.uid == ownerUid &&
      pay['pid'] is String &&
      RegExp(r'^m-\d{10,16}-[a-z0-9]{4,}$').hasMatch(pay['pid'] as String) &&
      pay['at'] is String &&
      RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(pay['at'] as String) &&
      parts is List &&
      parts.isNotEmpty &&
      parts.length <= maxPayLists &&
      parts.every((p) =>
          p is Map &&
          p['id'] is String &&
          (p['id'] as String).isNotEmpty &&
          !(p['id'] as String).contains('/') &&
          !(p['id'] as String).startsWith('_') &&
          ids.add(p['id'] as String) &&
          p['amount'] is num &&
          (p['amount'] as num).isFinite &&
          (p['amount'] as num) > 0);
  if (!ok) throw ArgumentError('write refused: list payment');
}

/// What happened to one debt payment.
enum PayOutcome { applied, duplicate, cancelled, missing }

class PayResult {
  PayResult(this.outcome, [this.invoice]);
  final PayOutcome outcome;

  /// The invoice as it is after the call (null: gone), without `_su`.
  final Json? invoice;
}

/// The decision made inside the payment transaction, on the server's copy.
PayOutcome payDecision(Json? invoice, Object? pid) {
  if (invoice == null) return PayOutcome.missing;
  if (hasPid(invoice, pid)) return PayOutcome.duplicate;
  if (invoice['deleted'] == true) return PayOutcome.missing;
  if (truthy(invoice['cancelled'])) return PayOutcome.cancelled;
  return PayOutcome.applied;
}

/// Works out the writes of an edit from the server's copies, read by path
/// inside the transaction (null: missing). Throws to refuse; may run again.
typedef EditPlan = List<Map<String, dynamic>> Function(Map<String, Json?> docs);

abstract class CloudWriter {
  /// One edit of an issued invoice in one transaction: all of [reads] are
  /// read, then what [plan] returns is written, or nothing. Throws what [plan]
  /// throws, or RemoteError.
  Future<void> commitEdit(List<String> reads, EditPlan plan);

  /// One payment on one invoice, in one transaction: applied once per `pid`.
  /// Throws RemoteError.
  Future<PayResult> commitPayment(String invId, Json pay);

  /// Creates one supplier payment in the ledger, in one transaction, only if
  /// no document has its id. False: it was already there. Throws RemoteError.
  Future<bool> commitSupplierPay(Role by, Json pay);

  /// One payment over one or more purchase lists, in one transaction: each
  /// gets `paid`, `payments`, `_u` and `_su` changed and nothing else, or none
  /// does. Throws RemoteError.
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked);

  /// One WriteBatch. Completes when the server has accepted it, which may be
  /// long after the call when there is no network. Throws RemoteError.
  Future<void> commit(List<Map<String, dynamic>> writes);
}
