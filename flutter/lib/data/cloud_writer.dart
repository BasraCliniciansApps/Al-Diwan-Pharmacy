// The write side of the cloud, and what it is allowed to touch.
import '../core/customers.dart';
import '../core/js.dart';
import '../core/list_edits.dart';
import '../core/list_pay.dart';
import '../core/missed.dart';
import '../core/roles.dart';

export '../core/missed.dart' show checkMissed;

const writableCollections = {'pharmacy_invoices', 'pharmacy_moves', 'pharmacy_stock', 'pharmacy_products', 'pharmacy_log'};

/// Throws unless [path] is one document of a writable collection. Ids starting
/// with `_` are settings documents and are never written.
void checkWritePath(String path) {
  final parts = path.split('/');
  if (parts.length != 2 || !writableCollections.contains(parts[0]) || parts[1].isEmpty || parts[1].startsWith('_')) {
    throw ArgumentError('write refused: $path');
  }
}

/// invoice.js deleteInvoicePermanently: cancelled invoices only, by the manager
/// or by their author with «حذف الفواتير».
void checkInvoiceDelete(Role by, Json invoice) {
  final id = str(invoice['id']);
  if (id.isEmpty || id.contains('/') || id.startsWith('_')) throw ArgumentError('delete refused: $id');
  if (!(by.owner || (by.can('deleteOwn') && invoice['byUid'] == by.uid))) throw StateError('forbidden');
  if (invoice['cancelled'] != true) throw StateError('not cancelled');
}

const _sharedFields = {
  'invMeta': {'addr', 'phone', 'lic', 'exp', 'cl', 'ret', 'foot'},
  'scan': {'posCount'},
};

/// The two settings maps of `pharmacy/metadata` this app may change, and only
/// these keys of them: the manager.
void checkShared(Role by, String field, Json changes) {
  final allowed = _sharedFields[field];
  final ok = by.owner &&
      by.uid == ownerUid &&
      allowed != null &&
      changes.isNotEmpty &&
      changes.keys.every(allowed.contains) &&
      changes.values.every((v) => field == 'scan' ? v is bool : v is String && v.length <= 300);
  if (!ok) throw ArgumentError('write refused: setting $field');
}

/// roundex.js rnAdd / rnRemove: the manager.
void checkNoRound(Role by, int pid) {
  if (!by.owner || by.uid != ownerUid || pid <= 0) throw ArgumentError('write refused: noRound $pid');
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

const _purchaseProductFields = {'price', 'pricing', 'subCount', 'subPrice', 'subManual', 'subType', 'arch', 'inStock', 'dlim', 'noExp', 'mt', 'metaUpdatedAt', '_su'};
const _purchaseStockFields = {'id', 'qty', 'costPrice', 'markupPct', 'lastPurchase', 'expiryDates', 'expiryDate', 'bt', '_su'};
const _purchaseCostFields = {'id', 'costPrice', 'lastPurchase', 'markupPct', '_su'};
const _listFields = {'id', 'seq', 'stmt', 'useEntry', 'cash', 'supplier', 'no', 'date', 'items', 'returnAmt', 'paid', 'payments', 'notes', 'cancelled', 'createdTs', '_u', '_su'};

/// Everything a NEW purchase list may write: the manager, the list and a new
/// supplier created whole, and named fields of its items. [reads] are the
/// documents the transaction looked at: what is created must be among them.
void checkPurchaseWrites(Role by, List<String> reads, List<Map<String, dynamic>> writes) {
  Never no(String what) => throw ArgumentError('write refused: purchase $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  final lists = <String>{};
  for (final w in writes) {
    final path = w['path'] as String, m = w['m'];
    final data = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    if (parts.length != 2) no(path);
    final collection = parts[0], id = parts[1];
    bool only(Set<String> fields) => data.keys.every(fields.contains);
    final number = RegExp(r'^\d+$').hasMatch(id);
    final ok = switch (collection) {
      'pharmacy_purchases' => RegExp(r'^pu[a-z0-9]{6,}$').hasMatch(id) &&
          reads.contains(path) &&
          lists.add(id) &&
          // a new list whole; an edited one by what changed (puEdit)
          ((m == 'set' && data['id'] == id && only(_listFields)) || (m == 'update' && !data.containsKey('id') && only({..._listFields, 'editedAt', 'bonusOnly', 'autoBonus'}))),
      'pharmacy_suppliers' => m == 'set' && RegExp(r'^s\d{10,20}$').hasMatch(id) && data['id'] == id && only(const {'id', 'name', 'phone', '_su'}) && reads.contains(path),
      'pharmacy_products' => m == 'update' && number && only(_purchaseProductFields),
      'pharmacy_stock' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseStockFields),
      'pharmacy_cost' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseCostFields),
      'pharmacy_moves' => m == 'set' && id.startsWith('pu:pu') && data['kind'] == 'purchase' && id.split('#')[0] == data['key'],
      'pharmacy_log' => m == 'set' && id.startsWith('pu_'),
      _ => false,
    };
    if (!ok) no(path);
  }
  if (lists.length != 1) no('without exactly one list');
}

/// A change to one saved list (core/list_edits.dart): the manager; the list
/// updated with its own fields, or deleted; a copy in the trash.
/// The writes of «سجل الطلبيات» (core/ledger.dart): a list's statement mark
/// or order, a ledger event's, or a month closed or opened.
void checkLedgerChange(Role by, List<Map<String, dynamic>> writes) {
  Never no(String what) => throw ArgumentError('write refused: ledger change $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (writes.isEmpty) no('with nothing');
  final ord = RegExp(r'^ord_[a-z]+$');
  // the stock may change only with one return deleted in the same writes
  final dels = [
    for (final w in writes)
      if ('${w['path']}'.startsWith('pharmacy_ledger/') && w['m'] == 'setMerge' && (w['data'] as Map)['del'] == true) '${w['path']}'.substring('pharmacy_ledger/'.length)
  ];
  final delRet = dels.length == 1 ? dels.single : null;
  // the stock changes only with that return's move, which keeps it from changing twice
  final stockWrites = writes.where((w) => RegExp(r'^pharmacy_(products|stock|cost)/').hasMatch('${w['path']}')).length;
  final moved = writes.where((w) => '${w['path']}'.startsWith('pharmacy_moves/')).length;
  if (stockWrites > 0 && (delRet == null || moved == 0)) no('the stock without its move');
  for (final w in writes) {
    final path = w['path'] as String, m = w['m'];
    final data = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    final id = parts.length == 2 ? parts[1] : '';
    bool fields(Set<String> also) => data.isNotEmpty && data.keys.every((k) => also.contains(k) || ord.hasMatch(k));
    final ok = switch (parts[0]) {
      'pharmacy_purchases' => m == 'update' &&
          isListId(id) &&
          fields({'stmt', '_u'}) &&
          (!data.containsKey('stmt') || data['stmt'] is bool) &&
          data['_u'] is String &&
          data.entries.every((e) => !ord.hasMatch(e.key) || e.value is int),
      // a whole close event: every field it needs, nothing else
      'pharmacy_ledger' when id.startsWith('close-') => m == 'set' &&
          RegExp(r'^\d{4}-\d{2}$').hasMatch('${data['month']}') &&
          id == 'close-${data['month']}' &&
          data['id'] == id &&
          data['kind'] == 'close' &&
          data['del'] is bool &&
          ['date', 'createdTs', 'upd', '_u'].every((k) => data[k] is String && (data[k] as String).isNotEmpty) &&
          (data['del'] == true) == (data['delAt'] is String && data['delBy'] is String) &&
          data.keys.every({'id', 'kind', 'month', 'date', 'del', 'createdTs', 'upd', '_u', 'delAt', 'delBy'}.contains),
      // a mark or a place on an event already there; a return's credit note,
      // its month, its edit (ledger.js lgSetCn, lgSetDeduct, lgEditRet) or its deletion
      'pharmacy_ledger' => m == 'setMerge' &&
          RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]*$').hasMatch(id) &&
          !id.startsWith('close-') &&
          fields({'stmt', 'upd', '_u', ..._retText, 'amount', 'mode', 'del'}) &&
          (!data.containsKey('stmt') || data['stmt'] is bool) &&
          _retText.every((k) => !data.containsKey(k) || data[k] is String) &&
          (!data.containsKey('amount') || (data['amount'] is num && (data['amount'] as num) > 0)) &&
          (!data.containsKey('mode') || data['mode'] == 'net' || data['mode'] == 'unrec') &&
          (!data.containsKey('del') || (data['del'] == true && data['delAt'] is String && data['delBy'] is String)) &&
          data['upd'] is String &&
          data['_u'] == data['upd'] &&
          data.entries.every((e) => !ord.hasMatch(e.key) || e.value is int),
      // a deleted return's items back in the stock (core/list_stock.dart planRetDeleteStock)
      // quantities only: nothing of the price
      'pharmacy_products' => delRet != null && m == 'update' && RegExp(r'^\d+$').hasMatch(id) && data.keys.every(const {'inStock', 'dlim', 'noExp', 'mt', 'metaUpdatedAt', '_su'}.contains),
      'pharmacy_stock' => delRet != null && m == 'setMerge' && RegExp(r'^\d+$').hasMatch(id) && '${data['id']}' == id && data.keys.every(_purchaseStockFields.contains),
      'pharmacy_cost' => delRet != null && m == 'setMerge' && RegExp(r'^\d+$').hasMatch(id) && '${data['id']}' == id && data.keys.every(_purchaseCostFields.contains),
      'pharmacy_moves' => delRet != null && m == 'set' && data['kind'] == 'lgdel' && data['key'] == 'lgdel:$delRet' && data['inv'] == delRet && id.split('#')[0] == data['key'],
      _ => false,
    };
    if (!ok) no(path);
  }
}

const _retText = {'cnNo', 'cnDate', 'deductMonth', 'date', 'reason', 'note', 'delAt', 'delBy'};

void checkListChange(Role by, String listId, List<Map<String, dynamic>> writes) {
  Never no(String what) => throw ArgumentError('write refused: list change $what');
  if (!by.owner || by.uid != ownerUid) no('by another account');
  if (!isListId(listId)) no(listId);
  var touched = 0;
  for (final w in writes) {
    final path = w['path'] as String, m = w['m'];
    final data = (w['data'] as Map).cast<String, dynamic>();
    final parts = path.split('/');
    final id = parts.length == 2 ? parts[1] : '';
    final number = RegExp(r'^\d+$').hasMatch(id);
    bool only(Set<String> fields) => data.keys.every(fields.contains);
    final ok = switch (parts[0]) {
      _ when path == listPath(listId) => (m == 'update' && data.keys.every({..._listFields, 'cancelledAt'}.contains) && !data.containsKey('id')) || (m == 'delete' && data.isEmpty),
      _ when path == 'pharmacy_trash/purchase_$listId' => m == 'set' && data['id'] == 'purchase_$listId' && data['kind'] == 'purchase',
      // cancelling the list or adding its lines (core/list_stock.dart): its items' stock
      'pharmacy_products' => m == 'update' && number && only(_purchaseProductFields),
      'pharmacy_stock' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseStockFields),
      'pharmacy_cost' => m == 'setMerge' && number && '${data['id']}' == id && only(_purchaseCostFields),
      'pharmacy_moves' => m == 'set' &&
          id.split('#')[0] == data['key'] &&
          data['inv'] == listId &&
          ((data['kind'] == 'pucancel' && data['key'] == 'pu:$listId:cancel') || (data['kind'] == 'puapply' && '${data['key']}'.startsWith('puapply:$listId:'))),
      'pharmacy_log' => m == 'set' && id.startsWith('pa_${listId}_'),
      _ => false,
    };
    if (!ok) no(path);
    if (path == listPath(listId)) touched++;
  }
  if (touched != 1) no('without the list once');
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
  /// Merges [changes] into one settings map of `pharmacy/metadata` and returns
  /// the map as written.
  Future<Json> commitShared(Role by, String field, Json changes);

  /// Marks an item as kept out of «تسوية السعر», or removes the mark.
  Future<void> commitNoRound(Role by, int pid, bool on, int mt);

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

  /// A new purchase list in ONE transaction: [reads] are read, then what
  /// [plan] returns is written (checked by [checkPurchaseWrites]), or nothing.
  /// Throws what [plan] throws, or RemoteError.
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan);

  /// A change to one saved list in ONE transaction: [reads] are read, then
  /// what [plan] returns is written (checked by [checkListChange]), or
  /// nothing. Throws what [plan] throws (ListRefused), or RemoteError.
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan);

  /// Creates one «لم تجد المادة؟» request under its own id (never a second
  /// one). Throws RemoteError.
  Future<void> commitMissed(Role by, Json request);

  /// Hides a cancelled invoice for good, in ONE transaction that reads it
  /// first: [marks] on it, and a copy in the trash for whoever may write there.
  /// Throws RemoteError.
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks);

  /// One WriteBatch. Completes when the server has accepted it, which may be
  /// long after the call when there is no network. Throws RemoteError.
  Future<void> commit(List<Map<String, dynamic>> writes);
}
