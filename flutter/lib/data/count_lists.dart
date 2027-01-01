// The web's saved count lists and stock snapshots, read only, kept on the phone
// for use with no connection.
import 'dart:convert';

import '../core/js.dart';
import 'local_db.dart';
import 'remote_source.dart';

typedef SavedCounts = ({List<Json> lists, List<Json> snaps, bool fresh});

const _key = 'saved_counts';

List<Json> _maps(Object? v) => [for (final x in v is List ? v : const []) (x as Map).cast<String, dynamic>()];

Future<SavedCounts> cachedCounts(LocalDb db) async {
  final v = await db.getDevice(_key);
  final m = v == null || v.isEmpty ? const <String, dynamic>{} : jsonDecode(v) as Map<String, dynamic>;
  return (lists: _maps(m['lists']), snaps: _maps(m['snaps']), fresh: false);
}

/// From the server; what the phone kept when it does not answer.
Future<SavedCounts> readCounts(LocalDb db, RemoteSource remote) async {
  Future<List<Json>> all(String collection) async {
    final out = <Json>[];
    String? after;
    while (true) {
      final page = await remote.fetchPage(collection, after, 20).timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));
      out.addAll([for (final d in page) {...d.data, 'id': d.id}..remove('_su')]);
      if (page.length < 20) return out;
      after = page.last.id;
    }
  }

  try {
    final lists = await all('pharmacy_counts'), snaps = await all('pharmacy_snaps');
    await db.setDevice(_key, jsonEncode({'lists': lists, 'snaps': snaps}));
    return (lists: lists, snaps: snaps, fresh: true);
  } on RemoteError {
    return cachedCounts(db);
  }
}
