// «المتابعات» with or without a connection: a change is kept on the phone, shown
// at once and sent in the background in the order it was made. The records read
// last are kept too, so the screen opens offline.
import 'dart:async';
import 'dart:convert';

import '../core/followups.dart';
import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

class FollowStore {
  FollowStore({required this.db, required this.remote, required this.writer, required this.role, required this.enabled, required this.onChanged, this.retryDelay = const Duration(seconds: 30)});
  final LocalDb db;
  final RemoteSource remote;
  final CloudWriter writer;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;
  final void Function() onChanged;
  final Duration retryDelay;

  static const _waitingKey = 'followups_waiting', _cacheKey = 'followups_cache';

  /// [{uid, doc} or {uid, del: id}], oldest first. Survives logout.
  List<Json> waiting = [];

  /// The records as the server had them; null: never read on this phone.
  Map<String, Json>? _server;
  bool refused = false;
  Timer? _retry;
  Future<void>? _sending;
  bool _closed = false;

  bool get _may => role()?.owner == true || role()?.can('followups') == true;

  Future<void> load() async {
    final w = await db.getDevice(_waitingKey);
    waiting = w == null || w.isEmpty ? [] : [for (final x in jsonDecode(w) as List) (x as Map).cast<String, dynamic>()];
    final c = await db.getDevice(_cacheKey);
    _server = c == null || c.isEmpty ? null : {for (final x in jsonDecode(c) as List) '${(x as Map)['id']}': x.cast<String, dynamic>()};
  }

  Iterable<Json> get _mine => waiting.where((w) => w['uid'] == role()?.uid);
  int get unsent => _mine.length;

  /// The server's records with what waits laid over them.
  List<Json> get records {
    if (!_may) return const [];
    final out = <String, Json>{...?_server};
    for (final w in _mine) {
      if (w['del'] != null) {
        out.remove(w['del']);
      } else {
        final doc = (w['doc'] as Map).cast<String, dynamic>();
        out['${doc['id']}'] = doc;
      }
    }
    return fuSorted(out.values);
  }

  Future<void> _keepWaiting() => db.setDevice(_waitingKey, jsonEncode(waiting));
  Future<void> _keepServer() => db.setDevice(_cacheKey, _server == null ? '' : jsonEncode(_server!.values.toList()));

  /// False: no answer, what is on the phone stays.
  Future<bool> refresh() async {
    if (!_may) return false;
    try {
      final out = <String, Json>{};
      String? after;
      while (true) {
        final page = await remote.fetchPage('pharmacy_followups', after, 500).timeout(const Duration(seconds: 15));
        for (final d in page) {
          out[d.id] = {...d.data, 'id': d.id}..remove('_su');
        }
        if (page.length < 500) break;
        after = page.last.id;
      }
      _server = out;
      await _keepServer();
      onChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _add(Json entry) async {
    waiting = [...waiting, entry];
    await _keepWaiting();
    onChanged();
    unawaited(send());
  }

  /// Throws while writing is off or for what may not be written.
  Future<void> put(Json doc, {required bool create}) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkFollowup(me, doc);
    await _add({'uid': me.uid, 'doc': doc, 'create': create});
  }

  Future<void> delete(String id) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkFollowupDelete(me, id);
    await _add({'uid': me.uid, 'del': id});
  }

  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    _retry?.cancel();
    while (!_closed) {
      final me = role();
      final next = _mine.firstOrNull;
      if (me == null || next == null || !enabled()) break;
      try {
        final del = next['del'] as String?;
        if (del != null) {
          await writer.deleteFollowup(me, del);
          _server?.remove(del);
        } else {
          final doc = (next['doc'] as Map).cast<String, dynamic>();
          // false: deleted or changed later on another device
          if (await writer.commitFollowup(me, doc, create: next['create'] == true)) (_server ??= {})['${doc['id']}'] = doc;
        }
        waiting = [for (final w in waiting) if (!identical(w, next)) w];
        refused = false;
        await _keepServer();
        await _keepWaiting();
        onChanged();
      } catch (e) {
        refused = e is RemoteError && e.code == 'permission-denied';
        onChanged();
        break;
      }
    }
    if (!_closed && unsent > 0) _retry = Timer(retryDelay, () => unawaited(send()));
  }

  Future<void> forget() async {
    _retry?.cancel();
    _server = null;
    refused = false;
    await _keepServer();
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }
}
