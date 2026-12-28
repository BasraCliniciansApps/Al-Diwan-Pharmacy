// The read side of the cloud. Writing is a separate interface (cloud_writer.dart).
import '../core/js.dart';

class RemoteDoc {
  RemoteDoc(this.id, this.data);
  final String id;

  /// JSON-safe fields; `_su` is milliseconds since epoch.
  final Json data;
}

class RemoteChange {
  RemoteChange(this.doc, {this.removed = false, this.pending = false});
  final RemoteDoc doc;

  /// This device's own write, not yet confirmed by the server.
  final bool pending;

  /// Left the filtered query. NOT the same as deleted.
  final bool removed;
}

class RemoteSnapshot {
  RemoteSnapshot(this.changes, {this.fromCache = false});
  final List<RemoteChange> changes;
  final bool fromCache;
}

class RemoteError implements Exception {
  RemoteError(this.code, [this.message = '']);
  final String code;
  final String message;
  bool get isPermission => code == 'permission-denied';
  @override
  String toString() => 'RemoteError($code) $message';
}

abstract class RemoteSource {
  /// Server read; null when the document does not exist.
  Future<Json?> getDoc(String collection, String id);

  /// Server read of one page ordered by document id.
  Future<List<RemoteDoc>> fetchPage(String collection, String? afterId, int limit);

  /// Server read of the documents whose [field] equals [value].
  Future<List<RemoteDoc>> fetchWhere(String collection, String field, Object value);

  /// Server read of documents with `_su` greater than [sinceMs].
  Future<List<RemoteDoc>> fetchSince(String collection, int sinceMs);

  /// Live documents with `_su` greater than [sinceMs].
  Stream<RemoteSnapshot> watchSince(String collection, int sinceMs);

  Stream<Json?> watchDoc(String collection, String id);

  /// The newest `_su` in [collection] (0: none), one document read.
  Future<int> latestSu(String collection);

  /// Server read of invoices: one user's own, or the newest [limit] of all.
  Future<List<RemoteDoc>> fetchInvoices({String? byUid, int limit = 300});

  /// invEnsureSince: server read of every invoice dated [from] or later.
  Future<List<RemoteDoc>> fetchInvoicesSince(String from);

  /// Server read of the stock movements with `ts` [since] or later.
  Future<List<RemoteDoc>> fetchMovesSince(String since);
}

abstract class AuthSource {
  Stream<String?> get uidChanges;

  /// Signed-in e-mail (the web's activity log names people by it).
  String? get email;
  Future<void> signIn(String email, String password);
  Future<void> signOut();
}
