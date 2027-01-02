// Sending «لم تجد المادة؟». Behind the write switch; a request that could not
// be sent stays on the phone and goes by itself later, under the same id, so it
// is never entered twice.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/missed.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

class MissedRequests {
  MissedRequests({required this.db, required this.writer, required this.role, required this.enabled, this.retryDelay = const Duration(seconds: 30)});
  final Duration retryDelay;
  Timer? _retry;
  Future<void>? _flushing;
  bool _closed = false;
  final LocalDb db;
  final CloudWriter writer;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;

  /// A request the server has now: what was read from it must show it too.
  Future<void> Function(Json rec)? onSent;

  /// Survives logout, like the outbox.
  static const _key = 'missed_requests';

  /// [{uid, rec, sent}]; sent: a write left and no answer came.
  List<Json> waiting = [];

  Future<void> load() async {
    final v = await db.getDevice(_key);
    waiting = v == null || v.isEmpty ? [] : [for (final x in jsonDecode(v) as List) (x as Map).cast<String, dynamic>()];
  }

  Future<void> _keep() => db.setDevice(_key, jsonEncode(waiting));

  /// True: the server has it. False: kept on the phone.
  Future<bool> put(Json rec) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkMissed(me, rec);
    final entry = <String, dynamic>{'uid': me.uid, 'rec': rec, 'sent': false};
    waiting = [...waiting.where((w) => (w['rec'] as Map)['id'] != rec['id']), entry];
    await _keep();
    if (!await _send(me, entry)) {
      _later();
      return false;
    }
    await flush();
    return true;
  }

  /// Sends what waits, oldest first, ten at most. Runs at the start, on coming
  /// back to the app, and again after [retryDelay] while something is left.
  Future<void> flush() => _flushing ??= _flush().whenComplete(() => _flushing = null);

  Future<void> _flush() async {
    final me = role();
    if (me == null || !enabled() || _closed) return;
    for (final w in waiting.where((w) => w['uid'] == me.uid).take(10).toList()) {
      if (!await _send(me, w)) break;
    }
    _later();
  }

  void _later() {
    _retry?.cancel();
    final me = role();
    if (!_closed && me != null && waiting.any((w) => w['uid'] == me.uid)) _retry = Timer(retryDelay, () => unawaited(flush()));
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }

  Future<bool> _send(Role me, Json entry) async {
    final rec = (entry['rec'] as Map).cast<String, dynamic>();
    try {
      await writer.commitMissed(me, rec);
    } on RemoteError catch (e) {
      // the rules let a seller create but not change: a request whose answer
      // was lost is refused the second time because it is already there
      if (!(e.code == 'permission-denied' && entry['sent'] == true)) {
        if (e.code != 'permission-denied') entry['sent'] = true;
        await _keep();
        return false;
      }
    }
    await onSent?.call(rec);
    waiting = [for (final w in waiting) if ((w['rec'] as Map)['id'] != rec['id']) w];
    await _keep();
    return true;
  }
}
