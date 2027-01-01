// Every write of the app goes through here: a sale or a cancel is stored on the
// phone first, then sent, chunk by chunk, each chunk guarded by its move
// document (moves can be created once), so nothing is ever applied twice.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:sqflite/sqflite.dart';

import '../core/customers.dart';
import '../core/js.dart';
import '../core/merge.dart';
import '../core/new_item.dart';
import '../core/purchase_entry.dart' show EntryExists;
import '../core/roles.dart';
import '../core/sale/apply.dart';
import '../core/sale/writes.dart';
import '../core/stock_edit.dart';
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

/// How long an edit with a lost answer is waited for before it counts as not
/// saved, and how long its transaction is waited for on screen.
const editGrace = Duration(minutes: 3);

/// What a queued purchase list is sent with, made at the time of sending.
typedef PurchaseBuild = ({List<String> reads, EditPlan plan});
const editTimeout = Duration(seconds: 25);

/// A long list reads three documents per item.
const purchaseTimeout = Duration(seconds: 70);

/// Documents read side by side.
const readsAtOnce = 15;

/// Errors of a transaction that say nothing was written.
const _editRefused = {'permission-denied', 'failed-precondition', 'aborted', 'not-found', 'invalid-argument', 'already-exists', 'out-of-range', 'unimplemented'};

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

  /// 'sale', 'cancel', 'payment', 'stock', 'edit' or 'purchase'.
  final String kind;

  /// A record of an edit that is being made in a transaction. It is never sent
  /// again and has no writes; it blocks the invoice and its items until the
  /// server says what happened. Failed: it was not saved, only a notice.
  /// A new purchase list is kept the same way ('purchase').
  bool get isEdit => kind == 'edit' || kind == 'purchase';
  bool get isPurchase => kind == 'purchase';
  List<int> get editItems => [for (final x in data['items'] as List) intOf(x)];

  bool get isStock => kind == 'stock';

  /// A stock change: what was asked for (see core/stock_edit.dart).
  Json get intent => (data['intent'] as Map).cast<String, dynamic>();
  int get pid => intOf(intent['pid']);

  /// A received quantity, or the card's −/+, is added onto whatever the stock
  /// is by then. A count or an edit is about one state of the item and is never sent onto another.
  bool get isReceive => isStock && (intent['type'] == 'receive' || intent['type'] == 'quick');
  bool get isFinalOnce => isStock && !isReceive && !isNew;

  /// A new item: nothing of it is on the server until the whole batch is.
  bool get isNew => isStock && intent['type'] == 'new';

  /// Something of this operation for product [id] has not arrived.
  bool touchesItem(int id) {
    if (isEdit) return !failed && editItems.contains(id);
    final d = done;
    for (var i = 0; i < chunks.length; i++) {
      if (!d.contains(i) && touched(chunks[i]).any((p) => p.endsWith('/$id'))) return true;
    }
    return false;
  }

  bool get isPayment => kind == 'payment';

  /// Payment chunks the server refused: index -> reason.
  Map<int, String> get bad => {for (final e in ((data['bad'] as Map?) ?? const {}).entries) intOf(e.key): str(e.value)};

  /// Whether something of this operation for [invId] has not arrived.
  bool touches(String invId) => isEdit ? !failed && inv == invId : isPayment ? [for (var i = 0; i < chunks.length; i++) if (!done.contains(i)) chunks[i]['inv']].contains(invId) : inv == invId;

  /// Every invoice the operation is about.
  Iterable<String> get invoiceIds => isEdit && failed ? const [] : isPayment ? [for (final c in chunks) str(c['inv'])] : [inv];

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
    this.onPaid,
    this.onListSaved,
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

  /// Whether one of [codes] belongs to an item other than [exceptId] in the
  /// phone's catalogue; not [ready]: it cannot be said yet.
  ({bool ready, bool taken}) Function(List<String> codes, int exceptId)? codeCheck;

  /// Server copies of documents after a chunk is confirmed (null: missing).
  final Future<void> Function(Map<String, Json?> docs)? onConfirmed;

  /// The invoice cache changed with a payment.
  final Future<void> Function()? onPaid;

  /// A purchase list whose answer never came turned out to be saved.
  final Future<void> Function(String listId)? onListSaved;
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

  /// Edits whose transaction is running now.
  final _editing = <int>{};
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

  /// Sales and cancels are created here; refused while the switch is off.
  Future<OutboxOp> _create(String kind, String user, Future<({String inv, SaleDocs docs})> Function(Transaction t) build, {Json? before}) async {
    final created = _now().millisecondsSinceEpoch;
    final op = await db.raw.transaction((t) async {
      await _requireSelling(t);
      final r = await build(t);
      // while the answer of an edit is awaited the phone does not know the
      // batches of its items: writing them now could undo the edit's
      final written = {for (final c in r.docs.chunks) for (final p in OutboxOp.touched(c.toJson())) intOf(p.split('/')[1])};
      final unsure = written.where((id) => _ops.any((o) => o.isEdit && o.touchesItem(id))).toSet();
      if (unsure.isNotEmpty) {
        final names = [for (final l in (r.docs.invoice['items'] as List).cast<Map>()) if (unsure.contains(intOf(l['pid']))) str(l['name'])];
        throw SaleBlocked('يجري التأكد من تعديل أو قائمة شراء فيها: ${names.join('، ')}. انتظر قليلاً ثم أعد المحاولة.');
      }
      // built on top of an operation whose stored batches will be worked out
      // again: so must this one be
      final items = {for (final c in r.docs.chunks) for (final w in c.writes) if ((w['path'] as String).startsWith('pharmacy_stock/')) intOf((w['path'] as String).split('/')[1])};
      final onStale = _ops.any((o) => o.data['rebuild'] == true && items.any(o.touchesItem));
      final data = <String, dynamic>{
        'no': r.docs.invoice['no'],
        'invoice': r.docs.invoice,
        'chunks': [for (final c in r.docs.chunks) c.toJson()],
        'sent': <int>[],
        'done': <int>[],
        if (before != null) 'before': before,
        if (onStale) 'rebuild': true,
      };
      final json = jsonEncode(data);
      for (final c in r.docs.chunks) {
        for (final w in c.writes) {
          checkWritePath(w['path'] as String);
        }
      }
      final seq = await t.insert('outbox', {'uid': user, 'inv': r.inv, 'kind': kind, 'state': 'pending', 'created_ms': created, 'json': json});
      await t.insert('invoices', LocalDb.invoiceRow(r.inv, 0, r.docs.invoice), conflictAlgorithm: ConflictAlgorithm.replace);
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
        var n = (int.tryParse(await device('seq:$prefix') ?? '') ?? 0) + 1;
        // indexed look-up: the history may hold years of invoices
        while ((await t.query('invoices', columns: ['id'], where: 'no = ?', whereArgs: ['$prefix${'$n'.padLeft(4, '0')}'], limit: 1)).isNotEmpty) {
          n++;
        }
        final invId = '${_now().millisecondsSinceEpoch}${_chars('0123456789abcdefghijklmnopqrstuvwxyz', 4)}';
        final docs = build(invId, '$prefix${'$n'.padLeft(4, '0')}');
        await setDevice('seq:$prefix', '$n');
        return (inv: invId, docs: docs);
      });

  /// The number the next sale of [userCode] will get, as the sale screen's
  /// header shows it (web nextInvoiceNumber). Nothing is consumed.
  Future<String> peekSaleNo(String userCode) async {
    var tag = await db.getDevice('dev_tag');
    if (tag == null) {
      tag = _chars('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 3);
      await db.setDevice('dev_tag', tag);
    }
    final prefix = 'INV-$userCode$tag-';
    final n = (int.tryParse(await db.getDevice('seq:$prefix') ?? '') ?? 0) + 1;
    return '$prefix${'$n'.padLeft(4, '0')}';
  }

  /// Stores a cancel. Refused while the invoice still has an unsent operation.
  /// [before] is the invoice as it was, put back if the cancel is given up.
  Future<OutboxOp> enqueueCancel({required String user, required String invId, required SaleDocs Function() build, Json? before}) => _create('cancel', user, before: before, (t) async {
        // a payment op is filed under its first invoice: its unsent parts are
        // what matter, and hasOpFor knows them
        // an edit record blocks only while unconfirmed, which hasOpFor knows
        final r = await t.query('outbox', where: "inv = ? AND kind NOT IN ('payment', 'edit', 'purchase')", whereArgs: [invId]);
        if (r.isNotEmpty || hasOpFor(invId)) throw StateError('unsent operation for this invoice');
        return (inv: invId, docs: build());
      });

  bool hasOpFor(String invId) => _ops.any((o) => o.touches(invId));

  /// Anything unsent or refused on this phone that changes this item.
  bool hasOpForItem(int pid) => _ops.any((o) => o.touchesItem(pid));

  /// A purchase list may follow another that waits (they go in order), not any
  /// other unsent change of its items.
  bool blocksPurchase(int pid) => _ops.any((o) => !o.isPurchase && o.touchesItem(pid));

  /// A document as the screens show it now; set by the app.
  Json? Function(String path)? shownDoc;

  /// Works out, from the phone's copy, what a kept list changes on its items,
  /// so the stock shows it before it goes up. Nothing when it cannot be told.
  Future<void> _showKept(OutboxOp op, List<String> reads, EditPlan plan) async {
    final look = shownDoc;
    if (look == null) return;
    try {
      final writes = plan({for (final p in reads) p: look(p)});
      op.data['shown'] = [for (final w in writes) if ((w['path'] as String).startsWith('pharmacy_products/') || (w['path'] as String).startsWith('pharmacy_stock/')) w];
      await _save(op);
      revision++;
    } catch (_) {
      op.data.remove('shown');
    }
  }

  /// Builds a queued purchase list; set by the app.
  Future<PurchaseBuild> Function(Json intent)? purchasePlan;

  /// Stores one stock change of one item. Refused while the switch is off or
  /// the item still has an unsent or refused operation.
  Future<OutboxOp> enqueueStock({required String user, required String name, required Json intent, required Chunk chunk, required String basis}) async {
    final pid = intOf(intent['pid']);
    for (final w in chunk.writes) {
      final path = w['path'] as String;
      path.startsWith('pharmacy_cost/') ? checkCostWrite(w) : checkWritePath(path);
    }
    final created = _now().millisecondsSinceEpoch;
    final json = jsonEncode({'no': '', 'name': name, 'intent': intent, 'basis': basis, 'chunks': [chunk.toJson()], 'sent': <int>[], 'done': <int>[]});
    final inv = 'stock:$pid';
    final seq = await db.raw.transaction((t) async {
      await _requireSelling(t);
      if (hasOpForItem(pid)) throw StateError('unsent operation for this item');
      return t.insert('outbox', {'uid': user, 'inv': inv, 'kind': 'stock', 'state': 'pending', 'created_ms': created, 'json': json});
    });
    final op = OutboxOp(seq: seq, uid: user, inv: inv, kind: 'stock', createdMs: created, data: (jsonDecode(json) as Map).cast<String, dynamic>());
    _ops.add(op);
    revision++;
    onChanged();
    return op;
  }

  /// Payments on this invoice that are on the phone and not refused.
  List<Json> pendingPays(String invId) => [
        for (final o in _ops)
          if (o.isPayment)
            for (var i = 0; i < o.chunks.length; i++)
              if (o.chunks[i]['inv'] == invId && !o.done.contains(i) && !o.bad.containsKey(i)) (o.chunks[i]['pay'] as Map).cast<String, dynamic>()
      ];

  /// One operation for one confirmed payment: a part per invoice, every pid
  /// fixed now, so that any number of retries records each once.
  Future<OutboxOp> enqueuePayment({required String user, required String customer, required List<({String inv, String no, Json pay})> parts}) async {
    if (parts.isEmpty) throw ArgumentError('empty payment');
    for (final p in parts) {
      checkWritePath('pharmacy_invoices/${p.inv}');
      if (editPending(p.inv)) throw StateError('unconfirmed edit of this invoice');
    }
    final created = _now().millisecondsSinceEpoch;
    final data = <String, dynamic>{
      'no': parts.length == 1 ? parts.single.no : 'دفعة موزعة (${parts.length})',
      'customer': customer,
      'chunks': [for (final p in parts) {'inv': p.inv, 'no': p.no, 'pay': p.pay, 'writes': <Object>[]}],
      'sent': <int>[],
      'done': <int>[],
    };
    final json = jsonEncode(data);
    final seq = await db.raw.transaction((t) async {
      await _requireSelling(t);
      return t.insert('outbox', {'uid': user, 'inv': parts.first.inv, 'kind': 'payment', 'state': 'pending', 'created_ms': created, 'json': json});
    });
    final op = OutboxOp(seq: seq, uid: user, inv: parts.first.inv, kind: 'payment', createdMs: created, data: (jsonDecode(json) as Map).cast<String, dynamic>());
    _ops.add(op);
    revision++;
    onChanged();
    return op;
  }

  /// An edit of this invoice whose result is not known yet.
  bool editPending(String invId) => _ops.any((o) => o.isEdit && !o.failed && o.inv == invId);

  /// An edit of an issued invoice: one online transaction, made once. A record
  /// is stored first, so that a lost answer is looked up and not forgotten.
  /// True: saved. False: no answer, the record stays. Throws the refusal of
  /// [plan] or RemoteError when nothing was written.
  Future<bool> edit({
    required String user,
    required String invId,
    required String no,
    /// The move key of an item edit; null: a data edit, known by [editedAt].
    required String? move,
    required String editedAt,
    required Set<int> items,
    required List<String> reads,
    required EditPlan plan,
  }) async {
    final created = _now().millisecondsSinceEpoch;
    final json = jsonEncode({'no': no, 'move': move, 'editedAt': editedAt, 'items': items.toList(), 'reads': reads, 'chunks': <Object>[], 'sent': <int>[], 'done': <int>[]});
    final seq = await db.raw.transaction((t) async {
      await _requireSelling(t);
      if (hasOpFor(invId) || items.any(hasOpForItem)) throw StateError('unsent operation for this invoice or its items');
      return t.insert('outbox', {'uid': user, 'inv': invId, 'kind': 'edit', 'state': 'pending', 'created_ms': created, 'json': json});
    });
    final op = OutboxOp(seq: seq, uid: user, inv: invId, kind: 'edit', createdMs: created, data: (jsonDecode(json) as Map).cast<String, dynamic>());
    _editing.add(seq);
    _ops.add(op);
    revision++;
    onChanged();
    try {
      try {
        await writer.commitEdit(reads, (docs) {
          final writes = plan(docs);
          for (final w in writes) {
            checkWritePath(w['path'] as String);
          }
          return writes;
        }).timeout(editTimeout);
      } catch (e) {
        final refused = e is SaleBlocked || e is ArgumentError || (e is RemoteError && _editRefused.contains(e.code));
        if (!refused) {
          _retry?.cancel();
          _retry = Timer(retryDelay, () => unawaited(pump()));
          return false;
        }
        await _drop(op);
        // what is there now, for the screen that opens it again
        await _refresh(reads.toSet());
        rethrow;
      }
      await _refresh(reads.toSet());
      await _drop(op);
      return true;
    } finally {
      _editing.remove(seq);
      if (!_closed) onChanged();
    }
  }

  /// A new purchase list: one online transaction, made once. Like an edit, a
  /// record is stored first; a lost answer is looked up by the move and never
  /// sent again by itself. The record holds no prices.
  /// True: saved. False: no answer, the record stays. Throws the refusal of
  /// [plan] or RemoteError when nothing was written.
  Future<bool> purchase({
    required Role by,
    required String listId,
    required String no,
    required String move,
    required Set<int> items,
    required List<String> reads,
    /// What is read again afterwards to bring the catalogue up to date.
    required List<String> refresh,
    required EditPlan plan,
    /// Kept so the list can be sent later; null: never sent again by itself.
    Json? intent,
  }) async {
    final created = _now().millisecondsSinceEpoch;
    final json = jsonEncode({'no': no, 'move': move, 'items': items.toList(), 'reads': refresh, 'chunks': <Object>[], 'sent': <int>[], 'done': <int>[], if (intent != null) 'intent': intent});
    final behind = _ops.any((o) => o.isPurchase && !o.failed);
    final seq = await db.raw.transaction((t) async {
      await _requireSelling(t);
      if (intent == null ? behind || items.any(hasOpForItem) : items.any(blocksPurchase)) throw StateError('unsent operation for a list or its items');
      return t.insert('outbox', {'uid': by.uid, 'inv': listId, 'kind': 'purchase', 'state': 'pending', 'created_ms': created, 'json': json});
    });
    final op = OutboxOp(seq: seq, uid: by.uid, inv: listId, kind: 'purchase', createdMs: created, data: (jsonDecode(json) as Map).cast<String, dynamic>());
    _editing.add(seq);
    _ops.add(op);
    revision++;
    onChanged();
    try {
      // an older list goes first
      if (behind) {
        await _showKept(op, reads, plan);
        _retry?.cancel();
        _retry = Timer(retryDelay, () => unawaited(pump()));
        return false;
      }
      try {
        await writer.commitPurchase(by, reads, plan).timeout(purchaseTimeout);
      } catch (e) {
        final refused = e is SaleBlocked || e is ArgumentError || (e is RemoteError && _editRefused.contains(e.code));
        if (!refused) {
          await _showKept(op, reads, plan);
          _retry?.cancel();
          _retry = Timer(retryDelay, () => unawaited(pump()));
          return false;
        }
        await _drop(op);
        await _refresh(refresh.toSet());
        rethrow;
      }
      await _refresh(refresh.toSet());
      await _drop(op);
      return true;
    } finally {
      _editing.remove(seq);
      if (!_closed) onChanged();
    }
  }

  Future<void> _drop(OutboxOp o) async {
    await db.raw.delete('outbox', where: 'seq = ?', whereArgs: [o.seq]);
    _ops.removeWhere((x) => x.seq == o.seq);
    revision++;
    if (!_closed) onChanged();
  }

  /// What happened to an edit whose answer never came: the server is asked,
  /// nothing is sent. A transaction cannot wait in a queue, so one that is not
  /// there after [editGrace] was never made.
  Future<void> _resolveEdit(OutboxOp o) async {
    final move = o.data['move'] as String?;
    final bool found;
    try {
      // one move, or the first of several
      found = move != null
          ? (await _fetch(['pharmacy_moves/$move', 'pharmacy_moves/$move#0'])).values.any((d) => d != null)
          : (await _invoice(o.inv))?['editedAt'] == o.data['editedAt'];
    } catch (_) {
      return;
    }
    if (_closed || !_ops.any((x) => x.seq == o.seq)) return;
    if (!found && _now().millisecondsSinceEpoch - o.createdMs < editGrace.inMilliseconds) return;
    await _refresh({for (final r in o.data['reads'] as List) '$r'});
    if (found) {
      // before the record goes: if the app dies here, it is asked again
      if (o.isPurchase) await onListSaved?.call(o.inv);
      return _drop(o);
    }
    o
      ..state = 'failed'
      ..error = 'lost';
    await _save(o);
    revision++;
    onChanged();
  }

  /// A queued list: done when its move is there, else written now. The write
  /// refuses a list that exists, so it cannot go in twice.
  Future<bool> _sendPurchase(OutboxOp o) async {
    final build = purchasePlan;
    if (build == null) return false;
    final move = o.data['move'] as String;
    final reads = <String>{for (final r in o.data['reads'] as List) '$r'};
    Future<bool> arrived() async {
      await _refresh(reads);
      await onListSaved?.call(o.inv);
      await _drop(o);
      return true;
    }

    Future<bool> refused(String why) async {
      o
        ..state = 'failed'
        ..error = why;
      await _save(o);
      revision++;
      onChanged();
      return true;
    }

    _editing.add(o.seq);
    try {
      final there = await _fetch(['pharmacy_moves/$move', 'pharmacy_moves/$move#0']);
      if (there.values.any((d) => d != null)) return await arrived();
      final built = await build((o.data['intent'] as Map).cast<String, dynamic>());
      await writer.commitPurchase(Role.owner(o.uid), built.reads, built.plan).timeout(purchaseTimeout);
      return await arrived();
    } on EntryExists {
      return await arrived();
    } on SaleBlocked catch (e) {
      return await refused(e.message);
    } on ArgumentError {
      return await refused('رفض التطبيق القائمة: تغيّرت بياناتها');
    } on RemoteError catch (e) {
      return e.code != 'aborted' && _editRefused.contains(e.code) ? await refused('رفض الخادم القائمة') : false;
    } catch (_) {
      return false;
    } finally {
      _editing.remove(o.seq);
    }
  }

  /// The user has read that an edit was not saved.
  Future<void> dismissEdit(int seq) async {
    final o = _ops.where((x) => x.seq == seq && x.isEdit && x.failed).firstOrNull;
    if (o != null) await _drop(o);
  }

  Future<void> _requireSelling(Transaction t) async {
    final s = await t.query('device', where: 'key = ?', whereArgs: [_sellingKey]);
    if (s.isEmpty || s.first['value'] != '1') throw SellingDisabled();
  }

  /// A cancel of this invoice that the server has not confirmed yet.
  bool cancelPending(String invId) => _ops.any((o) => o.inv == invId && o.kind == 'cancel');

  /// A refused operation is not on its way, even while its documents are still
  /// being re-read.
  bool isSending(int seq) => _outstanding.keys.any((k) => k.startsWith('$seq:')) && !_ops.any((o) => o.seq == seq && o.failed);

  /// Payments have no stock effect and re-read the server: no approval by age.
  bool isStale(OutboxOp o) => !o.isPayment && !o.isEdit && !o.failed && !o.approved && _now().millisecondsSinceEpoch - o.createdMs > staleAfter.inMilliseconds;

  /// Cached documents of [collection] with the unconfirmed writes on top. The
  /// screens count refused operations too; what a new sale or cancel is built
  /// from leaves them out ([failed] false): their writes are not on their way.
  Map<String, Json> overlay(Map<String, Json> docs, String collection, {bool failed = true}) {
    Map<String, Json>? out;
    for (final o in _ops) {
      if (!failed && o.failed) continue;
      // a refused stock change did not happen: the screens show the server's
      if (o.isStock && !_countsOnStock(o, forWriting: !failed)) continue;
      // a list kept on the phone: its quantities, as worked out when it was saved
      if (o.isPurchase && !o.failed) {
        for (final w in [for (final x in (o.data['shown'] as List? ?? const [])) (x as Map).cast<String, dynamic>()]) {
          final path = w['path'] as String;
          if (!path.startsWith('$collection/')) continue;
          final id = path.substring(collection.length + 1);
          final cur = (out ?? docs)[id];
          if (cur != null) (out ??= Map.of(docs))[id] = applyWrite(cur, w);
        }
      }
      // a new item is not on the server yet: its own documents are made here
      final makes = o.isStock && (o.data['intent'] as Map?)?['type'] == 'new';
      final done = o.done;
      final chunks = o.chunks;
      for (var i = 0; i < chunks.length; i++) {
        if (done.contains(i)) continue;
        for (final w in OutboxOp.writesOf(chunks[i])) {
          final path = w['path'] as String;
          if (!path.startsWith('$collection/')) continue;
          final id = path.substring(collection.length + 1);
          final cur = (out ?? docs)[id];
          if (cur == null && !(makes && (w['m'] == 'set' || w['m'] == 'setMerge'))) continue;
          (out ??= Map.of(docs))[id] = applyWrite(cur ?? <String, dynamic>{}, w);
        }
      }
    }
    return out ?? docs;
  }

  /// Whether a stock change that has not arrived is still to be expected.
  bool _countsOnStock(OutboxOp o, {bool forWriting = false}) {
    if (o.failed) return false;
    if (!isStale(o)) return true;
    // an old received quantity is still on the shelf; an old count is not sent
    return o.isReceive && !forWriting;
  }

  /// Documents whose listener updates must wait: a batch touching them was
  /// sent and its effect is still counted by the overlay.
  Set<String> get heldPaths => {
        for (final o in _ops)
          if (!o.failed && !(o.isStock && isStale(o)))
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
    await reread();
    if (gen != _gen || _closed) return;
    final held = <String>{};
    // items with a stock change still on its way: what was done to them
    // afterwards on this phone is sent after it
    final heldItems = <int>{};
    var listWaits = false;
    for (final o in List.of(_ops)) {
      if (gen != _gen || _closed) return;
      // only looked up, never sent; by its author or the manager, who may read
      // what it is about
      if (o.isPurchase && o.data['intent'] != null) {
        if (!o.failed && !listWaits && !_editing.contains(o.seq) && o.uid == user) listWaits = !await _sendPurchase(o);
        continue;
      }
      if (o.isEdit) {
        if (!o.failed && !_editing.contains(o.seq) && (o.uid == user || user == ownerUid)) await _resolveEdit(o);
        continue;
      }
      if (o.uid != user) {
        // never sent from here, but a read may show that it had arrived
        await _settleArrived(gen, o);
        if (o.isStock && _ops.any((x) => x.seq == o.seq)) await _rebuildAfter(o);
        // a payment on a sale that has not arrived waits for it
        if (o.kind == 'sale' && _ops.any((x) => x.seq == o.seq)) held.add(o.inv);
        continue;
      }
      if (o.isPayment) {
        if (!o.failed) await _sendPayments(gen, o, held);
        if (gen != _gen) return;
        continue;
      }
      if (o.isStock) {
        final arrived = !o.failed && await _sendStock(gen, o);
        if (gen != _gen) return;
        if (!arrived) {
          if (o.failed || isStale(o)) {
            await _rebuildAfter(o);
          } else {
            heldItems.add(o.pid);
          }
        }
        continue;
      }
      if (held.contains(o.inv)) continue;
      if (heldItems.any(o.touchesItem)) {
        held.add(o.inv);
        continue;
      }
      if (o.failed || !await _send(gen, o)) held.add(o.inv);
      if (gen != _gen) return;
    }
    if (_behind || _ops.any((o) => (o.uid == user || (o.isEdit && user == ownerUid)) && !o.failed)) {
      _retry?.cancel();
      _retry = Timer(retryDelay, () => unawaited(pump()));
    }
  }

  /// A stock change that is not on the server and may never be: sales and
  /// cancels made after it were built with its batches, so what they write is
  /// worked out anew from the server's stock when they are sent.
  Future<void> _rebuildAfter(OutboxOp stock) async {
    for (final o in List.of(_ops)) {
      if (o.seq <= stock.seq || (o.kind != 'sale' && o.kind != 'cancel') || o.data['rebuild'] == true || !o.touchesItem(stock.pid)) continue;
      o.data['rebuild'] = true;
      await _save(o);
    }
  }

  /// Confirms the chunks of another account's operation that did arrive.
  Future<void> _settleArrived(int gen, OutboxOp o) async {
    for (final i in o.sent.difference(o.done)) {
      if (_outstanding.containsKey('${o.seq}:$i')) continue;
      if (o.isPayment) {
        try {
          final doc = await _invoice(str(o.chunks[i]['inv']));
          if (gen != _gen || _closed) return;
          if (hasPid(doc, (o.chunks[i]['pay'] as Map)['pid'])) await _confirmPay(o, i, doc);
        } catch (_) {
          return;
        }
        continue;
      }
      try {
        final there = await _isThere(o, o.chunks[i]);
        if (gen != _gen || _closed) return;
        if (there) await _confirm(o, i);
      } catch (_) {
        return;
      }
    }
  }

  Future<Json?> _invoice(String id) => remote.getDoc('pharmacy_invoices', id).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout'));

  /// Each invoice of a payment stands alone: one refusal does not stop the rest.
  Future<void> _sendPayments(int gen, OutboxOp o, Set<String> held) async {
    for (var i = 0; i < o.chunks.length; i++) {
      if (o.done.contains(i) || o.bad.containsKey(i) || held.contains(o.chunks[i]['inv'])) continue;
      if (_discarding.contains(o.seq)) return;
      final key = '${o.seq}:$i';
      final running = _outstanding[key] ??= _pay(o, i).whenComplete(() {
        _outstanding.remove(key);
        if (!_closed) onChanged();
      });
      if (!await running || gen != _gen) return;
    }
    if (_closed || o.failed || o.bad.isEmpty || o.done.length + o.bad.length < o.chunks.length) return;
    o
      ..state = 'failed'
      ..error = 'payment';
    await _save(o);
    revision++;
    onChanged();
    _wake(o.seq);
  }

  /// False: try again later.
  Future<bool> _pay(OutboxOp o, int i) async {
    final inv = str(o.chunks[i]['inv']);
    final pay = (o.chunks[i]['pay'] as Map).cast<String, dynamic>();
    if (!o.sent.contains(i)) (o.data['sent'] as List).add(i);
    await _save(o);
    final PayResult r;
    try {
      r = await writer.commitPayment(inv, pay);
    } catch (e) {
      final code = e is RemoteError ? e.code : (e is ArgumentError ? 'invalid-argument' : 'unknown');
      if (_transient.contains(code) || code == 'failed-precondition') return false;
      try {
        final doc = await _invoice(inv);
        if (hasPid(doc, pay['pid'])) return _confirmPay(o, i, doc);
      } on RemoteError catch (read) {
        if (!read.isPermission) return false;
      } catch (_) {
        return false;
      }
      return _refusePay(o, i, code);
    }
    if (r.outcome == PayOutcome.applied || r.outcome == PayOutcome.duplicate) return _confirmPay(o, i, r.invoice);
    return _refusePay(o, i, r.outcome.name, cache: true, invoice: r.invoice);
  }

  Future<bool> _refusePay(OutboxOp o, int i, String reason, {bool cache = false, Json? invoice}) async {
    if (_closed) return false;
    (o.data['bad'] ??= <String, dynamic>{})['$i'] = reason;
    await db.raw.transaction((t) async {
      if (cache) await _cacheInvoice(t, str(o.chunks[i]['inv']), invoice, null);
      await t.update('outbox', {'json': jsonEncode(o.data)}, where: 'seq = ?', whereArgs: [o.seq]);
    });
    await onPaid?.call();
    revision++;
    onChanged();
    return true;
  }

  /// The server's copy of a paid invoice. A cached copy that already shows
  /// [pid] may be newer (another payment since) and stays.
  Future<void> _cacheInvoice(Transaction t, String id, Json? doc, Object? pid) async {
    final old = await t.query('invoices', where: 'id = ?', whereArgs: [id]);
    if (doc == null || doc['deleted'] == true) {
      await t.delete('invoices', where: 'id = ?', whereArgs: [id]);
      return;
    }
    if (pid != null && old.isNotEmpty && hasPid((jsonDecode(old.first['json'] as String) as Map).cast<String, dynamic>(), pid)) return;
    await t.insert('invoices', LocalDb.invoiceRow(id, old.isEmpty ? 0 : old.first['su_ms'] as int, {...doc, 'id': id}..remove('_su')), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<bool> _confirmPay(OutboxOp o, int i, Json? doc) async {
    if (_closed) return false;
    if (!o.done.contains(i)) (o.data['done'] as List).add(i);
    (o.data['bad'] as Map?)?.remove('$i');
    final finished = o.done.length == o.chunks.length;
    await db.raw.transaction((t) async {
      await _cacheInvoice(t, str(o.chunks[i]['inv']), doc, (o.chunks[i]['pay'] as Map)['pid']);
      if (finished) {
        await t.delete('outbox', where: 'seq = ?', whereArgs: [o.seq]);
      } else {
        await t.update('outbox', {'json': jsonEncode(o.data)}, where: 'seq = ?', whereArgs: [o.seq]);
      }
    });
    // the list takes the server copy before the pending mark goes
    await onPaid?.call();
    if (finished) _ops.removeWhere((x) => x.seq == o.seq);
    revision++;
    onChanged();
    if (finished) _wake(o.seq);
    return true;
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
        if (o.data['rebuild'] == true) {
          if (!await _rebuild(o, i)) return false;
          if (gen != _gen || _closed || _discarding.contains(o.seq)) return false;
        }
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

  /// Writes chunk [i] anew from the server's catalogue and stock; it is known
  /// not to be there. False: not now, or (marked failed) not at all.
  Future<bool> _rebuild(OutboxOp o, int i) async {
    final chunk = o.chunks[i];
    final stored = Chunk(chunk['move'] as String, OutboxOp.writesOf(chunk));
    final Map<String, Json?> docs;
    try {
      docs = await _fetch({
        for (final p in OutboxOp.touched(chunk)) ...['pharmacy_products/${p.split('/')[1]}', 'pharmacy_stock/${p.split('/')[1]}']
      });
    } on RemoteError catch (e) {
      if (e.isPermission) await _fail(o, e.code);
      return false;
    } catch (_) {
      return false;
    }
    Json? product(int id) {
      final pub = docs['pharmacy_products/$id'];
      return pub == null ? null : mergeProduct(pub, docs['pharmacy_stock/$id'], null);
    }

    final Chunk built;
    try {
      built = rebuildChunk(stored: stored, invoice: o.invoice, cancel: o.kind == 'cancel', product: product, rawStock: (id) => docs['pharmacy_stock/$id']);
    } on SaleBlocked {
      await _fail(o, 'not-found');
      return false;
    }
    for (final w in built.writes) {
      checkWritePath(w['path'] as String);
    }
    o.data['chunks'][i] = built.toJson();
    await _save(o);
    revision++;
    onChanged();
    return true;
  }

  /// Null when the server could not be asked.
  Future<bool?> _moveExists(OutboxOp o, Map chunk) async {
    try {
      return await _isThere(o, chunk);
    } on RemoteError catch (e) {
      // any active account may read a move: a refusal means the account is not allowed
      if (e.isPermission) await _fail(o, e.code);
      return null;
    } catch (_) {
      return null;
    }
  }

  bool _ourMove(OutboxOp o, Json? move) => move != null && move['uid'] == o.intent['uid'] && move['ts'] == o.intent['ts'];

  /// Whether the server has this chunk. A stock change with no quantity has no
  /// move: the product then carries its time of change.
  Future<bool> _isThere(OutboxOp o, Map chunk) async {
    Future<Json?> read(String c, String id) => remote.getDoc(c, id).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout'));
    final move = chunk['move'] as String;
    if (o.isNew) {
      // the id is a time: a move under it may be another phone's item
      final m = await read('pharmacy_moves', 'n${o.pid}');
      return _ourMove(o, m);
    }
    if (move.isEmpty) return (await read('pharmacy_products', '${o.pid}'))?['mt'] == o.intent['mt'];
    final path = move.split('/');
    return await read(path[0], path[1]) != null;
  }

  /// One stock change. A received quantity is written anew onto the server's
  /// stock each time; a count or an edit is sent only onto the stock it was
  /// made from. True when it is on the server.
  Future<bool> _sendStock(int gen, OutboxOp o) async {
    if (o.done.contains(0)) return true;
    final key = '${o.seq}:0';
    if (_discarding.contains(o.seq)) return false;
    var running = _outstanding[key];
    if (running == null) {
      if (o.sent.contains(0)) {
        final there = await _moveExists(o, o.chunks[0]);
        if (gen != _gen || there == null) return false;
        if (there) return _confirm(o, 0);
      }
      if (isStale(o)) return false;
      final codes = o.isNew ? newItemCodes(o.intent) : const <String>[];
      if (codes.isNotEmpty && codeCheck != null) {
        final c = codeCheck!(codes, o.pid);
        if (!c.ready) return false;
        if (c.taken) {
          await _fail(o, 'barcode');
          return false;
        }
      }
      // the form's cost may have its own document: a phone that saved with no
      // connection cannot know, so the manager's is asked for here
      final isForm = o.intent['type'] == 'form';
      final costPath = isForm && (o.intent['ctx'] as Map)['owner'] == true ? 'pharmacy_cost/${o.pid}' : null;
      final Map<String, Json?> docs;
      try {
        docs = await _fetch(['pharmacy_products/${o.pid}', 'pharmacy_stock/${o.pid}', if (o.isNew) newItemMove(o.pid), if (costPath != null) ...[costPath, 'pharmacy_cost/_meta']]);
      } on RemoteError catch (e) {
        if (e.isPermission) await _fail(o, e.code);
        return false;
      } catch (_) {
        return false;
      }
      if (gen != _gen || _closed || _discarding.contains(o.seq)) return false;
      final pub = docs['pharmacy_products/${o.pid}'], stock = docs['pharmacy_stock/${o.pid}'];
      if (o.isNew) {
        // ours after all (it arrived since it was asked about): done
        if (_ourMove(o, docs[newItemMove(o.pid)])) return _confirm(o, 0);
        // otherwise whatever is under this id is someone else's and must not
        // be overwritten
        if (pub != null || stock != null || docs[newItemMove(o.pid)] != null) {
          await _fail(o, 'clash');
          return false;
        }
      } else if (pub == null || stock == null) {
        await _fail(o, 'not-found');
        return false;
      } else if (o.isReceive) {
        final Chunk built;
        try {
          built = buildStockChunk(pub: pub, stock: stock, intent: o.intent);
          for (final w in built.writes) {
            checkWritePath(w['path'] as String);
          }
        } on SaleBlocked {
          await _fail(o, 'changed');
          return false;
        }
        o.data['chunks'] = [built.toJson()];
        await _save(o);
        revision++;
        onChanged();
      } else if (basisOf(o.intent, pub, stock, costPath == null ? null : docs[costPath]) != o.data['basis']) {
        await _fail(o, 'changed');
        return false;
      } else if (isForm && o.sent.isEmpty) {
        // built again from what the server holds now
        final Chunk built;
        try {
          final split = docs['pharmacy_cost/_meta']?['on'] == true;
          built = buildStockChunk(pub: pub, stock: stock, intent: {
            ...o.intent,
            'ctx': {...(o.intent['ctx'] as Map), 'split': split, 'cost': split ? docs[costPath] : null},
          });
          for (final w in built.writes) {
            final path = w['path'] as String;
            path.startsWith('pharmacy_cost/') ? checkCostWrite(w) : checkWritePath(path);
          }
        } on SaleBlocked {
          await _fail(o, 'changed');
          return false;
        }
        o.data['chunks'] = [built.toJson()];
        await _save(o);
      }
      if (_discarding.contains(o.seq)) return false;
      running = _outstanding[key] ??= _commit(o, 0).whenComplete(() {
        _outstanding.remove(key);
        if (!_closed) onChanged();
      });
    }
    return running;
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
      var there = await _moveExists(o, chunk);
      if (there == true) return _confirm(o, i);
      var reason = code;
      // refused because another phone took the id in between
      if (there == false && o.isNew && code == 'permission-denied') {
        try {
          final m = await remote.getDoc('pharmacy_moves', 'n${o.pid}');
          if (_ourMove(o, m)) return _confirm(o, i);
          if (m != null) reason = 'clash';
        } catch (_) {}
      }
      if (there == false) await _fail(o, reason);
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
    final before = o.data['before'];
    if (o.kind == 'cancel') {
      // not cancelled after all: the debt shows again at once
      if (!o.done.contains(0) && before is Map) {
        await db.raw.insert('invoices', LocalDb.invoiceRow(o.inv, 0, before.cast<String, dynamic>()), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await onPaid?.call();
    }
    revision++;
    onChanged();
    _wake(o.seq);
    await _refresh({for (final c in o.chunks) ...OutboxOp.touched(c), if (o.kind == 'cancel') 'pharmacy_invoices/${o.inv}'});
  }

  /// Invoices whose cached copy is the phone's own: a sale not fully there, a
  /// cancel on its way. Server copies wait for them.
  Set<String> get changingInvoices => {
        for (final o in _ops)
          if (o.kind == 'sale' || (o.kind == 'cancel' && !o.failed)) o.inv
      };

  static const rereadPrefix = 'reread:';
  Future<void>? _rereading;

  /// A re-read failed and is owed: the retry timer runs for it too.
  bool _behind = false;

  /// Reads from the server what a listener update was not applied to. The marks
  /// are stored, so nothing is lost past a cursor or an app restart.
  Future<void> reread() => _rereading ??= _reread().whenComplete(() => _rereading = null);

  Future<void> _reread() async {
    final rows = await db.raw.query('meta', where: 'key LIKE ?', whereArgs: ['$rereadPrefix%']);
    if (rows.isEmpty) return;
    final held = {...heldPaths, for (final id in changingInvoices) 'pharmacy_invoices/$id'};
    final paths = [for (final r in rows) (r['key'] as String).substring(rereadPrefix.length)].where((p) => !held.contains(p)).toList();
    if (paths.isEmpty) return;
    try {
      final docs = await _fetch(paths);
      if (_closed) return;
      await onConfirmed?.call(docs);
      var invoices = false;
      await db.raw.transaction((t) async {
        for (final e in docs.entries) {
          final p = e.key.split('/');
          if (p[0] == 'pharmacy_invoices' && !changingInvoices.contains(p[1])) {
            invoices = true;
            await _cacheInvoice(t, p[1], e.value, null);
          }
          await t.delete('meta', where: 'key = ?', whereArgs: ['$rereadPrefix${e.key}']);
        }
      });
      if (invoices) await onPaid?.call();
      _behind = false;
    } catch (_) {
      // offline, or a write of this phone still on its way: the marks stay
      _behind = true;
      if (!_closed && !(_retry?.isActive ?? false)) _retry = Timer(retryDelay, () => unawaited(pump()));
    }
  }

  Future<Map<String, Json?>> _fetch(Iterable<String> paths) async {
    final docs = <String, Json?>{};
    final all = paths.toList();
    // a few at a time: a long list has some hundreds of documents
    for (var i = 0; i < all.length; i += readsAtOnce) {
      await Future.wait([
        for (final path in all.skip(i).take(readsAtOnce))
          () async {
            final p = path.split('/');
            docs[path] = await remote.getDoc(p[0], p[1]).timeout(const Duration(seconds: 10), onTimeout: () => throw RemoteError('timeout'));
          }()
      ]);
    }
    return docs;
  }

  /// Brings the cache up to date after listener updates were held back.
  /// Reads [paths] again from the server (after a write made elsewhere).
  Future<void> rereadPaths(Set<String> paths) => _refresh(paths);

  Future<void> _refresh(Set<String> paths) async {
    if (paths.isEmpty || _closed) return;
    final b = db.raw.batch();
    for (final p in paths) {
      b.insert('meta', {'key': '$rereadPrefix$p', 'value': '1'}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await b.commit(noResult: true);
    // a run already under way may not have seen the new marks
    await _rereading;
    await reread();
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
          await t.insert('invoices', LocalDb.invoiceRow(p[1], intOf(e.value!['_su']), Map.of(e.value!)..remove('_su')), conflictAlgorithm: ConflictAlgorithm.replace);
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
    if (o == null || o.isEdit) return;
    // a refused or old count is never sent: it is counted again
    if (o.isFinalOnce && (o.failed || isStale(o))) return;
    // sent again much later: what it writes is worked out anew (see _rebuild)
    if (!o.isPayment && !o.isStock && (o.failed || isStale(o))) o.data['rebuild'] = true;
    // another item has this id: the same item is saved under a new one
    if (o.isNew && o.error == 'clash') _renumber(o);
    o
      ..state = 'pending'
      ..error = null;
    o.data['approved'] = true;
    o.data.remove('bad');
    await _save(o);
    revision++;
    onChanged();
    await pump();
  }

  void _renumber(OutboxOp o) {
    final at = serverNow;
    var id = at.millisecondsSinceEpoch;
    if (id <= o.pid) id = o.pid + 1;
    final intent = <String, dynamic>{...o.intent, 'pid': id, 'ts': '${at.toUtc().toIso8601String().substring(0, 23)}Z', 'mt': at.millisecondsSinceEpoch};
    final chunk = buildNewItem(intent);
    for (final w in chunk.writes) {
      checkWritePath(w['path'] as String);
    }
    o.data
      ..['intent'] = intent
      ..['chunks'] = [chunk.toJson()]
      ..['sent'] = <int>[]
      ..['done'] = <int>[];
  }

  /// Asks the server what happened to the chunks that were sent. Chunks that
  /// did arrive are confirmed on the way.
  Future<DiscardState> probeDiscard(int seq, {required String user, required bool owner}) async {
    final o = _ops.where((x) => x.seq == seq).firstOrNull;
    if (o == null) return DiscardState.arrived;
    if (!owner && o.uid != user) return DiscardState.forbidden;
    if (isSending(seq)) return DiscardState.sending;
    for (final i in o.sent.difference(o.done)) {
      if (o.isPayment) {
        // a payment has no move: the invoice says whether its pid is there
        try {
          final doc = await _invoice(str(o.chunks[i]['inv']));
          if (hasPid(doc, (o.chunks[i]['pay'] as Map)['pid']) && !await _confirmPay(o, i, doc)) return DiscardState.offline;
        } catch (_) {
          return DiscardState.offline;
        }
        continue;
      }
      final bool there;
      try {
        there = await _isThere(o, o.chunks[i]);
      } catch (_) {
        return DiscardState.offline;
      }
      if (there && !await _confirm(o, i)) return DiscardState.offline;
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
      if (o.isStock) await _rebuildAfter(o);
      await db.raw.transaction((t) async {
        await t.delete('outbox', where: 'seq = ?', whereArgs: [seq]);
        // chunk 0 carries the invoice: without it the phone's copy goes back
        if (!o.done.contains(0)) {
          final before = o.data['before'];
          if (o.kind == 'sale') {
            await t.delete('invoices', where: 'id = ?', whereArgs: [o.inv]);
          } else if (before is Map) {
            await t.insert('invoices', LocalDb.invoiceRow(o.inv, 0, before.cast<String, dynamic>()), conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      });
      _ops.removeWhere((x) => x.seq == seq);
      if (o.kind == 'cancel') await onPaid?.call();
      revision++;
      onChanged();
      _wake(seq);
      // the server says what the invoice is now
      await _refresh({for (final c in o.chunks) ...OutboxOp.touched(c), if (o.kind == 'cancel' || (o.kind == 'sale' && o.done.contains(0))) 'pharmacy_invoices/${o.inv}'});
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
