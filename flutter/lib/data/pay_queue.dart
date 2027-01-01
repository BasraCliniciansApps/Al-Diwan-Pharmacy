// Payments made with no connection: never sent yet, so sending them later under
// their own id cannot pay twice. One that was sent and got no answer is not
// kept here: the manager decides about it, as before.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import 'local_db.dart';

class PayQueue {
  PayQueue(this.db, this.key, {required this.onChanged, required this.flush, this.retryDelay = const Duration(seconds: 30)});
  final LocalDb db;
  final String key;
  final void Function() onChanged;
  final Future<void> Function() flush;
  final Duration retryDelay;
  Timer? _retry;
  bool _closed = false;

  /// [{pay, error}]; error: why the server would not take it ('' while waiting).
  List<Json> waiting = const [];

  Future<void> load() async {
    final v = await db.getDevice(key);
    waiting = v == null || v.isEmpty ? const [] : [for (final x in jsonDecode(v) as List) (x as Map).cast<String, dynamic>()];
    later();
  }

  Future<void> _store(List<Json> list) async {
    await db.setDevice(key, jsonEncode(list));
    waiting = list;
    onChanged();
  }

  static Object? _id(Json pay) => pay['pid'] ?? pay['id'];

  Future<void> add(Json pay) async {
    await _store([...waiting.where((w) => _id(w['pay'] as Map<String, dynamic>) != _id(pay)), {'pay': pay, 'error': ''}]);
    later();
  }

  Future<void> remove(Json pay) => _store([for (final w in waiting) if (_id((w['pay'] as Map).cast<String, dynamic>()) != _id(pay)) w]);

  Future<void> refuse(Json pay, String why) => _store([
        for (final w in waiting) _id((w['pay'] as Map).cast<String, dynamic>()) == _id(pay) ? {'pay': w['pay'], 'error': why} : w
      ]);

  /// The oldest that still waits.
  Json? get next {
    for (final w in waiting) {
      if (str(w['error']).isEmpty) return (w['pay'] as Map).cast<String, dynamic>();
    }
    return null;
  }

  void later() {
    _retry?.cancel();
    if (!_closed && next != null) _retry = Timer(retryDelay, () => unawaited(flush().catchError((Object _) {})));
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }
}
