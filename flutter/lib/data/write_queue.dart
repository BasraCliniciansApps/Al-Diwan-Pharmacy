// The writes made in one transaction (list, ledger and merge changes, invoice
// edits and removals, item removal, shared settings) with no connection: what
// they write is worked out from the phone's copy, kept, shown, and sent when
// the server answers. It is sent only if the server still holds what it was
// worked out from; else it stays, refused, for the user to do again.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/list_edits.dart';
import '../core/list_pay.dart';
import '../core/merge.dart';
import '../core/roles.dart';
import '../core/sale/apply.dart';
import '../core/stock_edit.dart' show canonJson;
import 'cloud_writer.dart';
import 'local_db.dart';
import 'remote_source.dart';

/// The server already holds what waits: its answer was lost.
class _There implements Exception {}

class WriteQueue implements CloudWriter {
  WriteQueue(this.inner, {required this.db, required this.local, required this.fresh, required this.role, required this.online, required this.onChanged, this.wait = const Duration(seconds: 8), this.retryDelay = const Duration(seconds: 30)});

  final CloudWriter inner;
  final LocalDb db;

  /// The phone's copy of a document by its path; null: none.
  final Json? Function(String path) local;
  final Role? Function() role;

  /// The server's document by its path; null: none. Throws RemoteError.
  final Future<Json?> Function(String path) fresh;

  /// A read from the server answers. Only a write that was never sent is kept:
  /// one that was sent and not answered is left to its caller.
  final Future<bool> Function() online;
  final void Function() onChanged;
  final Duration wait, retryDelay;

  static const _key = 'write_queue';

  /// [{id, uid, kind, args, writes, basis, error}]
  List<Json> waiting = [];
  int revision = 0;
  Timer? _retry;
  Future<void>? _flushing;
  bool _closed = false;

  Future<void> load() async {
    final v = await db.getDevice(_key);
    waiting = v == null || v.isEmpty ? [] : [for (final x in jsonDecode(v) as List) (x as Map).cast<String, dynamic>()];
    revision++;
    _later();
  }

  Future<void> _store(List<Json> list) async {
    waiting = list;
    revision++;
    await db.setDevice(_key, jsonEncode(list));
    onChanged();
  }

  static bool _offline(Object e) => e is RemoteError && const {'unavailable', 'deadline-exceeded', 'timeout', 'network-request-failed'}.contains(e.code);

  Future<T> _try<T>(Future<T> Function() f) => f().timeout(wait, onTimeout: () => throw RemoteError('timeout'));

  /// A document as the phone shows it: its copy, with what waits on top.
  Json? _doc(String path) {
    var d = local(path);
    for (final q in waiting) {
      if (str(q['error']).isNotEmpty) continue;
      for (final w in _writes(q)) {
        if (w['path'] != path) continue;
        d = w['m'] == 'delete' ? null : applyWrite(d ?? <String, dynamic>{}, w);
      }
    }
    return d == null ? null : (Map<String, dynamic>.of(d)..remove('_su'));
  }

  static List<Json> _writes(Json q) => [for (final w in (q['writes'] as List? ?? const [])) (w as Map).cast<String, dynamic>()];

  /// The part of the read documents that must not have changed.
  static String _basis(Map<String, Json?> docs) {
    Object? part(String path, Json? d) {
      if (d == null) return null;
      if (path.endsWith('/_meta') || path.endsWith('/_setup')) return d['on'] == true;
      if (path == 'pharmacy/metadata') return [d['pricingCfg'], d['scan']];
      return Map<String, dynamic>.of(d)
        ..remove('_su')
        ..remove('id');
    }

    return canonJson({for (final e in docs.entries) e.key: part(e.key, e.value)});
  }

  static List<String> _itemPaths(Role by, int pid) => ['pharmacy_products/$pid', 'pharmacy_stock/$pid', if (by.owner) 'pharmacy_cost/$pid'];

  /// An item kept for removal is removed only if the server still holds it as
  /// the phone did: a delivery or a change from another phone stops it. One
  /// already gone passes (the write itself does nothing then).
  Future<void> _unchangedItem(Role by, int pid, String basis) async {
    final now = <String, Json?>{};
    for (final path in _itemPaths(by, pid)) {
      final d = await fresh(path);
      now[path] = d == null
          ? null
          : ((by.owner ? Map<String, dynamic>.of(d) : stripCost(d))
            ..remove('_su')
            ..remove('id'));
    }
    if (now['pharmacy_products/$pid'] == null) return;
    if (_basis(now) != basis) throw ListRefused('تغيّرت المادة في السحابة قبل رفع الحذف. راجعها ثم أعد الحذف إن لزم.');
  }

  Future<void> _add(Role by, String kind, Json args, {List<Map<String, dynamic>> writes = const [], String basis = ''}) async {
    await _store([
      ...waiting,
      {'id': '${DateTime.now().microsecondsSinceEpoch}', 'uid': by.uid, 'kind': kind, 'args': args, 'writes': writes, 'basis': basis, 'error': ''}
    ]);
    _later();
  }

  /// A change worked out by [plan]: online, or kept from the phone's copy.
  /// Behind others that wait, it waits too.
  Future<void> _planned(String kind, Json args, List<String> reads, ListPlan plan, Future<void> Function(ListPlan) send) async {
    if (waiting.every((q) => str(q['error']).isNotEmpty) && await online()) return send(plan);
    final by = role();
    if (by == null) throw RemoteError('unavailable');
    final docs = {for (final p in reads) p: _doc(p)};
    final basis = _basis(docs);
    // a plan that refuses does so now, to whoever asked
    final writes = plan(docs);
    await _add(by, kind, {...args, 'reads': reads}, writes: writes, basis: basis);
  }

  @override
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan) =>
      _planned('list', {'what': listId}, reads, plan, (p) => inner.commitListChange(by, listId, reads, p));

  @override
  Future<void> commitEdit(List<String> reads, EditPlan plan) => _planned('edit', {}, reads, plan, (p) => inner.commitEdit(reads, p));

  /// A write that only needs its own arguments again.
  Future<T> _plain<T>(Role by, String kind, Json args, Future<T> Function() send, T Function() kept, {List<Map<String, dynamic>> writes = const [], String basis = ''}) async {
    if (waiting.every((q) => str(q['error']).isNotEmpty) && await online()) return send();
    final out = kept();
    await _add(by, kind, args, writes: writes, basis: basis);
    return out;
  }

  @override
  Future<Json> commitShared(Role by, String field, Json changes) {
    checkShared(by, field, changes);
    return _plain(by, 'shared', {'field': field, 'changes': changes}, () => inner.commitShared(by, field, changes), () {
      final old = (_doc('pharmacy/metadata') ?? const {})[field];
      if (old is! Map) throw RemoteError('no-field');
      return {...old.cast<String, dynamic>(), ...changes};
    });
  }

  @override
  Future<void> commitNoRound(Role by, int pid, bool on, int mt) => _plain(by, 'noRound', {'pid': pid, 'on': on, 'mt': mt}, () => inner.commitNoRound(by, pid, on, mt), () {});

  @override
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks) =>
      _plain(by, 'invoiceDelete', {'invId': invId, 'marks': marks}, () => inner.commitInvoiceDelete(by, invId, marks), () {},
          // shown as removed while it waits
          writes: [{'m': 'update', 'path': 'pharmacy_invoices/$invId', 'data': {...marks}}]);

  @override
  Future<void> commitItemDelete(Role by, int pid, Json entry, Json log, String logId) =>
      _plain(by, 'itemDelete', {'pid': pid, 'entry': entry, 'log': log, 'logId': logId}, () => inner.commitItemDelete(by, pid, entry, log, logId), () {},
          basis: _basis({for (final path in _itemPaths(by, pid)) path: _doc(path)}));

  // these have their own queues
  @override
  Future<PayResult> commitPayment(String invId, Json pay) => inner.commitPayment(invId, pay);
  @override
  Future<void> commitCountList(Role by, Json list, {required bool create}) => inner.commitCountList(by, list, create: create);
  @override
  Future<void> commitCountDelete(Role by, String id) => inner.commitCountDelete(by, id);

  @override
  Future<void> commitSnap(Role by, Json snap) => inner.commitSnap(by, snap);

  @override
  Future<void> commitSnapDelete(Role by, String id) => inner.commitSnapDelete(by, id);
  @override
  Future<bool> commitExpense(Role by, Json expense) => inner.commitExpense(by, expense);
  @override
  Future<bool> commitFollowup(Role by, Json doc, {required bool create}) => inner.commitFollowup(by, doc, create: create);
  @override
  Future<void> deleteFollowup(Role by, String id) => inner.deleteFollowup(by, id);
  @override
  Future<void> commitDoctorPage(Role by, String tok, Json doc) => inner.commitDoctorPage(by, tok, doc);
  @override
  Future<void> deleteDoctorPage(Role by, String tok) => inner.deleteDoctorPage(by, tok);
  @override
  Future<void> deleteDoctorMiss(Role by, String tok, String key) => inner.deleteDoctorMiss(by, tok, key);
  @override
  Future<void> deleteDoctorRequest(Role by, String id) => inner.deleteDoctorRequest(by, id);
  @override
  Future<bool> commitSupplierPay(Role by, Json pay) => inner.commitSupplierPay(by, pay);
  @override
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked) => inner.commitListPay(by, pay, linked);
  @override
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan) => inner.commitPurchase(by, reads, plan);
  @override
  Future<void> commitMissed(Role by, Json request) => inner.commitMissed(by, request);
  @override
  Future<bool> commitWanted(Role by, Json request) => inner.commitWanted(by, request);
  @override
  Future<void> deleteWanted(Role by, String id) => inner.deleteWanted(by, id);
  @override
  Future<void> commit(List<Map<String, dynamic>> writes) => inner.commit(writes);

  Future<void> flush() => _flushing ??= _flush().whenComplete(() => _flushing = null);

  Future<void> _flush() async {
    final me = role();
    if (me == null || _closed) return;
    for (final q in List.of(waiting)) {
      if (str(q['error']).isNotEmpty || q['uid'] != me.uid) continue;
      String why = '';
      try {
        await _try(() => _send(me, q));
      } on RemoteError catch (e) {
        if (_offline(e) || e.code == 'aborted') break;
        why = 'رفض الخادم الحفظ';
      } on _There {
        why = '';
      } on ListRefused catch (e) {
        why = e.message;
      } catch (_) {
        why = 'تغيّرت البيانات في السحابة قبل الرفع. أعد العملية.';
      }
      await _store([
        for (final x in waiting)
          if (x['id'] != q['id']) x else if (why.isNotEmpty) {...x, 'error': why}
      ]);
    }
    _later();
  }

  /// Every write that can be checked is already on the server. A write with a
  /// marker (a count up, the server's time) says nothing by itself.
  bool _there(Json q, Map<String, Json?> docs) {
    var checked = 0;
    for (final w in _writes(q)) {
      final path = w['path'] as String;
      if (!docs.containsKey(path)) continue;
      final d = docs[path];
      if (w['m'] == 'delete') {
        if (d != null) return false;
        checked++;
        continue;
      }
      for (final e in (w['data'] as Map).entries) {
        if (e.key == '_su' || e.value is Map && (e.value as Map).keys.any((k) => '$k'.startsWith(r'$'))) continue;
        if (d == null || canonJson(d['${e.key}']) != canonJson(e.value)) return false;
        checked++;
      }
    }
    return checked > 0;
  }

  Future<void> _send(Role by, Json q) {
    final a = (q['args'] as Map).cast<String, dynamic>();
    final reads = [for (final r in (a['reads'] as List? ?? const [])) str(r)];
    // what the phone worked out, onto the server only as it was then
    List<Map<String, dynamic>> plan(Map<String, Json?> docs) {
      if (_there(q, docs)) throw _There();
      if (_basis({for (final p in reads) p: docs[p]}) != q['basis']) throw ListRefused('تغيّرت البيانات في السحابة قبل الرفع. أعد العملية.');
      return _writes(q);
    }

    Json map(String k) => (a[k] as Map).cast<String, dynamic>();
    return switch (str(q['kind'])) {
      'list' => inner.commitListChange(by, str(a['what']), reads, plan),
      'edit' => inner.commitEdit(reads, plan),
      'shared' => inner.commitShared(by, str(a['field']), map('changes')),
      'noRound' => inner.commitNoRound(by, intOf(a['pid']), a['on'] == true, intOf(a['mt'])),
      'invoiceDelete' => inner.commitInvoiceDelete(by, str(a['invId']), map('marks')),
      'itemDelete' => _unchangedItem(by, intOf(a['pid']), str(q['basis'])).then((_) => inner.commitItemDelete(by, intOf(a['pid']), map('entry'), map('log'), str(a['logId']))),
      _ => Future.error(StateError('unknown')),
    };
  }

  /// What a waiting change is, for the pending page.
  static String label(Json q) {
    final what = switch (str(q['kind'])) {
      'edit' => 'تعديل فاتورة',
      'invoiceDelete' => 'حذف فاتورة',
      'itemDelete' => 'حذف مادة',
      'shared' => 'تعديل إعدادات',
      'noRound' => 'تعديل «تسوية السعر»',
      _ => 'تعديل في السجلات',
    };
    return what;
  }

  /// A waiting change writes to [path].
  bool touches(String path) => waiting.any((q) =>
      str(q['error']).isEmpty && (_writes(q).any((w) => w['path'] == path) || q['kind'] == 'itemDelete' && path.endsWith('/${(q['args'] as Map)['pid']}') && !path.startsWith('pharmacy_invoices/')));

  Future<void> discard(String id) => _store([for (final x in waiting) if (x['id'] != id) x]);

  /// [docs] of [collection] with what waits on top, so the screens show it.
  Map<String, Json> overlay(Map<String, Json> docs, String collection) {
    Map<String, Json>? out;
    for (final q in waiting) {
      if (str(q['error']).isNotEmpty) continue;
      for (final w in _writes(q)) {
        final path = w['path'] as String;
        if (!path.startsWith('$collection/')) continue;
        final id = path.substring(collection.length + 1);
        out ??= Map.of(docs);
        if (w['m'] == 'delete') {
          out.remove(id);
        } else if (out[id] != null || w['m'] == 'set') {
          out[id] = applyWrite(out[id] ?? <String, dynamic>{}, w);
        }
      }
      if (q['kind'] == 'itemDelete' && (collection == 'pharmacy_products' || collection == 'pharmacy_stock')) (out ??= Map.of(docs)).remove('${(q['args'] as Map)['pid']}');
    }
    return out ?? docs;
  }

  void _later() {
    _retry?.cancel();
    if (!_closed && waiting.any((q) => str(q['error']).isEmpty)) _retry = Timer(retryDelay, () => unawaited(flush().catchError((Object _) {})));
  }

  void close() {
    _closed = true;
    _retry?.cancel();
  }
}
