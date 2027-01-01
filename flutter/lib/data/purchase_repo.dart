// The cache of «الوارد»: purchase lists, suppliers, and the ledger's returns,
// payments and closed months. It holds COST PRICES: only the manager and «purchases» ever read it,
// it is deleted when that right goes, and logout or an account change deletes it
// with the rest of the database. Nothing else in the app reads it. Read only.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/purchase_entry.dart' show purchaseId;
import '../core/purchases.dart';
import '../core/roles.dart';
import 'local_db.dart';
import 'remote_source.dart';

class PurchaseRepo {
  PurchaseRepo({required this.db, required this.remote, required this.onChanged, required this.now, this.onDenied, this.pageSize = 500, this.overlay});

  /// Changes made with no connection, shown on top of the copy.
  final Map<String, Json> Function(Map<String, Json> docs, String collection)? overlay;
  Map<String, List<Json>> _rows = const {};

  /// The copy's own document, without what waits.
  Json? raw(String kind, String id) => data == null ? null : _rows[kind]?.where((x) => jsStr(x['id']) == id).firstOrNull;

  /// The view again, after what waits changed.
  void reoverlay() {
    if (data == null) return;
    List<Json> over(String k, String col) {
      final docs = {for (final d in _rows[k] ?? const <Json>[]) jsStr(d['id']): d};
      final out = overlay?.call(docs, col) ?? docs;
      return [for (final id in out.keys.toList()..sort()) out[id]!];
    }

    data = PurData(purchases: over('pu', 'pharmacy_purchases'), suppliers: over('pusup', 'pharmacy_suppliers'), ledger: over('pulg', 'pharmacy_ledger'));
  }
  final LocalDb db;
  final RemoteSource remote;
  final void Function() onChanged;
  final DateTime Function() now;

  /// The server refused a read: the role may have changed.
  final void Function()? onDenied;
  final int pageSize;

  static const collections = {'pu': 'pharmacy_purchases', 'pusup': 'pharmacy_suppliers', 'pulg': 'pharmacy_ledger'};

  /// As the web: between reads, the overlap of a delta, and between full reads.
  static const every = Duration(minutes: 3), overlapMs = 120000, fullEvery = Duration(hours: 24);

  /// A complete copy, or null. A copy is replaced in one transaction.
  PurData? data;

  /// The last read that succeeded.
  DateTime? updated;
  bool loading = false, offline = false, failed = false, denied = false;

  Role? _role;
  int _gen = 0;
  Future<void> _queue = Future.value();
  Future<void>? _running;

  /// When the last read was tried: automatic reloads wait after a failure too.
  int? _tried;

  bool get allowed {
    final r = _role;
    return r != null && !r.provisional && r.can('purchases');
  }

  Future<T> _locked<T>(Future<T> Function() f) {
    final r = _queue.then((_) => f());
    _queue = r.then<void>((_) {}, onError: (Object _) {});
    return r;
  }

  void _reset() {
    _gen++;
    _running = null;
    _tried = null;
    data = null;
    updated = null;
    loading = offline = failed = denied = false;
  }

  /// Logout or account change (the database itself is wiped by the caller).
  Future<void> stop() async {
    _reset();
    _role = null;
    await _queue;
  }

  Future<void> _delete() => _locked(() => db.commit(clear: [...collections.keys], meta: {
        for (final k in ['pu_full', 'pu_at', 'pu_kinds', 'pu_draft', for (final c in collections.keys) 'pu_cur_$c']) k: null,
      }));

  /// The list being typed in. It holds cost prices: it goes with the cache.
  Future<Json?> readDraft() => _locked(() async {
        final v = allowed ? await db.getMeta('pu_draft') : null;
        return v == null ? null : (jsonDecode(v) as Map).cast<String, dynamic>();
      });

  /// Removes the draft that became the list [listId] (and no other).
  Future<void> dropDraft(String listId) => _locked(() async {
        final v = await db.getMeta('pu_draft');
        if (v != null && purchaseId((jsonDecode(v) as Map).cast<String, dynamic>()) == listId) await db.commit(meta: {'pu_draft': null});
      });

  Future<void> writeDraft(Json? draft) => _locked(() async {
        if (allowed) await db.commit(meta: {'pu_draft': draft == null ? null : jsonEncode(draft)});
      });

  Future<void> setRole(Role role) async {
    // a guessed role (offline, never seen) decides nothing and reads nothing
    if (role.provisional) return stop();
    if (_role != null && _role!.uid != role.uid) await stop();
    _role = role;
    if (!role.can('purchases')) {
      _reset();
      await _delete();
      onChanged();
    }
  }

  /// Opening the screen: the stored copy at once, then what is due.
  Future<void> open() async {
    if (!allowed) return;
    final gen = _gen;
    if (data == null) await _locked(() => _load(gen));
    if (gen != _gen) return;
    onChanged();
    await refresh();
  }

  /// [full] («تحديث»): everything again, so what was deleted goes.
  /// [soon]: read what changed even if the last read was a moment ago.
  Future<void> refresh({bool full = false, bool soon = false}) async {
    if (!allowed) return;
    final running = _running;
    if (running != null) {
      await running;
      if ((!full && !soon) || !allowed) return;
    }
    final gen = _gen;
    final f = _sync(gen, full, soon);
    _running = f;
    try {
      await f;
    } finally {
      if (identical(_running, f)) _running = null;
    }
  }

  Future<void> _load(int gen) async {
    if (gen != _gen) return;
    if (await db.getMeta('pu_full') == null) return;
    final rows = <String, List<Json>>{};
    for (final k in collections.keys) {
      final m = await db.load(k);
      rows[k] = [for (final id in m.keys.toList()..sort()) m[id]!];
    }
    final at = int.tryParse(await db.getMeta('pu_at') ?? '');
    if (gen != _gen) return;
    data = PurData(purchases: rows['pu']!, suppliers: rows['pusup']!, ledger: rows['pulg']!);
    _rows = rows;
    reoverlay();
    updated = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
  }

  /// The ledger events the cache keeps; a copy made with fewer is read again whole.
  static const ledgerKinds = ['ret', 'pay', 'close', 'recv', 'breq', 'bimp', 'pharm', 'xfer', 'xpay', 'exp', 'finset'];

  /// What the cache keeps of a document; null: not kept (or no longer).
  static DocRow? _row(String kind, RemoteDoc d) {
    if (!truthy(d.data['id'])) return null;
    if (kind == 'pulg' && (truthy(d.data['del']) || !ledgerKinds.contains(d.data['kind']))) return null;
    return (id: d.id, su: intOf(d.data['_su']), data: Map<String, dynamic>.of(d.data)..remove('_su'));
  }

  Future<T> _net<T>(Future<T> f) => f.timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));

  Future<void> _sync(int gen, bool force, bool soon) async {
    final at = int.tryParse(await db.getMeta('pu_at') ?? '');
    final fullAt = int.tryParse(await db.getMeta('pu_full') ?? '');
    final kinds = await db.getMeta('pu_kinds');
    if (gen != _gen) return;
    final t = now().millisecondsSinceEpoch;
    final tried = _tried;
    if (!force && !soon && (offline || failed) && tried != null && t >= tried && t - tried < every.inMilliseconds) return;
    final full = force || fullAt == null || kinds != ledgerKinds.join(',') || t < fullAt || t - fullAt >= fullEvery.inMilliseconds;
    if (!full && !soon && !offline && !failed && at != null && t >= at && t - at < every.inMilliseconds) return;
    _tried = t;
    loading = true;
    denied = false;
    onChanged();
    try {
      // «آخر تحديث» is when the read BEGAN: it holds everything before that
      full ? await _full(gen, t) : await _delta(gen, t);
      if (gen != _gen) return;
      offline = failed = false;
      await _locked(() => _load(gen));
    } catch (e) {
      if (gen != _gen) return;
      final code = e is RemoteError ? e.code : '';
      if (code == 'permission-denied') {
        _reset();
        denied = true;
        await _delete();
        onDenied?.call();
      } else if (const ['unavailable', 'timeout', 'deadline-exceeded', 'network-request-failed'].contains(code)) {
        offline = true;
        failed = false;
      } else {
        failed = true;
      }
    }
    loading = false;
    onChanged();
  }

  Future<void> _full(int gen, int started) async {
    final put = <String, List<DocRow>>{};
    final meta = <String, String?>{};
    for (final e in collections.entries) {
      // taken first: what changes during the download comes again by delta
      final cur = await _net(remote.latestSu(e.value));
      if (gen != _gen) return;
      final rows = put[e.key] = [];
      String? after;
      while (true) {
        final page = await _net(remote.fetchPage(e.value, after, pageSize));
        if (gen != _gen) return;
        for (final d in page) {
          final row = _row(e.key, d);
          if (row != null) rows.add(row);
        }
        if (page.length < pageSize) break;
        after = page.last.id;
      }
      meta['pu_cur_${e.key}'] = '$cur';
    }
    final t = '$started';
    await _locked(() async {
      if (gen != _gen) return;
      await db.commit(clear: [...collections.keys], put: put, meta: {...meta, 'pu_full': t, 'pu_at': t, 'pu_kinds': ledgerKinds.join(',')});
    });
  }

  Future<void> _delta(int gen, int started) async {
    final put = <String, List<DocRow>>{}, remove = <String, List<String>>{};
    final meta = <String, String?>{};
    for (final e in collections.entries) {
      var cur = int.tryParse(await db.getMeta('pu_cur_${e.key}') ?? '') ?? 0;
      final docs = await _net(remote.fetchSince(e.value, cur > overlapMs ? cur - overlapMs : 0));
      if (gen != _gen) return;
      for (final d in docs) {
        final row = _row(e.key, d);
        row == null ? (remove[e.key] ??= []).add(d.id) : (put[e.key] ??= []).add(row);
        final su = intOf(d.data['_su']);
        if (su > cur) cur = su;
      }
      meta['pu_cur_${e.key}'] = '$cur';
    }
    await _locked(() async {
      if (gen != _gen) return;
      await db.commit(put: put, remove: remove, meta: {...meta, 'pu_at': '$started'});
    });
  }
}
