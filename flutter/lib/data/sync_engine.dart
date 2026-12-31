// Read side of susync.js: full load, then listeners on `_su`, tombstones.
import 'dart:async';
import 'dart:convert';

import '../core/js.dart';
import '../core/merge.dart';
import '../core/roles.dart';
import 'local_db.dart';
import 'remote_source.dart';

const collectionOf = {'pub': 'pharmacy_products', 'stock': 'pharmacy_stock', 'cost': 'pharmacy_cost'};
const overlapMs = 120000;
const reconcileMs = 48 * 3600000;
const legacyReloadMs = 6 * 3600000;
const headMs = 300000;

int _tombSu(Object? v) => v is num ? v.toInt() : 0;

class SyncEngine {
  SyncEngine({
    required this.db,
    required this.remote,
    required this.onChanged,
    DateTime Function()? now,
    this.pageSize = 500,
    this.verifyDelay = const Duration(seconds: 4),
    this.pageTimeout = const Duration(seconds: 45),
    this.retryDelay = const Duration(seconds: 30),
  }) : _now = now ?? DateTime.now;

  final LocalDb db;
  final RemoteSource remote;
  final void Function() onChanged;
  final DateTime Function() _now;
  final int pageSize;
  final Duration verifyDelay, pageTimeout, retryDelay;

  Map<String, Json> pub = {}, stock = {}, cost = {};

  /// pharmacy/metadata and pharmacy/susync.
  Json settings = {};
  bool susyncOn = true;

  /// Setup mode (pharmacy_stock/_setup.on).
  bool setupMode = false;

  /// Documents ('collection/id') whose listener updates wait for the outbox.
  Set<String> Function()? held;

  /// pub (and stock, when the role sees it) are complete.
  bool ready = false;

  /// A full load is running; [loaded] counts the documents received.
  bool loading = false;
  int loaded = 0;
  bool offline = false;
  final Set<String> errors = {};
  int lastFull = 0;

  Role? _role;
  int _gen = 0;
  final Map<String, StreamSubscription<Object?>> _subs = {};
  final List<Timer> _timers = [];
  Future<void> _queue = Future.value();
  Future<void> _running = Future.value();

  int get _ms => _now().millisecondsSinceEpoch;

  /// Serializes every database change.
  Future<T> _locked<T>(Future<T> Function() f) {
    final r = _queue.then((_) => f());
    _queue = r.then<void>((_) {}, onError: (Object _) {});
    return r;
  }

  /// Completes when queued work is done (tests).
  Future<void> idle() async {
    await _running;
    await _queue;
  }

  List<String> get _kinds {
    final r = _role;
    if (r == null) return const [];
    return ['pub', if (r.seesStock) 'stock', if (r.owner) 'cost'];
  }

  String _who(String kind) => kind == 'pub' ? 'pub' : _role!.uid;

  Map<String, Json> _map(String kind) => kind == 'pub' ? pub : (kind == 'stock' ? stock : cost);

  void _setMap(String kind, Map<String, Json> m) {
    if (kind == 'pub') {
      pub = m;
    } else if (kind == 'stock') {
      stock = m;
    } else {
      cost = m;
    }
  }

  /// Nothing about cost is written for anyone but the owner.
  Json _clean(Json doc) {
    final d = _role!.owner ? Map<String, dynamic>.of(doc) : stripCost(doc);
    d.remove('_su');
    return d;
  }

  /// Tests fill the maps by hand: the account they are filled for, so that
  /// [adopt] works as after [start].
  void seedRole(Role role) => _role = role;

  Future<void> start(Role role) {
    final gen = ++_gen;
    _cancelAll();
    _role = role;
    errors.clear();
    offline = false;
    return _running = _start(gen);
  }

  Future<void> _start(int gen) async {
    final role = _role!;
    await _locked(() async {
      if (gen != _gen) return;
      final drop = [
        if (!role.seesStock) 'stock',
        if (!role.owner) 'cost',
      ];
      if (drop.isNotEmpty) {
        await db.commit(clear: [...drop, for (final k in drop) '$k#new'], meta: {
          for (final k in drop) ...{'base_$k': null, 'cur_$k': null, 'full_$k': null, 'load_$k': null},
        });
      }
      pub = await db.load('pub');
      stock = role.seesStock ? await db.load('stock') : {};
      cost = role.owner ? await db.load('cost') : {};
      final s = await db.getMeta('settings');
      settings = s == null ? {} : (jsonDecode(s) as Map).cast<String, dynamic>();
      susyncOn = await db.getMeta('susync') != '0';
      setupMode = role.seesStock && await db.getMeta('setup') == '1';
      await _refreshFlags();
    });
    if (gen != _gen) return;
    onChanged();
    _watchDocs(gen);
    await _syncAll(gen);
  }

  Future<void> _refreshFlags() async {
    var ok = true;
    for (final k in _kinds) {
      if (k != 'cost' && await db.getMeta('base_$k') != _who(k)) ok = false;
    }
    ready = ok;
    lastFull = int.tryParse(await db.getMeta('full_pub') ?? '') ?? 0;
  }

  Future<bool> _hasBase(String kind) async {
    final who = _role == null ? null : _who(kind);
    return who != null && await db.getMeta('base_$kind') == who;
  }

  Future<bool> _needsFull(String kind) async {
    if (!await _hasBase(kind)) return true;
    // The cursor is a server stamp: its age says nothing (a quiet week is
    // normal). The periodic full reload covers purged tombstones.
    final cur = int.tryParse(await db.getMeta('cur_$kind') ?? '') ?? 0;
    if (cur == 0) return true;
    final full = int.tryParse(await db.getMeta('full_$kind') ?? '') ?? 0;
    return _ms - full > (susyncOn ? reconcileMs : legacyReloadMs);
  }

  Future<void> _syncAll(int gen) async {
    final full = <String>[];
    for (final k in _kinds) {
      if (gen != _gen) return;
      if (await _needsFull(k)) {
        full.add(k);
      } else {
        await _listen(gen, k);
      }
    }
    for (final k in full) {
      if (gen != _gen) return;
      final ok = await _fullLoad(gen, k);
      if (gen != _gen) return;
      // A stale but complete base still receives changes.
      if (ok || await _hasBase(k)) await _listen(gen, k);
    }
    if (gen == _gen) await _listenTomb(gen);
  }

  void _fail(int gen, String kind, Object e) {
    if (gen != _gen) return;
    errors.add(kind);
    final permission = e is RemoteError && e.isPermission;
    if (!permission) offline = true;
    onChanged();
    // Retry later, never in a loop.
    _timers.add(Timer(permission ? const Duration(minutes: 5) : retryDelay, () {
      if (gen == _gen) unawaited(resume());
    }));
  }

  Future<bool> _fullLoad(int gen, String kind) async {
    final staging = '$kind#new';
    final who = _who(kind);
    loading = true;
    loaded = 0;
    onChanged();
    try {
      // Resume an interrupted load from its last committed page.
      var start = _ms;
      String? after;
      var maxSu = 0, pages = 0;
      final saved = await db.getMeta('load_$kind');
      Map? p = saved == null ? null : jsonDecode(saved) as Map;
      if (p != null && (p['who'] != who || start - (p['start'] as int) > 86400000)) p = null;
      if (p != null) {
        start = p['start'] as int;
        after = p['after'] as String?;
        maxSu = p['max'] as int;
        pages = p['pages'] as int;
        loaded = await db.count(staging);
      } else {
        await _locked(() async {
          if (gen == _gen) await db.commit(clear: [staging], meta: {'load_$kind': null});
        });
      }
      while (true) {
        final page = await remote.fetchPage(collectionOf[kind]!, after, pageSize).timeout(pageTimeout, onTimeout: () => throw RemoteError('timeout'));
        if (gen != _gen) return false;
        final rows = <DocRow>[];
        for (final d in page) {
          if (d.id.startsWith('_')) continue;
          final su = _tombSu(d.data['_su']);
          if (su > maxSu) maxSu = su;
          rows.add((id: d.id, su: su, data: _clean(d.data)));
        }
        if (page.isNotEmpty) after = page.last.id;
        pages++;
        await _locked(() async {
          if (gen != _gen) return;
          await db.commit(put: {staging: rows}, meta: {
            'load_$kind': jsonEncode({'who': who, 'start': start, 'after': after, 'max': maxSu, 'pages': pages}),
          });
        });
        loaded += rows.length;
        onChanged();
        if (page.length < pageSize) break;
      }
      await _locked(() async {
        if (gen != _gen) return;
        final got = await db.count(staging);
        final had = await db.count(kind);
        if (got == 0 && (had > 0 || kind == 'pub')) {
          // An empty answer never deletes anything.
          await db.commit(clear: [staging], meta: {'load_$kind': null});
          return;
        }
        // `_su` is server time and `start` is the phone's clock, which may be
        // wrong: never put the cursor past the newest stamp actually seen.
        // The margin covers pages that changed while later ones were loading.
        final cursor = (maxSu > 0 && maxSu < start ? maxSu : start) - headMs;
        final tombMissing = kind == 'pub' && await db.getMeta('cur_tomb') == null;
        // A sent, unconfirmed sale is still added on top of the cache: keep the
        // cached copy of what it touches, or it would be counted twice.
        final prefix = '${collectionOf[kind]}/';
        final keep = <DocRow>[];
        for (final path in held?.call() ?? const <String>{}) {
          if (!path.startsWith(prefix)) continue;
          final id = path.substring(prefix.length);
          final old = _map(kind)[id];
          if (old != null) keep.add((id: id, su: await db.suOf(kind, id) ?? 0, data: old));
        }
        if (keep.isNotEmpty) await db.commit(put: {staging: keep});
        await db.swap(staging, kind, {
          'load_$kind': null,
          'base_$kind': who,
          'cur_$kind': '$cursor',
          'full_$kind': '$_ms',
          if (tombMissing) 'cur_tomb': '$cursor',
        });
        _setMap(kind, await db.load(kind));
        await _refreshFlags();
      });
      if (gen != _gen) return false;
      errors.remove(kind);
      offline = false;
      loading = false;
      onChanged();
      return await db.getMeta('base_$kind') == who;
    } catch (e) {
      if (gen != _gen) return false;
      loading = false;
      _fail(gen, kind, e);
      return false;
    }
  }

  Future<void> _listen(int gen, String kind) async {
    final cur = int.tryParse(await db.getMeta('cur_$kind') ?? '') ?? 0;
    if (gen != _gen) return;
    await _subs.remove(kind)?.cancel();
    _subs[kind] = remote.watchSince(collectionOf[kind]!, cur > overlapMs ? cur - overlapMs : 0).listen(
      (snap) => unawaited(_locked(() => _apply(gen, kind, snap)).catchError((Object _) {})),
      onError: (Object e) {
        unawaited(_subs.remove(kind)?.cancel());
        _fail(gen, kind, e);
      },
    );
  }

  Future<void> _apply(int gen, String kind, RemoteSnapshot snap) async {
    if (gen != _gen) return;
    final wasOffline = offline;
    offline = snap.fromCache;
    if (!snap.fromCache) errors.remove(kind);
    var cur = int.tryParse(await db.getMeta('cur_$kind') ?? '') ?? 0;
    final rows = <DocRow>[];
    final gone = <String>[];
    final wait = held?.call() ?? const <String>{};
    for (final c in snap.changes) {
      final id = c.doc.id;
      if (id.startsWith('_')) continue;
      // our own write before the server has it, or an effect still counted as pending
      if (c.pending || wait.contains('${collectionOf[kind]}/$id')) continue;
      if (c.removed) {
        // Leaving the query is not a deletion; only products are double-checked.
        if (kind == 'pub' && gone.length < 10) gone.add(id);
        continue;
      }
      final su = _tombSu(c.doc.data['_su']);
      if (su > cur) cur = su;
      rows.add((id: id, su: su, data: _clean(c.doc.data)));
    }
    if (rows.isNotEmpty) {
      await db.commit(put: {kind: rows}, meta: {'cur_$kind': '$cur'});
      final m = Map<String, Json>.of(_map(kind));
      for (final r in rows) {
        m[r.id] = r.data;
      }
      _setMap(kind, m);
    }
    if (rows.isNotEmpty || wasOffline != offline) onChanged();
    if (gone.isNotEmpty) {
      _timers.add(Timer(verifyDelay, () => unawaited(_verify(gen, gone))));
    }
  }

  Future<void> _verify(int gen, List<String> ids) async {
    for (final id in ids) {
      if (gen != _gen) return;
      try {
        if (await remote.getDoc(collectionOf['pub']!, id) != null) continue;
      } catch (_) {
        continue; // offline: keep it
      }
      await _locked(() async {
        if (gen != _gen) return;
        await db.commit(remove: {'pub': [id]});
        pub = Map.of(pub)..remove(id);
        onChanged();
      });
    }
  }

  Future<void> _listenTomb(int gen) async {
    var cur = int.tryParse(await db.getMeta('cur_tomb') ?? '') ?? int.tryParse(await db.getMeta('cur_pub') ?? '') ?? 0;
    if (gen != _gen) return;
    await _subs.remove('tomb')?.cancel();
    _subs['tomb'] = remote.watchSince('pharmacy_tomb', cur > overlapMs ? cur - overlapMs : 0).listen(
      (snap) => unawaited(_locked(() async {
        if (gen != _gen) return;
        final ids = <String>[];
        for (final c in snap.changes) {
          if (c.removed) continue;
          final t = _tombSu(c.doc.data['_su']);
          final id = c.doc.data['id'] != null ? jsStr(c.doc.data['id']) : c.doc.id;
          if (t > cur) cur = t;
          final su = await db.suOf('pub', id);
          if (su != null && su > 0 && su >= t) continue; // re-created after the delete
          ids.add(id);
        }
        if (ids.isEmpty) return;
        await db.commit(
          remove: {for (final k in ['pub', 'stock', 'cost', 'pub#new', 'stock#new', 'cost#new']) k: ids},
          meta: {'cur_tomb': '$cur'},
        );
        pub = Map.of(pub)..removeWhere((k, _) => ids.contains(k));
        stock = Map.of(stock)..removeWhere((k, _) => ids.contains(k));
        cost = Map.of(cost)..removeWhere((k, _) => ids.contains(k));
        onChanged();
      }).catchError((Object _) {})),
      onError: (Object e) {
        unawaited(_subs.remove('tomb')?.cancel());
      },
    );
  }

  /// Server copies fetched by the outbox after a write was confirmed.
  Future<void> adopt(Map<String, Json?> docs) => _locked(() async {
        if (_role == null) return;
        final kinds = _kinds;
        var changed = false;
        for (final k in kinds) {
          final prefix = '${collectionOf[k]}/';
          final rows = <DocRow>[
            for (final e in docs.entries)
              if (e.key.startsWith(prefix) && e.value != null) (id: e.key.substring(prefix.length), su: _tombSu(e.value!['_su']), data: _clean(e.value!))
          ];
          if (rows.isEmpty) continue;
          await db.commit(put: {k: rows});
          final m = Map<String, Json>.of(_map(k));
          for (final r in rows) {
            m[r.id] = r.data;
          }
          _setMap(k, m);
          changed = true;
        }
        if (changed) onChanged();
      });

  /// An item the server has just deleted (as its tombstone does), without
  /// waiting for the listener.
  Future<void> forget(String id) => _locked(() async {
        if (_role == null) return;
        await db.commit(remove: {for (final k in ['pub', 'stock', 'cost', 'pub#new', 'stock#new', 'cost#new']) k: [id]});
        pub = Map.of(pub)..remove(id);
        stock = Map.of(stock)..remove(id);
        cost = Map.of(cost)..remove(id);
        onChanged();
      });

  /// One settings map as the server just took it, without waiting for the listener.
  Future<void> adoptSetting(String field, Json value) => _locked(() async {
        settings = {...settings, field: value};
        await db.commit(meta: {'settings': jsonEncode(settings)});
        onChanged();
      });

  void _watchDocs(int gen) {
    if (_role?.seesStock ?? false) {
      _subs['setup'] = remote.watchDoc('pharmacy_stock', '_setup').listen((d) {
        unawaited(_locked(() async {
          if (gen != _gen) return;
          setupMode = d?['on'] == true;
          await db.commit(meta: {'setup': setupMode ? '1' : '0'});
          onChanged();
        }).catchError((Object _) {}));
      }, onError: (Object _) {});
    }
    _subs['settings'] = remote.watchDoc('pharmacy', 'metadata').listen((d) {
      if (d == null) return;
      unawaited(_locked(() async {
        if (gen != _gen) return;
        final keep = {
          for (final k in ['lowStockThreshold', 'alertMonths', 'pricingCfg', 'departments', 'subCategories', 'deptSubs', 'taxLegacy', 'formCfg', 'scan', 'invMeta'])
            if (d.containsKey(k)) k: d[k]
        };
        await db.commit(meta: {'settings': jsonEncode(keep)});
        settings = keep;
        onChanged();
      }).catchError((Object _) {}));
    }, onError: (Object _) {});
    _subs['susync'] = remote.watchDoc('pharmacy', 'susync').listen((d) {
      unawaited(_locked(() async {
        if (gen != _gen) return;
        susyncOn = d?['on'] == true;
        await db.commit(meta: {'susync': susyncOn ? '1' : '0'});
      }).catchError((Object _) {}));
    }, onError: (Object _) {});
  }

  /// App came to the foreground: fresh listeners, reload if due.
  Future<void> resume() {
    final role = _role;
    if (role == null) return Future.value();
    if (loading) return _running;
    return start(role);
  }

  /// The «تحديث كامل» button. Returns false if any part failed.
  Future<bool> fullReload() async {
    final role = _role;
    if (role == null) return false;
    final gen = ++_gen;
    _cancelAll();
    errors.clear();
    var ok = true;
    final run = () async {
      for (final k in _kinds) {
        if (gen != _gen) return;
        await _locked(() => db.commit(meta: {'load_$k': null}));
        if (!await _fullLoad(gen, k)) ok = false;
      }
      if (gen != _gen) return;
      _watchDocs(gen);
      for (final k in _kinds) {
        if (await _hasBase(k)) await _listen(gen, k);
      }
      await _listenTomb(gen);
    }();
    _running = run;
    await run;
    return ok && gen == _gen;
  }

  void _cancelAll() {
    for (final s in _subs.values) {
      unawaited(s.cancel());
    }
    _subs.clear();
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    loading = false;
  }

  /// Stops listeners; no queued work of the old session writes afterwards.
  Future<void> stop() async {
    _gen++;
    _cancelAll();
    _role = null;
    await _queue;
    setupMode = false;
    pub = {};
    stock = {};
    cost = {};
    ready = false;
  }

  /// Logout or account change.
  Future<void> wipe() async {
    await stop();
    await _locked(() => db.wipe());
  }
}
