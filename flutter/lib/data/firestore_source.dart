// Reads only: CI rejects any writing call here.
import 'package:cloud_firestore/cloud_firestore.dart';

import '../core/js.dart';
import 'remote_source.dart';

class FirestoreSource implements RemoteSource {
  FirestoreSource() {
    // Our SQLite database is the only local store.
    _db.settings = const Settings(persistenceEnabled: false);
  }

  final FirebaseFirestore _db = FirebaseFirestore.instance;
  static const _server = GetOptions(source: Source.server);

  static Object? _safe(Object? v) {
    if (v is Timestamp) return v.millisecondsSinceEpoch;
    if (v is double) return v.isFinite ? v : null;
    if (v == null || v is num || v is String || v is bool) return v;
    if (v is Map) return {for (final e in v.entries) '${e.key}': _safe(e.value)};
    if (v is List) return [for (final x in v) _safe(x)];
    return v.toString();
  }

  /// JSON-safe fields of one document.
  static Json jsonOf(Map<String, dynamic> m) => {for (final e in m.entries) e.key: _safe(e.value)};

  RemoteError _err(Object e) => e is RemoteError
      ? e
      : e is FirebaseException ? RemoteError(e.code, e.message ?? '') : RemoteError('unknown', '$e');

  @override
  Future<Json?> getDoc(String collection, String id) async {
    try {
      final d = await _db.collection(collection).doc(id).get(_server);
      // A write of this phone that the server has not accepted is laid over
      // its answer. It proves nothing: a move would look «there», a stock
      // count would include a sale twice. Ask again later.
      if (d.metadata.hasPendingWrites) throw RemoteError('unavailable', 'pending write');
      final data = d.data();
      return d.exists && data != null ? jsonOf(data) : null;
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Future<List<RemoteDoc>> fetchPage(String collection, String? afterId, int limit) async {
    try {
      var q = _db.collection(collection).orderBy(FieldPath.documentId).limit(limit);
      if (afterId != null) q = q.startAfter([afterId]);
      final s = await q.get(_server);
      return [for (final d in s.docs) RemoteDoc(d.id, jsonOf(d.data()))];
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Future<List<RemoteDoc>> fetchWhere(String collection, String field, Object value) async {
    try {
      final s = await _db.collection(collection).where(field, isEqualTo: value).get(_server);
      return [for (final d in s.docs) RemoteDoc(d.id, jsonOf(d.data()))];
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Future<List<RemoteDoc>> fetchSince(String collection, int sinceMs) async {
    try {
      final s = await _db.collection(collection).where('_su', isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(sinceMs)).get(_server);
      return [for (final d in s.docs) RemoteDoc(d.id, jsonOf(d.data()))];
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Stream<RemoteSnapshot> watchSince(String collection, int sinceMs) => _db
      .collection(collection)
      .where('_su', isGreaterThan: Timestamp.fromMillisecondsSinceEpoch(sinceMs))
      .snapshots(includeMetadataChanges: true)
      .map((s) => RemoteSnapshot(
            [
              for (final c in s.docChanges)
                RemoteChange(RemoteDoc(c.doc.id, jsonOf(c.doc.data() ?? const {})), removed: c.type == DocumentChangeType.removed, pending: c.doc.metadata.hasPendingWrites)
            ],
            fromCache: s.metadata.isFromCache,
          ))
      .handleError((Object e) => throw _err(e));

  @override
  Stream<Json?> watchDoc(String collection, String id) => _db.collection(collection).doc(id).snapshots(includeMetadataChanges: true).where((d) => !d.metadata.isFromCache).map((d) {
        final data = d.data();
        return data == null ? null : jsonOf(data);
      }).handleError((Object e) => throw _err(e));

  @override
  Future<int> latestSu(String collection) async {
    try {
      final s = await _db.collection(collection).orderBy('_su', descending: true).limit(1).get(_server);
      final v = s.docs.isEmpty ? null : s.docs.first.data()['_su'];
      return v is Timestamp ? v.millisecondsSinceEpoch : 0;
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Future<List<RemoteDoc>> fetchMovesSince(String since) async {
    try {
      final s = await _db.collection('pharmacy_moves').where('ts', isGreaterThanOrEqualTo: since).get(_server);
      return [for (final d in s.docs) RemoteDoc(d.id, jsonOf(d.data()))];
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Future<List<RemoteDoc>> fetchInvoicesSince(String from) async {
    try {
      final s = await _db.collection('pharmacy_invoices').where('date', isGreaterThanOrEqualTo: from).get(_server);
      return [for (final d in s.docs) RemoteDoc(d.id, jsonOf(d.data()))];
    } catch (e) {
      throw _err(e);
    }
  }

  @override
  Future<List<RemoteDoc>> fetchInvoices({String? byUid, int limit = 300}) async {
    try {
      final c = _db.collection('pharmacy_invoices');
      // own invoices: an equality filter only (no composite index needed)
      final q = byUid != null ? c.where('byUid', isEqualTo: byUid) : c.orderBy('date', descending: true).limit(limit);
      final s = await q.get(_server);
      return [for (final d in s.docs) RemoteDoc(d.id, jsonOf(d.data()))];
    } catch (e) {
      throw _err(e);
    }
  }
}
