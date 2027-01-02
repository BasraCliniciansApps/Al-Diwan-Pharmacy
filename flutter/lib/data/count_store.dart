// Count lists with or without a connection: a change is kept on the phone first,
// shown at once, and sent in the background. What a typed count or price still
// has to do to the stock waits here too.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/roles.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

class CountStore {
  CountStore({required this.db, required this.writer, required this.role, required this.enabled, required this.onChanged, this.retryDelay = const Duration(seconds: 30)});
  final LocalDb db;
  final CloudWriter writer;
  final Role? Function() role;

  /// The write switch.
  final bool Function() enabled;
  final void Function() onChanged;
  final Duration retryDelay;

  static const _waitingKey = 'counts_waiting', _applyKey = 'counts_apply';

  /// One per list changed or deleted here: {uid, create, delete, list}. Survives logout.
  List<Json> waiting = [];

  /// {uid, list, listName, row, pid, unit, what: 'cnt'|'price', value}
  List<Json> toApply = [];

  bool refused = false;
  Timer? _retry;
  Future<void>? _sending;
  bool _closed = false;

  Future<List<Json>> _read(String key) async {
    final v = await db.getDevice(key);
    return v == null || v.isEmpty ? [] : [for (final x in jsonDecode(v) as List) (x as Map).cast<String, dynamic>()];
  }

  Future<void> load() async {
    waiting = await _read(_waitingKey);
    toApply = await _read(_applyKey);
  }

  Iterable<Json> get _mine => waiting.where((w) => w['uid'] == role()?.uid);
  int get unsent => _mine.length;
  bool waits(Object? listId) => _mine.any((w) => (w['list'] as Map)['id'] == listId);

  /// [lists] as read, with what this phone has not sent yet laid over them.
  List<Json> overlay(List<Json> lists) => _laid(lists, false);

  /// The same for the stock snapshots.
  List<Json> overlaySnaps(List<Json> snaps) => _laid(snaps, true);

  List<Json> _laid(List<Json> lists, bool snap) {
    final out = <Object?, Json>{for (final l in lists) l['id']: l};
    for (final w in _mine) {
      if ((w['snap'] == true) != snap) continue;
      if (w['delete'] == true) {
        out.remove((w['list'] as Map)['id']);
        continue;
      }
      final l = (jsonDecode(jsonEncode(w['list'])) as Map).cast<String, dynamic>();
      out[l['id']] = l;
    }
    return out.values.toList();
  }

  /// Keeps one changed list and starts sending. Throws while writing is off or
  /// for what may not be written.
  Future<void> put(Json list, {bool create = false}) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    final copy = (jsonDecode(jsonEncode(list)) as Map).cast<String, dynamic>();
    checkCountList(me, copy);
    final old = waiting.where((w) => w['uid'] == me.uid && (w['list'] as Map)['id'] == copy['id']).firstOrNull;
    waiting = [
      for (final w in waiting) if (!identical(w, old)) w,
      {'uid': me.uid, 'create': create || old?['create'] == true, 'list': copy},
    ];
    await db.setDevice(_waitingKey, jsonEncode(waiting));
    onChanged();
    unawaited(send());
  }

  /// Keeps one new stock snapshot and starts sending.
  Future<void> putSnap(Json x) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkSnap(me, x);
    waiting = [...waiting, {'uid': me.uid, 'snap': true, 'list': x}];
    await db.setDevice(_waitingKey, jsonEncode(waiting));
    onChanged();
    unawaited(send());
  }

  /// Deletes one snapshot: gone from the phone at once.
  Future<void> removeSnap(String id) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkSnapDelete(me, id);
    waiting = [
      for (final w in waiting) if (!(w['uid'] == me.uid && (w['list'] as Map)['id'] == id)) w,
      {'uid': me.uid, 'snap': true, 'delete': true, 'list': {'id': id}},
    ];
    await db.setDevice(_waitingKey, jsonEncode(waiting));
    await _keep(id, null, 'snaps');
    onChanged();
    unawaited(send());
  }

  /// Deletes one list: gone from the phone at once, from the server when it
  /// answers. What waited for it is given up.
  Future<void> remove(String id) async {
    final me = role();
    if (me == null || !enabled()) throw StateError('writing is off');
    checkCountDelete(me, id);
    waiting = [
      for (final w in waiting) if (!(w['uid'] == me.uid && (w['list'] as Map)['id'] == id)) w,
      {'uid': me.uid, 'delete': true, 'list': {'id': id}},
    ];
    await db.setDevice(_waitingKey, jsonEncode(waiting));
    await _keep(id, null);
    await dropApply(id);
    onChanged();
    unawaited(send());
  }

  /// The copy the screens read first (count_lists.dart): [list] in place of the
  /// one with its id, or that one gone.
  Future<void> _keep(Object? id, Json? list, [String of = 'lists']) async {
    final kept = await db.getDevice('saved_counts');
    final m = kept == null || kept.isEmpty ? <String, dynamic>{} : (jsonDecode(kept) as Map).cast<String, dynamic>();
    m[of] = [for (final l in m[of] as List? ?? const []) if ((l as Map)['id'] != id) l, if (list != null) list];
    await db.setDevice('saved_counts', jsonEncode(m));
  }

  /// The latest typed value of one line wins.
  Future<void> queueApply(Json entry) async {
    final me = role();
    if (me == null || !enabled()) return;
    toApply = [
      for (final e in toApply)
        if (!(e['list'] == entry['list'] && e['row'] == entry['row'] && e['what'] == entry['what'])) e,
      {...entry, 'uid': me.uid},
    ];
    await db.setDevice(_applyKey, jsonEncode(toApply));
  }

  /// The list no longer changes the stock: what waited for it is given up.
  Future<void> dropApply(Object? listId) async {
    toApply = [for (final e in toApply) if (e['list'] != listId) e];
    await db.setDevice(_applyKey, jsonEncode(toApply));
  }

  /// The item is gone: nothing typed for it is applied.
  Future<void> dropApplyItem(int pid) async {
    toApply = [for (final e in toApply) if (intOf(e['pid']) != pid) e];
    await db.setDevice(_applyKey, jsonEncode(toApply));
  }

  Future<void> applied(Json entry) async {
    toApply = [for (final e in toApply) if (!identical(e, entry)) e];
    await db.setDevice(_applyKey, jsonEncode(toApply));
  }

  Future<void> send() => _sending ??= _sendAll().whenComplete(() => _sending = null);

  Future<void> _sendAll() async {
    _retry?.cancel();
    while (!_closed) {
      final me = role();
      final next = _mine.firstOrNull;
      if (me == null || next == null || !enabled()) break;
      try {
        if (next['snap'] == true) {
          next['delete'] == true
              ? await writer.commitSnapDelete(me, '${(next['list'] as Map)['id']}')
              : await writer.commitSnap(me, (next['list'] as Map).cast<String, dynamic>());
        } else if (next['delete'] == true) {
          await writer.commitCountDelete(me, '${(next['list'] as Map)['id']}');
        } else {
          await writer.commitCountList(me, (next['list'] as Map).cast<String, dynamic>(), create: next['create'] == true);
        }
        if (next['delete'] != true) {
          final sent = (next['list'] as Map).cast<String, dynamic>();
          // before it leaves the waiting ones, so the screens never see the old copy
          await _keep(sent['id'], sent, next['snap'] == true ? 'snaps' : 'lists');
        }
        // changed again while it was going: the newer one stays and is sent next
        final same = waiting.any((w) => identical(w, next));
        waiting = [for (final w in waiting) if (!identical(w, next)) w];
        if (!same) {
          for (final w in waiting) {
            if ((w['list'] as Map)['id'] == (next['list'] as Map)['id']) w['create'] = false;
          }
        }
        refused = false;
        await db.setDevice(_waitingKey, jsonEncode(waiting));
        onChanged();
      } catch (e) {
        refused = e is RemoteError && e.code == 'permission-denied';
        onChanged();
        break;
      }
    }
    if (!_closed && unsent > 0) _retry = Timer(retryDelay, () => unawaited(send()));
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }
}
