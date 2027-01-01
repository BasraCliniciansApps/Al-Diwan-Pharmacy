// «المصروفات» with or without a connection: what is saved is kept on the phone
// first, shown at once, and sent in the background (expense_write.dart) in the
// order it was made. The records read last are kept too, so the screen opens
// offline.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'expense_write.dart';
import 'local_db.dart';
import 'remote_source.dart';

class ExpenseStore {
  ExpenseStore({required this.db, required this.remote, required this.writer, required this.role, required this.enabled, required this.onChanged, this.retryDelay = const Duration(seconds: 30)});
  final LocalDb db;
  final RemoteSource remote;
  final CloudWriter writer;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;
  final void Function() onChanged;
  final Duration retryDelay;

  static const _waitingKey = 'expenses_waiting', _cacheKey = 'expenses_cache';

  /// [{uid, doc}], oldest first. Survives logout, like the outbox.
  List<Json> waiting = [];

  /// The records as the server had them; null: never read on this phone.
  Map<String, Json>? _server;

  /// The server refused the oldest one waiting.
  bool refused = false;
  Timer? _retry;
  Future<void>? _sending;
  bool _closed = false;

  Future<void> load() async {
    final w = await db.getDevice(_waitingKey);
    waiting = w == null || w.isEmpty ? [] : [for (final x in jsonDecode(w) as List) (x as Map).cast<String, dynamic>()];
    final c = await db.getDevice(_cacheKey);
    _server = c == null || c.isEmpty ? null : {for (final x in jsonDecode(c) as List) '${(x as Map)['id']}': x.cast<String, dynamic>()};
  }

  Iterable<Json> get _mine => waiting.where((w) => w['uid'] == role()?.uid);

  /// How many of this account's changes the server does not have yet.
  int get unsent => _mine.length;

  /// What the screen shows: the server's records with what waits laid over
  /// them. Null: nothing to show yet.
  List<Json>? get records {
    if (role()?.owner != true) return null;
    if (_server == null && unsent == 0) return null;
    final out = <String, Json>{...?_server};
    for (final w in _mine) {
      final doc = (w['doc'] as Map).cast<String, dynamic>();
      out['${doc['id']}'] = {...?out['${doc['id']}'], ...doc};
    }
    return out.values.toList();
  }

  Future<void> _keepWaiting() => db.setDevice(_waitingKey, jsonEncode(waiting));
  Future<void> _keepServer() => db.setDevice(_cacheKey, _server == null ? '' : jsonEncode(_server!.values.toList()));

  /// Reads the server's records. False: no answer, what is on the phone stays.
  Future<bool> refresh() async {
    if (role()?.owner != true) return false;
    try {
      final out = <String, Json>{};
      String? after;
      while (true) {
        final page = await remote.fetchPage('pharmacy_expenses', after, 500).timeout(const Duration(seconds: 15));
        for (final d in page) {
          out[d.id] = {...d.data, 'id': d.id};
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

  /// Keeps one change and starts sending; it does not wait for the server.
  /// Throws while writing is off or for what may not be written.
  Future<void> put(Json doc) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkExpense(me, doc);
    waiting = [...waiting, {'uid': me.uid, 'doc': doc}];
    await _keepWaiting();
    onChanged();
    unawaited(send());
  }

  /// Sends what waits, oldest first, until one does not go.
  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    _retry?.cancel();
    var sent = false;
    while (!_closed) {
      final me = role();
      final next = _mine.firstOrNull;
      if (me == null || next == null || !enabled()) break;
      final doc = (next['doc'] as Map).cast<String, dynamic>();
      try {
        final done = await saveExpense(writer: writer, enabled: enabled, by: me, expense: doc);
        final id = '${doc['id']}';
        // false: saved before, or deleted on another device; the next read says which
        if (done) (_server ??= {})[id] = {...?_server?[id], ...doc};
        waiting = [for (final w in waiting) if (!identical(w, next)) w];
        refused = false;
        sent = true;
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
    if (sent) onChanged();
  }

  /// Signed out: the records leave the phone, what waits stays.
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
