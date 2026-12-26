// «الصادرة»: the invoice cache. Own-only accounts fetch their own invoices;
// the others get the newest 300 and then changes by `_su`.
import 'dart:async';
import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../core/js.dart';
import '../core/roles.dart';
import 'local_db.dart';
import 'remote_source.dart';

class InvoiceRepo {
  InvoiceRepo({required this.db, required this.remote, required this.onChanged, this.every = const Duration(minutes: 10)});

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

  Future<void> _put(Iterable<RemoteDoc> docs) async {
    await db.raw.transaction((t) async {
      for (final d in docs) {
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
    await reload();
    if (!role.canSell) return;
    await refresh();
    if (gen != _gen) return;
    if (ownOnly(role)) {
      _timer = Timer.periodic(every, (_) => unawaited(refresh()));
    }
  }

  /// Opening «الصادرة».
  Future<void> refresh() async {
    final role = _role;
    if (role == null || !role.canSell) return;
    final gen = _gen;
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

  Future<void> stop() async {
    _gen++;
    _role = null;
    _timer?.cancel();
    await _sub?.cancel();
    _sub = null;
    await _queue;
    list = const [];
    loading = false;
  }
}
