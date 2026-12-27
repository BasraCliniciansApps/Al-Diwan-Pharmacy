// Years of history must not slow a sale. Timings are printed for the report;
// the limits are generous so that only a real regression fails.
import 'dart:convert';

import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/data/invoice_repo.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'outbox_test.dart' show rig;
import 'support.dart';

Json synthetic(int i) => {
      'id': 'h$i',
      'no': 'INV-1ZZZ-${'$i'.padLeft(5, '0')}',
      'issued': true,
      'customer': i % 5 == 0 ? 'زبون ${i % 300}' : '',
      'date': '202${1 + i % 6}-${'${1 + i % 12}'.padLeft(2, '0')}-${'${1 + i % 28}'.padLeft(2, '0')}',
      'issuedTs': '2026-01-01T00:00:00.${'$i'.padLeft(6, '0')}Z',
      'paid': i % 9 == 0 ? '1000' : '',
      'items': [for (var k = 0; k < 4; k++) {'pid': k + 1, 'name': 'Sample item number $k', 'qty': 2, 'price': 1500, 'unit': 'pack'}],
      'deductedLines': [for (var k = 0; k < 4; k++) {'pid': k + 1, 'n': 2, 'unit': 'pack'}],
    };

Future<void> fill(LocalDb db, int n) async {
  final batch = db.raw.batch();
  for (var i = 0; i < n; i++) {
    batch.insert('invoices', LocalDb.invoiceRow('h$i', i, synthetic(i)));
  }
  await batch.commit(noResult: true);
}

Future<int> ms(Future<void> Function() f) async {
  final w = Stopwatch()..start();
  await f();
  return w.elapsedMilliseconds;
}

void main() {
  for (final n in [3000, 20000]) {
    test('a sale with $n invoices on the phone', () async {
      final r = await rig();
      await fill(r.db, n);
      final repo = InvoiceRepo(db: r.db, remote: r.server, onChanged: () {});
      final first = await ms(repo.reload);
      expect(repo.list, hasLength(n));
      final sale = await ms(() => r.sell([1]));
      final again = await ms(repo.reload);
      expect(repo.list, hasLength(n + 1));
      // the first one includes warming up the code
      final saleWarm = await ms(() => r.sell([1]));
      final againWarm = await ms(repo.reload);
      // what every sale and every change cost before
      final before = await ms(() async {
        for (final row in await r.db.raw.query('invoices', columns: ['json'])) {
          jsonDecode(row['json'] as String);
        }
      });
      final groups = await ms(() async => cuGroups(repo.list));
      // ignore: avoid_print
      print('PERF invoices=$n first_load=${first}ms sale=${sale}ms reload_after_sale=${again}ms sale_again=${saleWarm}ms reload_again=${againWarm}ms decode_all_old=${before}ms customers=${groups}ms');
      expect(sale, lessThan(500));
      expect(again, lessThan(500));
      expect(saleWarm, lessThan(500));
      expect(againWarm, lessThan(500));
    });
  }

  test('the list follows changes, removals and ties row by row', () async {
    final db = await tempDb();
    await fill(db, 50);
    final repo = InvoiceRepo(db: db, remote: FakeRemote(), onChanged: () {});
    await repo.reload();
    await db.raw.delete('invoices', where: 'id = ?', whereArgs: ['h7']);
    await db.raw.insert('invoices', LocalDb.invoiceRow('h8', 1, {...synthetic(8), 'date': '2030-01-01'}), conflictAlgorithm: ConflictAlgorithm.replace);
    await db.raw.insert('invoices', LocalDb.invoiceRow('new', 1, {...synthetic(9), 'id': 'new'}), conflictAlgorithm: ConflictAlgorithm.replace);
    await repo.reload();
    final fresh = InvoiceRepo(db: db, remote: FakeRemote(), onChanged: () {});
    await fresh.reload();
    expect(repo.list.map((i) => i['id']), fresh.list.map((i) => i['id']));
    expect(repo.list.first['id'], 'h8');
    expect(repo.list, hasLength(50));
  });

  test('an older database gains the number column', () async {
    final db = await tempDb();
    final path = db.raw.path;
    await db.raw.execute('DROP TRIGGER inv_ins');
    await db.raw.execute('DROP TRIGGER inv_upd');
    await db.raw.execute('DROP TRIGGER inv_del');
    await db.raw.execute('DROP TABLE inv_dirty');
    await db.raw.execute('DROP TABLE invoices');
    await db.raw.execute('CREATE TABLE invoices(id TEXT PRIMARY KEY, su_ms INTEGER NOT NULL, json TEXT NOT NULL)');
    await db.raw.insert('invoices', {'id': 'a', 'su_ms': 1, 'json': jsonEncode({'no': 'INV-old'})});
    await db.raw.execute('PRAGMA user_version = 2');
    await db.close();
    final again = await LocalDb.open(databaseFactoryFfi, path);
    expect((await again.raw.query('invoices', where: 'no = ?', whereArgs: ['INV-old'])), hasLength(1));
  });
}
