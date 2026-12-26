// The only file that writes to the cloud. One method: commit one batch.
import 'package:cloud_firestore/cloud_firestore.dart';

import 'cloud_writer.dart';
import 'remote_source.dart';

class FirestoreWriter implements CloudWriter {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  static Object? _value(Object? v) {
    if (v is Map) {
      if (v.containsKey(r'$inc')) return FieldValue.increment(v[r'$inc'] as num);
      if (v.containsKey(r'$serverTs')) return FieldValue.serverTimestamp();
      if (v.containsKey(r'$del')) return FieldValue.delete();
      return <String, dynamic>{for (final e in v.entries) '${e.key}': _value(e.value)};
    }
    if (v is List) return [for (final x in v) _value(x)];
    return v;
  }

  @override
  Future<void> commit(List<Map<String, dynamic>> writes) async {
    final batch = _db.batch();
    for (final w in writes) {
      final path = w['path'] as String;
      checkWritePath(path);
      final ref = _db.doc(path);
      final data = <String, dynamic>{for (final e in (w['data'] as Map).entries) '${e.key}': _value(e.value)};
      switch (w['m']) {
        case 'set':
          batch.set(ref, data);
        case 'setMerge':
          batch.set(ref, data, SetOptions(merge: true));
        case 'update':
          batch.update(ref, data);
        default:
          throw ArgumentError('unknown write ${w['m']}');
      }
    }
    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    }
  }
}
