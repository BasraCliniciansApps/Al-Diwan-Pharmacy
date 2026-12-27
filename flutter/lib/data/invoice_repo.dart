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
  InvoiceRepo({required this.db, required this.remote, required this.onChanged, this.every = const Duration(minutes: 10), this.project = '', this.pageSize = 400, this.keep});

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

  Future<void> _reload() async {
    final rows = await db.raw.query('invoices');
    final r = _role;
    final all = <Json>[];
    for (final row in rows) {
      try {
        final d = (jsonDecode(row['json'] as String) as Map).cast<String, dynamic>();
        if (d['deleted'] == true) continue;
        if (r != null && ownOnly(r) && d['byUid'] != r.uid) continue;
        all.add(d);
      } catch (_) {}
    }
    all.sort((a, b) {
      final c = str(b['date']).compareTo(str(a['date']));
      return c != 0 ? c : str(b['issuedTs']).compareTo(str(a['issuedTs']));
    });
    list = all;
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
        if (changing.contains(d.id)) continue;
        final data = Map<String, dynamic>.of(d.data)..remove('_su');
        data['id'] = d.id;
        if (data['deleted'] == true) {
          await t.delete('invoices', where: 'id = ?', whereArgs: [d.id]);
        } else {
          await t.insert('invoices', {'id': d.id, 'su_ms': intOf(d.data['_su']), 'json': jsonEncode(data)}, conflictAlgorithm: ConflictAlgorithm.replace);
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
    complete = fullHistory(role) && await db.getMeta('inv_full') == _mark;
    await reload();
    if (!reads(role)) return;
    await refresh();
    if (gen != _gen) return;
    if (ownOnly(role)) {
      _timer = Timer.periodic(every, (_) => unawaited(refresh()));
    }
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
    _role = null;
    _timer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _queue;
    list = const [];
    loading = false;
  }
}
