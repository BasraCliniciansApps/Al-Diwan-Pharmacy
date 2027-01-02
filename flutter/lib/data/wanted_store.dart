// «المطلوبة» with or without a connection: the requests read last are kept on
// the phone; a change or deletion shows at once and is sent in the background.
// New requests go through [MissedRequests].
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'missed.dart';
import 'remote_source.dart';

class WantedStore {
  WantedStore({required this.db, required this.remote, required this.writer, required this.missed, required this.role, required this.enabled, required this.onChanged, this.retryDelay = const Duration(seconds: 30)});
  final LocalDb db;
  final RemoteSource remote;
  final CloudWriter writer;
  final MissedRequests missed;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;
  final void Function() onChanged;
  final Duration retryDelay;

  static const _waitingKey = 'wanted_waiting', _cacheKey = 'wanted_cache';

  /// [{uid, rec} or {uid, del: id}], oldest first. Survives logout.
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

  /// The server's requests, the new ones still on the phone and the waiting
  /// changes laid over them; the newest first.
  List<Json> get records {
    final me = role()?.uid;
    final out = <String, Json>{if (_may) ...?_server};
    for (final w in missed.waiting.where((w) => w['uid'] == me)) {
      final rec = (w['rec'] as Map).cast<String, dynamic>();
      out['${rec['id']}'] = rec;
    }
    for (final w in _mine) {
      if (w['del'] != null) {
        out.remove(w['del']);
      } else {
        final rec = (w['rec'] as Map).cast<String, dynamic>();
        out['${rec['id']}'] = rec;
      }
    }
    return out.values.toList()
      ..sort((a, b) {
        final d = str(b['date']).compareTo(str(a['date']));
        return d != 0 ? d : str(b['ts']).compareTo(str(a['ts']));
      });
  }

  Future<void> _keepWaiting() => db.setDevice(_waitingKey, jsonEncode(waiting));
  Future<void> _keepServer() => db.setDevice(_cacheKey, _server == null ? '' : jsonEncode(_server!.values.toList()));

  /// A new request that reached the server.
  Future<void> sent(Json rec) async {
    (_server ??= {})['${rec['id']}'] = rec;
    await _keepServer();
  }

  /// False: no answer, what is on the phone stays.
  Future<bool> refresh() async {
    if (!_may) return false;
    try {
      final out = <String, Json>{};
      String? after;
      while (true) {
        final page = await remote.fetchPage('pharmacy_missed', after, 500).timeout(const Duration(seconds: 15));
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

  /// A changed request. Throws while writing is off or for what may not be written.
  Future<void> put(Json rec) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkWantedUpdate(me, rec);
    await _add({'uid': me.uid, 'rec': rec});
  }

  Future<void> delete(String id) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkWantedDelete(me, id);
    await _add({'uid': me.uid, 'del': id});
  }

  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    _retry?.cancel();
    while (!_closed) {
      final me = role();
      final next = _mine.firstOrNull;
      if (me == null || next == null || !enabled()) break;
      final del = next['del'] as String?;
      final rec = (next['rec'] as Map?)?.cast<String, dynamic>();
      final id = del ?? str(rec!['id']);
      // a request not sent yet goes up first, then what was done to it
      bool unsentNew() => missed.waiting.any((w) => (w['rec'] as Map)['id'] == id);
      if (unsentNew()) {
        await missed.flush();
        if (unsentNew()) break;
      }
      try {
        if (del != null) {
          await writer.deleteWanted(me, del);
          _server?.remove(del);
        } else {
          // false: deleted or changed later on another device
          if (await writer.commitWanted(me, rec!)) (_server ??= {})[id] = rec;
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
