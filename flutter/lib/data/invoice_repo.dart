// The invoice cache. The manager and whoever holds «الزبائن» keep every invoice
// (one paged download, then changes by `_su` from a stored cursor): a partial
// list would understate debts. Own-only accounts fetch their own invoices; the
// other sellers get the newest 300 and then changes.
import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/js.dart';
import '../core/roles.dart';
import 'local_db.dart';
import 'remote_source.dart';

class InvoiceRepo {
  InvoiceRepo({required this.db, required this.remote, required this.onChanged, this.every = const Duration(minutes: 10), this.project = '', this.pageSize = 400, this.keep, DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;

  /// When a role without the full history last fetched.
  DateTime? _fetched;

  /// The list is what the server holds now (full history only).
  bool synced = false;

  /// The Firebase project the stored history belongs to.
  final String project;
  final int pageSize;

  /// Invoices with an unsent sale or cancel, and with any unsent operation.
  final ({Set<String> changing, Set<String> pending}) Function()? keep;

  /// Every invoice is on the phone.
  bool complete = false;
  Future<void>? _history;

  final LocalDb db;
  final RemoteSource remote;
  final void Function() onChanged;
  final Duration every;

  List<Json> list = const [];
  bool loading = false, offline = false;

  Role? _role;
  int _gen = 0;
  StreamSubscription<Object?>? _sub;
  Timer? _timer;
  Future<void> _queue = Future.value();

  static bool ownOnly(Role r) => !r.owner && r.can('ownInv') && !r.can('customers');

  /// The accounts that see balances.
  static bool fullHistory(Role r) => r.owner || r.can('customers');
  static bool reads(Role r) => r.canSell || fullHistory(r);

  Future<T> _locked<T>(Future<T> Function() f) {
    final r = _queue.then((_) => f());
    _queue = r.then<void>((_) {}, onError: (Object _) {});
    return r;
  }

  /// The decoded cache, by id; null until the first load.
  Map<String, Json>? _byId;

  Json? _decode(String json) {
    try {
      final d = (jsonDecode(json) as Map).cast<String, dynamic>();
      final r = _role;
      if (d['deleted'] == true) return null;
      if (r != null && ownOnly(r) && d['byUid'] != r.uid) return null;
      return d;
    } catch (_) {
      return null;
    }
  }

  /// Newest first; the id settles ties so a binary search finds one row.
  static int _order(Json a, Json b) {
    var c = str(b['date']).compareTo(str(a['date']));
    if (c == 0) c = str(b['issuedTs']).compareTo(str(a['issuedTs']));
    return c != 0 ? c : str(a['id']).compareTo(str(b['id']));
  }

  static int _position(List<Json> l, Json d) {
    var lo = 0, hi = l.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_order(l[mid], d) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// Decodes everything once, then only the rows that changed since.
  Future<void> _reload() async {
    final known = _byId;
    if (known == null) {
      final rows = await db.raw.transaction((t) async {
        await t.delete('inv_dirty');
        return t.query('invoices', columns: ['id', 'json']);
      });
      final all = <String, Json>{};
      var i = 0;
      for (final row in rows) {
        final d = _decode(row['json'] as String);
        if (d != null) all[row['id'] as String] = d;
        // years of history must not freeze the screen
        if (++i % 2000 == 0) await Future<void>.delayed(Duration.zero);
      }
      _byId = all;
      list = all.values.toList()..sort(_order);
    } else {
      final changed = <String, String?>{};
      await db.raw.transaction((t) async {
        for (final r in await t.rawQuery('SELECT d.id AS id, i.json AS json FROM inv_dirty d LEFT JOIN invoices i ON i.id = d.id')) {
          changed[r['id'] as String] = r['json'] as String?;
        }
        await t.delete('inv_dirty');
      });
      if (changed.isNotEmpty) {
        final bulk = changed.length > 200;
        final next = bulk ? <Json>[] : List<Json>.of(list);
        for (final e in changed.entries) {
          final old = known.remove(e.key);
          if (old != null && !bulk) next.removeAt(_position(next, old));
          final d = e.value == null ? null : _decode(e.value!);
          if (d == null) continue;
          known[e.key] = d;
          if (!bulk) next.insert(_position(next, d), d);
        }
        list = bulk ? (known.values.toList()..sort(_order)) : next;
      }
    }
    onChanged();
  }

  Future<void> _put(Iterable<RemoteDoc> docs, {Map<String, String?> meta = const {}}) async {
    // the phone's own unsent cancel or sale is not overwritten
    final changing = keep?.call().changing ?? const <String>{};
    await db.raw.transaction((t) async {
      for (final e in meta.entries) {
        if (e.value == null) {
          await t.delete('meta', where: 'key = ?', whereArgs: [e.key]);
        } else {
          await t.insert('meta', {'key': e.key, 'value': e.value}, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      for (final d in docs) {
        if (changing.contains(d.id)) {
          // not lost when the cursor moves on: read again once the operation ends
          await t.insert('meta', {'key': 'reread:pharmacy_invoices/${d.id}', 'value': '1'}, conflictAlgorithm: ConflictAlgorithm.replace);
          continue;
        }
        final data = Map<String, dynamic>.of(d.data)..remove('_su');
        data['id'] = d.id;
        if (data['deleted'] == true) {
          await t.delete('invoices', where: 'id = ?', whereArgs: [d.id]);
        } else {
          await t.insert('invoices', LocalDb.invoiceRow(d.id, intOf(d.data['_su']), data), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
  }

  /// A fresh server copy (null: the invoice is gone).
  Future<void> adopt(String id, Json? doc) => _locked(() async {
        if (doc == null) {
          await db.raw.delete('invoices', where: 'id = ?', whereArgs: [id]);
        } else {
          await _put([RemoteDoc(id, doc)]);
        }
        await _reload();
      });

  /// Shows what the phone holds (after a sale, or offline).
  Future<void> reload() => _locked(_reload);

  Future<void> start(Role role) async {
    final gen = ++_gen;
    _role = role;
    await _sub?.cancel();
    _sub = null;
    _timer?.cancel();
    _history = null;
    _byId = null;
    _fetched = null;
    synced = false;
    await _narrow(role);
    complete = fullHistory(role) && await db.getMeta('inv_full') == _mark;
    await reload();
    if (!reads(role)) return;
    await refresh();
    if (gen != _gen) return;
    if (ownOnly(role)) {
      _timer = Timer.periodic(every, (_) => unawaited(refresh()));
    }
  }

  /// An account that lost a right does not keep what it showed. Invoices with
  /// unsent operations stay, and the operations themselves are never touched.
  Future<void> _narrow(Role role) async {
    // a guessed role (offline, never seen) decides nothing
    if (role.provisional) return;
    final rank = fullHistory(role) ? 3 : (!role.canSell ? 0 : (ownOnly(role) ? 1 : 2));
    final before = int.tryParse(await db.getMeta('inv_scope') ?? '') ?? rank;
    await _locked(() => db.raw.transaction((t) async {
          if (rank < before) {
            final pending = keep?.call().pending ?? const <String>{};
            for (final r in await t.query('invoices', columns: ['id'])) {
              if (!pending.contains(r['id'])) await t.delete('invoices', where: 'id = ?', whereArgs: [r['id']]);
            }
            await t.delete('meta', where: "key IN ('inv_full', 'inv_cur', 'inv_for', 'inv_after') OR key LIKE 'reread:pharmacy_invoices/%'");
          }
          await t.insert('meta', {'key': 'inv_scope', 'value': '$rank'}, conflictAlgorithm: ConflictAlgorithm.replace);
        }));
  }

  /// Back to the app. The full history only needs its listener; the others
  /// fetch again if the last fetch is old (up to 300 reads).
  Future<void> resume() async {
    final role = _role;
    if (role == null || !reads(role)) return;
    final last = _fetched;
    if (!fullHistory(role) && last != null && _now().difference(last) < every) return;
    await refresh();
  }

  /// Opening «الصادرة».
  Future<void> refresh() async {
    final role = _role;
    if (role == null || !reads(role)) return;
    final gen = _gen;
    if (fullHistory(role)) {
      return _history ??= _loadHistory(gen).whenComplete(() {
        if (gen == _gen) _history = null;
      });
    }
    loading = true;
    onChanged();
    try {
      final docs = await remote.fetchInvoices(byUid: ownOnly(role) ? role.uid : null).timeout(const Duration(seconds: 20), onTimeout: () => throw RemoteError('timeout'));
      if (gen != _gen) return;
      offline = false;
      _fetched = _now();
      await _locked(() async {
        if (gen != _gen) return;
        await _put(docs);
        await _reload();
      });
      if (!ownOnly(role) && _sub == null) {
        var cur = 0;
        for (final d in docs) {
          final su = intOf(d.data['_su']);
          if (su > cur) cur = su;
        }
        _sub = remote.watchSince('pharmacy_invoices', cur > 120000 ? cur - 120000 : 0).listen(
          (snap) => unawaited(_locked(() async {
            if (gen != _gen) return;
            final changed = [for (final c in snap.changes) if (!c.removed && !c.pending) c.doc];
            if (changed.isEmpty) return;
            await _put(changed);
            await _reload();
          }).catchError((Object _) {})),
          onError: (Object _) {
            unawaited(_sub?.cancel());
            _sub = null;
          },
        );
      }
    } catch (_) {
      if (gen == _gen) offline = true;
    } finally {
      if (gen == _gen) {
        loading = false;
        onChanged();
      }
    }
  }

  /// «تحميل الفواتير من هذا التاريخ». The full history and own-only accounts
  /// already hold theirs. False: it could not be fetched.
  Future<bool> loadSince(String from) async {
    final role = _role;
    if (role == null || !reads(role) || fullHistory(role) || ownOnly(role)) return true;
    final gen = _gen;
    try {
      final docs = await _net(remote.fetchInvoicesSince(from));
      await _locked(() async {
        if (gen != _gen) return;
        await _put(docs);
        await _reload();
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  static const _collection = 'pharmacy_invoices';
  String get _mark => 'all:$project';

  Future<T> _net<T>(Future<T> f) => f.timeout(const Duration(seconds: 30), onTimeout: () => throw RemoteError('timeout'));

  Future<void> _loadHistory(int gen) async {
    try {
      if (!complete) await _backfill(gen);
      if (gen == _gen) await _listen(gen);
    } catch (_) {
      if (gen == _gen) offline = true;
    } finally {
      if (gen == _gen) {
        loading = false;
        onChanged();
      }
    }
  }

  /// The one-time download, resumable after its last stored page.
  Future<void> _backfill(int gen) async {
    loading = true;
    onChanged();
    var after = await db.getMeta('inv_for') == _mark ? await db.getMeta('inv_after') : null;
    if (after == null) {
      // taken first: whatever changes during the download comes again by delta
      final cur = await _net(remote.latestSu(_collection));
      if (gen != _gen) return;
      await _locked(() => db.commit(meta: {'inv_for': _mark, 'inv_cur': '$cur'}));
    }
    var first = true;
    while (true) {
      final page = await _net(remote.fetchPage(_collection, after, pageSize));
      if (gen != _gen) return;
      offline = false;
      if (page.isNotEmpty) after = page.last.id;
      final done = page.length < pageSize;
      await _locked(() async {
        if (gen != _gen) return;
        await _put(page, meta: done ? {'inv_full': _mark, 'inv_after': null} : {'inv_after': after});
        if (done) complete = true;
        if (first || done) await _reload();
      });
      first = false;
      if (done) return;
    }
  }

  Future<void> _listen(int gen) async {
    if (_sub != null) return;
    var cur = int.tryParse(await db.getMeta('inv_cur') ?? '') ?? 0;
    if (gen != _gen || _sub != null) return;
    _sub = remote.watchSince(_collection, cur > 120000 ? cur - 120000 : 0).listen(
      (snap) => unawaited(_locked(() async {
        if (gen != _gen) return;
        offline = snap.fromCache;
        synced = !snap.fromCache;
        final changed = [for (final c in snap.changes) if (!c.removed && !c.pending) c.doc];
        if (changed.isNotEmpty) {
          for (final d in changed) {
            final su = intOf(d.data['_su']);
            if (su > cur) cur = su;
          }
          // the cursor moves in the same transaction as the rows
          await _put(changed, meta: snap.fromCache ? const {} : {'inv_cur': '$cur'});
          await _reload();
        }
        onChanged();
      }).catchError((Object _) {})),
      onError: (Object _) {
        unawaited(_sub?.cancel());
        _sub = null;
        offline = true;
        synced = false;
        onChanged();
      },
    );
  }

  /// «تحديث كامل»: downloads everything again and drops what the server no
  /// longer has (never one with an unsent operation). False: not done.
  Future<bool> fullReload() async {
    final role = _role;
    if (role == null || !fullHistory(role)) return true;
    final gen = _gen;
    if (!complete) {
      await refresh();
      return complete;
    }
    try {
      final before = {for (final r in await db.raw.query('invoices', columns: ['id'])) r['id'] as String};
      final seen = <String>{};
      String? after;
      while (true) {
        final page = await _net(remote.fetchPage(_collection, after, pageSize));
        if (gen != _gen) return false;
        if (page.isNotEmpty) after = page.last.id;
        seen.addAll(page.map((d) => d.id));
        await _locked(() async {
          if (gen == _gen) await _put(page);
        });
        if (page.length < pageSize) break;
      }
      await _locked(() async {
        if (gen != _gen) return;
        final gone = before.difference(seen).difference(keep?.call().pending ?? const {});
        await db.raw.transaction((t) async {
          for (final id in gone) {
            await t.delete('invoices', where: 'id = ?', whereArgs: [id]);
          }
        });
        await _reload();
      });
      offline = false;
      onChanged();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    _gen++;
    _history = null;
    complete = false;
    synced = false;
    offline = false;
    _role = null;
    _timer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _queue;
    _byId = null;
    list = const [];
    loading = false;
  }
}
