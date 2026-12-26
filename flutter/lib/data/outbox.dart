// Every write of the app goes through here: a sale or a cancel is stored on the
// phone first, then sent, chunk by chunk, each chunk guarded by its move
// document (moves can be created once), so nothing is ever applied twice.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../core/js.dart';
import '../core/sale/apply.dart';
import '../core/sale/writes.dart';
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

/// The switch «البيع من هذا التطبيق» is off on this phone.
class SellingDisabled implements Exception {
  @override
  String toString() => 'البيع غير مفعّل على هذا الهاتف';
}

const _sellingKey = 'selling';
const staleAfter = Duration(hours: 24);

/// Errors that say nothing about the write itself: try again later.
const _transient = {'unavailable', 'deadline-exceeded', 'aborted', 'cancelled', 'resource-exhausted', 'unknown', 'internal', 'unauthenticated', 'timeout', 'network-request-failed'};

/// What giving up an operation («تم حلها يدوياً») would mean.
enum DiscardState {
  /// Nothing of it is on the server.
  none,

  /// Some chunks are on the server, the rest never arrived.
  partial,

  /// All of it is on the server: there is nothing to give up.
  arrived,

  /// A commit is still on its way.
  sending,

  /// The server could not be asked.
  offline,

  /// Only the manager or whoever issued it may.
  forbidden,
}

class OutboxOp {
  OutboxOp({required this.seq, required this.uid, required this.inv, required this.kind, required this.createdMs, required this.data, this.state = 'pending', this.error});

  final int seq, createdMs;
  final String uid, inv;

  /// 'sale' or 'cancel'.
  final String kind;

  /// 'pending' or 'failed'.
  String state;
  String? error;

  /// {no, invoice, chunks: [{move, writes}], sent: [], done: [], approved}
  final Json data;

  String get no => str(data['no']);
  Json get invoice => (data['invoice'] as Map).cast<String, dynamic>();
  List<Map> get chunks => (data['chunks'] as List).cast<Map>();
  Set<int> get sent => {for (final x in data['sent'] as List) intOf(x)};
  Set<int> get done => {for (final x in data['done'] as List) intOf(x)};
  bool get approved => data['approved'] == true;
  bool get failed => state == 'failed';

  static List<Map<String, dynamic>> writesOf(Map chunk) => [for (final w in chunk['writes'] as List) (w as Map).cast<String, dynamic>()];

  /// pharmacy_stock and pharmacy_products paths of one chunk.
  static Iterable<String> touched(Map chunk) => writesOf(chunk).map((w) => w['path'] as String).where((p) => p.startsWith('pharmacy_stock/') || p.startsWith('pharmacy_products/'));
}

class Outbox {
  Outbox({
    required this.db,
    required this.writer,
    required this.remote,
    required this.uid,
    required this.onChanged,
    this.onConfirmed,
    DateTime Function()? now,
    this.retryDelay = const Duration(seconds: 30),
    Random? random,
  })  : _now = now ?? DateTime.now,
        _random = random ?? Random.secure();

  final LocalDb db;
  final CloudWriter writer;
  final RemoteSource remote;

  /// Signed-in user; only their operations are sent.
  final String? Function() uid;
  final void Function() onChanged;

  /// Server copies of documents after a chunk is confirmed (null: missing).
  final Future<void> Function(Map<String, Json?> docs)? onConfirmed;
  final DateTime Function() _now;
  final Duration retryDelay;
  final Random _random;

  List<OutboxOp> _ops = [];

  /// Changes whenever the pending writes change (the stock overlay).
  int revision = 0;
  bool _selling = false;
  Duration _offset = Duration.zero;
  Future<void>? _pumping;
  bool _again = false, _closed = false;
  int _gen = 0;
  Timer? _retry;
  final _outstanding = <String, Future<bool>>{};
  final _discarding = <int>{};
  final _waiters = <int, List<Completer<void>>>{};

  List<OutboxOp> get ops => List.unmodifiable(_ops);
  bool get sellingEnabled => _selling;
  int get pendingCount => _ops.length;

  /// Device time, corrected by the offset learned from the server.
  DateTime get serverNow => _now().add(_offset);

  Future<void> load() async {
    _selling = await db.getDevice(_sellingKey) == '1';
    _offset = Duration(milliseconds: int.tryParse(await db.getDevice('clock_off') ?? '') ?? 0);
    final rows = await db.raw.query('outbox', orderBy: 'seq');
    _ops = [
      for (final r in rows)
        OutboxOp(
          seq: r['seq'] as int,
          uid: r['uid'] as String,
          inv: r['inv'] as String,
          kind: r['kind'] as String,
          state: r['state'] as String,
          error: r['error'] as String?,
          createdMs: r['created_ms'] as int,
          data: (jsonDecode(r['json'] as String) as Map).cast<String, dynamic>(),
        )
    ];
    revision++;
  }

  /// The manager's switch. The caller checks who may turn it.
  Future<void> setSelling(bool on) async {
    await db.setDevice(_sellingKey, on ? '1' : '0');
    _selling = on;
    onChanged();
  }

  static String userCode({required bool owner, required int ord, required String uid}) {
    if (owner) return '1';
    if (ord > 0) return '$ord';
    if (uid.isEmpty) return 'X';
    return 'X${uid.substring(0, min(2, uid.length)).toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), 'X')}';
  }

  String _chars(String abc, int n) => [for (var i = 0; i < n; i++) abc[_random.nextInt(abc.length)]].join();

  /// The ONE place an operation is created; refused while the switch is off.
  Future<OutboxOp> _create(String kind, String user, Future<({String inv, SaleDocs docs})> Function(Transaction t) build, {Json? before}) async {
    final created = _now().millisecondsSinceEpoch;
    final op = await db.raw.transaction((t) async {
      final s = await t.query('device', where: 'key = ?', whereArgs: [_sellingKey]);
      if (s.isEmpty || s.first['value'] != '1') throw SellingDisabled();
      final r = await build(t);
      final data = <String, dynamic>{
        'no': r.docs.invoice['no'],
        'invoice': r.docs.invoice,
        'chunks': [for (final c in r.docs.chunks) c.toJson()],
        'sent': <int>[],
        'done': <int>[],
        if (before != null) 'before': before,
      };
      final json = jsonEncode(data);
      for (final c in r.docs.chunks) {
        for (final w in c.writes) {
          checkWritePath(w['path'] as String);
        }
      }
      final seq = await t.insert('outbox', {'uid': user, 'inv': r.inv, 'kind': kind, 'state': 'pending', 'created_ms': created, 'json': json});
      await t.insert('invoices', {'id': r.inv, 'su_ms': 0, 'json': jsonEncode(r.docs.invoice)}, conflictAlgorithm: ConflictAlgorithm.replace);
      return OutboxOp(seq: seq, uid: user, inv: r.inv, kind: kind, createdMs: created, data: (jsonDecode(json) as Map).cast<String, dynamic>());
    });
    _ops.add(op);
    revision++;
    onChanged();
    return op;
  }

  /// Stores a new sale: number, operation and local invoice in one
  /// transaction. Nothing is consumed when [build] throws.
  Future<OutboxOp> enqueueSale({
    required String user,
    required String userCode,
    required SaleDocs Function(String invId, String no) build,
  }) =>
      _create('sale', user, (t) async {
        Future<String?> device(String k) async {
          final r = await t.query('device', where: 'key = ?', whereArgs: [k]);
          return r.isEmpty ? null : r.first['value'] as String;
        }

        Future<void> setDevice(String k, String v) => t.insert('device', {'key': k, 'value': v}, conflictAlgorithm: ConflictAlgorithm.replace);
        var tag = await device('dev_tag');
        if (tag == null) {
          tag = _chars('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 3);
          await setDevice('dev_tag', tag);
        }
        final prefix = 'INV-$userCode$tag-';
        final used = <String>{};
        for (final r in await t.query('invoices', columns: ['json'])) {
          used.add(str((jsonDecode(r['json'] as String) as Map)['no']));
        }
        var n = (int.tryParse(await device('seq:$prefix') ?? '') ?? 0) + 1;
        while (used.contains('$prefix${'$n'.padLeft(4, '0')}')) {
          n++;
        }
        final invId = '${_now().millisecondsSinceEpoch}${_chars('0123456789abcdefghijklmnopqrstuvwxyz', 4)}';
        final docs = build(invId, '$prefix${'$n'.padLeft(4, '0')}');
        await setDevice('seq:$prefix', '$n');
        return (inv: invId, docs: docs);
      });

  /// Stores a cancel. Refused while the invoice still has an unsent operation.
  /// [before] is the invoice as it was, put back if the cancel is given up.
  Future<OutboxOp> enqueueCancel({required String user, required String invId, required SaleDocs Function() build, Json? before}) => _create('cancel', user, before: before, (t) async {
        final r = await t.query('outbox', where: 'inv = ?', whereArgs: [invId]);
        if (r.isNotEmpty) throw StateError('unsent operation for this invoice');
        return (inv: invId, docs: build());
      });

  bool hasOpFor(String invId) => _ops.any((o) => o.inv == invId);

  /// A cancel of this invoice that the server has not confirmed yet.
  bool cancelPending(String invId) => _ops.any((o) => o.inv == invId && o.kind == 'cancel');

  /// A refused operation is not on its way, even while its documents are still
  /// being re-read.
  bool isSending(int seq) => _outstanding.keys.any((k) => k.startsWith('$seq:')) && !_ops.any((o) => o.seq == seq && o.failed);

  bool isStale(OutboxOp o) => !o.failed && !o.approved && _now().millisecondsSinceEpoch - o.createdMs > staleAfter.inMilliseconds;

  /// Cached documents of [collection] with the unconfirmed writes on top.
  Map<String, Json> overlay(Map<String, Json> docs, String collection) {
    Map<String, Json>? out;
    for (final o in _ops) {
      final done = o.done;
      final chunks = o.chunks;
      for (var i = 0; i < chunks.length; i++) {
        if (done.contains(i)) continue;
        for (final w in OutboxOp.writesOf(chunks[i])) {
          final path = w['path'] as String;
          if (!path.startsWith('$collection/')) continue;
          final id = path.substring(collection.length + 1);
          final cur = (out ?? docs)[id];
          if (cur == null) continue;
          (out ??= Map.of(docs))[id] = applyWrite(cur, w);
        }
      }
    }
    return out ?? docs;
  }

  /// Documents whose listener updates must wait: a batch touching them was
  /// sent and its effect is still counted by the overlay.
  Set<String> get heldPaths => {
        for (final o in _ops)
          if (!o.failed)
            for (final i in o.sent.difference(o.done)) ...OutboxOp.touched(o.chunks[i])
      };

  Future<void> _save(OutboxOp o) => db.raw.update('outbox', {'state': o.state, 'error': o.error, 'json': jsonEncode(o.data)}, where: 'seq = ?', whereArgs: [o.seq]);

  /// Waits until the operation is confirmed or refused, at most [wait].
  Future<void> settle(OutboxOp op, [Duration wait = const Duration(milliseconds: 1500)]) {
    if (!_ops.any((o) => o.seq == op.seq) || op.failed) return Future.value();
    final c = Completer<void>();
    (_waiters[op.seq] ??= []).add(c);
    unawaited(pump());
    return c.future.timeout(wait, onTimeout: () {});
  }

  void _wake(int seq) {
    for (final c in _waiters.remove(seq) ?? const <Completer<void>>[]) {
      if (!c.isCompleted) c.complete();
    }
  }

  /// Sends what can be sent, oldest first. Single flight.
  Future<void> pump() {
    if (_closed) return Future.value();
    if (_pumping != null) {
      _again = true;
      return _pumping!;
    }
    final gen = _gen;
    return _pumping = () async {
      try {
        do {
          _again = false;
          await _pass(gen);
        } while (_again && !_closed && gen == _gen);
      } finally {
        // after a sign in/out another run may already own the field
        if (gen == _gen) _pumping = null;
      }
    }();
  }

  /// Sign in or out: an unfinished commit of another account must not block.
  void userChanged() {
    _gen++;
    _pumping = null;
    _retry?.cancel();
  }

  Future<void> _pass(int gen) async {
    final user = uid();
    if (user == null) return;
    final held = <String>{};
    for (final o in List.of(_ops)) {
      if (gen != _gen || _closed) return;
      if (o.uid != user) {
        // never sent from here, but a read may show that it had arrived
        await _settleArrived(gen, o);
        continue;
      }
      if (held.contains(o.inv)) continue;
      if (o.failed || !await _send(gen, o)) held.add(o.inv);
      if (gen != _gen) return;
    }
    if (_ops.any((o) => o.uid == user && !o.failed)) {
      _retry?.cancel();
      _retry = Timer(retryDelay, () => unawaited(pump()));
    }
  }

  /// Confirms the chunks of another account's operation that did arrive.
  Future<void> _settleArrived(int gen, OutboxOp o) async {
    for (final i in o.sent.difference(o.done)) {
      if (_outstanding.containsKey('${o.seq}:$i')) continue;
      final path = (o.chunks[i]['move'] as String).split('/');
      try {
        final move = await remote.getDoc(path[0], path[1]).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout'));
        if (gen != _gen || _closed) return;
        if (move != null) await _confirm(o, i);
      } catch (_) {
        return;
      }
    }
  }

  /// True when every chunk of [o] is confirmed.
  Future<bool> _send(int gen, OutboxOp o) async {
    final chunks = o.chunks;
    for (var i = 0; i < chunks.length; i++) {
      if (o.done.contains(i)) continue;
      final key = '${o.seq}:$i';
      if (_discarding.contains(o.seq)) return false;
      var running = _outstanding[key];
      if (running == null) {
        // sent before (earlier run or failed attempt): the move says whether it arrived
        if (o.sent.contains(i)) {
          final there = await _moveExists(o, chunks[i]);
          if (gen != _gen) return false;
          if (there == null) return false;
          if (there) {
            if (!await _confirm(o, i)) return false;
            continue;
          }
        }
        if (isStale(o) || _discarding.contains(o.seq)) return false;
        running = _outstanding[key] ??= _commit(o, i).whenComplete(() {
          _outstanding.remove(key);
          // the screens disable «تم حلها يدوياً» while it was on its way
          if (!_closed) onChanged();
        });
      }
      if (!await running) return false;
      if (gen != _gen) return false;
    }
    return true;
  }

  /// Null when the server could not be asked.
  Future<bool?> _moveExists(OutboxOp o, Map chunk) async {
    final path = (chunk['move'] as String).split('/');
    try {
      return await remote.getDoc(path[0], path[1]).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout')) != null;
    } on RemoteError catch (e) {
      // any active account may read a move: a refusal means the account is not allowed
      if (e.isPermission) await _fail(o, e.code);
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _commit(OutboxOp o, int i) async {
    final chunk = o.chunks[i];
    if (!o.sent.contains(i)) (o.data['sent'] as List).add(i);
    await _save(o);
    final started = _now();
    try {
      await writer.commit(OutboxOp.writesOf(chunk));
    } catch (e) {
      final code = e is RemoteError ? e.code : (e is ArgumentError ? 'invalid-argument' : 'unknown');
      if (_transient.contains(code)) return false;
      final there = await _moveExists(o, chunk);
      if (there == true) return _confirm(o, i);
      if (there == false) await _fail(o, code);
      return false;
    }
    return _confirm(o, i, sentAt: started);
  }

  Future<void> _fail(OutboxOp o, String code) async {
    if (_closed) return;
    o
      ..state = 'failed'
      ..error = code;
    await _save(o);
    revision++;
    onChanged();
    _wake(o.seq);
    await _refresh({for (final c in o.chunks) ...OutboxOp.touched(c)});
  }

  Future<Map<String, Json?>> _fetch(Iterable<String> paths) async {
    final docs = <String, Json?>{};
    for (final path in paths) {
      final p = path.split('/');
      docs[path] = await remote.getDoc(p[0], p[1]).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout'));
    }
    return docs;
  }

  /// Brings the cache up to date after listener updates were held back.
  Future<void> _refresh(Set<String> paths) async {
    try {
      final docs = await _fetch(paths);
      await onConfirmed?.call(docs);
    } catch (_) {
      // the next full reload repairs it
    }
  }

  /// The chunk is on the server: store the server copies, drop its overlay.
  Future<bool> _confirm(OutboxOp o, int i, {DateTime? sentAt}) async {
    if (_closed) return false;
    final chunk = o.chunks[i];
    final paths = [
      ...OutboxOp.touched(chunk),
      for (final w in OutboxOp.writesOf(chunk))
        if ((w['path'] as String).startsWith('pharmacy_invoices/')) w['path'] as String,
    ];
    final Map<String, Json?> docs;
    try {
      docs = await _fetch(paths);
    } catch (_) {
      return false; // stays «sent»: the move will confirm it later
    }
    if (_closed) return false;
    if (sentAt != null) await _learnClock(sentAt, docs.values);
    // The cache takes the server copies first: if the app dies here the
    // operation is still stored, and the move confirms it again.
    await onConfirmed?.call(docs);
    if (!o.done.contains(i)) (o.data['done'] as List).add(i);
    final finished = o.done.length == o.chunks.length;
    await db.raw.transaction((t) async {
      for (final e in docs.entries) {
        final p = e.key.split('/');
        if (p[0] == 'pharmacy_invoices' && e.value != null) {
          await t.insert('invoices', {'id': p[1], 'su_ms': intOf(e.value!['_su']), 'json': jsonEncode(Map.of(e.value!)..remove('_su'))}, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      if (finished) {
        await t.delete('outbox', where: 'seq = ?', whereArgs: [o.seq]);
      } else {
        await t.update('outbox', {'json': jsonEncode(o.data)}, where: 'seq = ?', whereArgs: [o.seq]);
      }
    });
    if (finished) _ops.removeWhere((x) => x.seq == o.seq);
    revision++;
    onChanged();
    if (finished) _wake(o.seq);
    return true;
  }

  /// A quick acknowledgement shows how far the phone's clock is off.
  Future<void> _learnClock(DateTime sentAt, Iterable<Json?> docs) async {
    final now = _now();
    if (now.difference(sentAt) > const Duration(seconds: 3)) return;
    var su = 0;
    for (final d in docs) {
      su = max(su, intOf(d?['_su']));
    }
    if (su == 0) return;
    var off = su - sentAt.millisecondsSinceEpoch;
    // a stamp older than this commit says nothing
    if (off.abs() < 1500 || su < sentAt.millisecondsSinceEpoch - const Duration(days: 2).inMilliseconds) off = 0;
    _offset = Duration(milliseconds: off);
    await db.setDevice('clock_off', '$off');
  }

  /// «إعادة المحاولة», also the confirmation for an operation older than a day.
  Future<void> retry(int seq) async {
    final o = _ops.where((x) => x.seq == seq).firstOrNull;
    if (o == null) return;
    o
      ..state = 'pending'
      ..error = null;
    o.data['approved'] = true;
    await _save(o);
    revision++;
    onChanged();
    await pump();
  }

  /// Asks the server what happened to the chunks that were sent. Chunks that
  /// did arrive are confirmed on the way.
  Future<DiscardState> probeDiscard(int seq, {required String user, required bool owner}) async {
    final o = _ops.where((x) => x.seq == seq).firstOrNull;
    if (o == null) return DiscardState.arrived;
    if (!owner && o.uid != user) return DiscardState.forbidden;
    if (isSending(seq)) return DiscardState.sending;
    for (final i in o.sent.difference(o.done)) {
      final path = (o.chunks[i]['move'] as String).split('/');
      final Json? move;
      try {
        move = await remote.getDoc(path[0], path[1]).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout'));
      } catch (_) {
        return DiscardState.offline;
      }
      if (move != null && !await _confirm(o, i)) return DiscardState.offline;
    }
    if (!_ops.any((x) => x.seq == seq)) return DiscardState.arrived;
    if (isSending(seq)) return DiscardState.sending;
    return o.done.isEmpty ? DiscardState.none : DiscardState.partial;
  }

  /// «تم حلها يدوياً»: forget the operation, if it still is what the user was
  /// told ([expected]: [DiscardState.none] or [DiscardState.partial]).
  Future<DiscardState> discard(int seq, {required String user, required bool owner, DiscardState expected = DiscardState.none}) async {
    _discarding.add(seq);
    try {
      final state = await probeDiscard(seq, user: user, owner: owner);
      if (state != expected) return state;
      final o = _ops.firstWhere((x) => x.seq == seq);
      await db.raw.transaction((t) async {
        await t.delete('outbox', where: 'seq = ?', whereArgs: [seq]);
        // chunk 0 carries the invoice: without it the phone's copy goes back
        if (!o.done.contains(0)) {
          final before = o.data['before'];
          if (o.kind == 'sale') {
            await t.delete('invoices', where: 'id = ?', whereArgs: [o.inv]);
          } else if (before is Map) {
            await t.insert('invoices', {'id': o.inv, 'su_ms': 0, 'json': jsonEncode(before)}, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      });
      _ops.removeWhere((x) => x.seq == seq);
      revision++;
      onChanged();
      _wake(seq);
      await _refresh({for (final c in o.chunks) ...OutboxOp.touched(c)});
      return state;
    } finally {
      _discarding.remove(seq);
    }
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }
}
