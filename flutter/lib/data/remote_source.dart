// Read-only view of the cloud. There are deliberately no write methods.
import '../core/js.dart';

class RemoteDoc {
  RemoteDoc(this.id, this.data);
  final String id;

  /// JSON-safe fields; `_su` is milliseconds since epoch.
  final Json data;
}

class RemoteChange {
  RemoteChange(this.doc, {this.removed = false});
  final RemoteDoc doc;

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

  /// Live documents with `_su` greater than [sinceMs].
  Stream<RemoteSnapshot> watchSince(String collection, int sinceMs);

  Stream<Json?> watchDoc(String collection, String id);
}

abstract class AuthSource {
  Stream<String?> get uidChanges;
  Future<void> signIn(String email, String password);
  Future<void> signOut();
}
