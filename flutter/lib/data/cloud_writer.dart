// The write side of the cloud, and what it is allowed to touch.
import '../core/customers.dart';
import '../core/js.dart';

const writableCollections = {'pharmacy_invoices', 'pharmacy_moves', 'pharmacy_stock', 'pharmacy_products', 'pharmacy_log'};

/// Throws unless [path] is one document of a writable collection. Ids starting
/// with `_` are settings documents and are never written.
void checkWritePath(String path) {
  final parts = path.split('/');
  if (parts.length != 2 || !writableCollections.contains(parts[0]) || parts[1].isEmpty || parts[1].startsWith('_')) {
    throw ArgumentError('write refused: $path');
  }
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

abstract class CloudWriter {
  /// One payment on one invoice, in one transaction: applied once per `pid`.
  /// Throws RemoteError.
  Future<PayResult> commitPayment(String invId, Json pay);

  /// One WriteBatch. Completes when the server has accepted it, which may be
  /// long after the call when there is no network. Throws RemoteError.
  Future<void> commit(List<Map<String, dynamic>> writes);
}
