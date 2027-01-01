// A change made with no connection is kept, shown, and sent once when the
// server answers, only onto the data it was made from.
import 'package:diwan_next/core/list_edits.dart';
import 'package:diwan_next/core/ledger_xfer.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/item_delete.dart';
import 'package:diwan_next/data/write_queue.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  late FakeRemote server;
  late FakeWriter writer;
  late WriteQueue queue;
  final by = Role.owner(ownerUid);
  const path = 'pharmacy_ledger/lg1700000000000001';

  setUp(() async {
    server = FakeRemote();
    writer = FakeWriter(server);
    final db = await tempDb();
    queue = WriteQueue(writer, db: db, local: (p) {
      final x = p.split('/');
      return server.col(x[0])[x[1]];
    }, fresh: (p) async {
      final x = p.split('/');
      return server.col(x[0])[x[1]];
    }, role: () => by, online: () async => !server.down, onChanged: () {});
    addTearDown(() async {
      queue.close();
      await db.close();
    });
  });

  Future<void> add(String id, String name) => queue.commitListChange(by, xferChange, ['pharmacy_ledger/$id'], planPharmAdd(id, name, now: '2027-01-01T00:00:00.000Z'));

  test('offline: kept and shown, then sent once', () async {
    server.down = true;
    await add('lg1700000000000001', 'صيدلية');
    expect(queue.waiting, hasLength(1));
    expect(server.col('pharmacy_ledger'), isEmpty);
    expect(queue.overlay(const {}, 'pharmacy_ledger').keys, ['lg1700000000000001']);
    server.down = false;
    await queue.flush();
    expect(queue.waiting, isEmpty);
    expect(server.col('pharmacy_ledger').keys, ['lg1700000000000001']);
  });

  test('the server changed meanwhile: kept with the reason, nothing written over', () async {
    server.down = true;
    await add('lg1700000000000001', 'صيدلية');
    server.col('pharmacy_ledger')['lg1700000000000001'] = {'id': 'lg1700000000000001', 'kind': 'pharm', 'name': 'غيرها'};
    server.down = false;
    await queue.flush();
    expect(queue.waiting.single['error'], isNotEmpty);
    expect(server.col('pharmacy_ledger')['lg1700000000000001']!['name'], 'غيرها');
  });

  Future<void> removal() => queue.commitItemDelete(by, 5, {'id': '5'}, {'at': 'x'}, 'l1');

  test('an item kept for removal stays if it changed on the server', () async {
    server.put('pharmacy_products', '5', {'id': 5, 'name': 'A'});
    server.put('pharmacy_stock', '5', {'id': 5, 'qty': 2});
    server.down = true;
    await removal();
    // another phone received more of it
    server.col('pharmacy_stock')['5'] = {'id': 5, 'qty': 12};
    server.down = false;
    await queue.flush();
    expect(queue.waiting.single['error'], contains('تغيّرت المادة'));
    expect(server.col('pharmacy_products').keys, ['5']);
  });

  test('an item kept for removal goes once when nothing changed it', () async {
    server.put('pharmacy_products', '5', {'id': 5, 'name': 'A'});
    server.put('pharmacy_stock', '5', {'id': 5, 'qty': 2});
    final p = itemDeletePlan(product: {'id': 5, 'name': 'A', 'qty': 2}, now: DateTime.utc(2027), actor: 'u');
    server.down = true;
    await queue.commitItemDelete(by, 5, p.entry, p.log, p.logId);
    server.down = false;
    await queue.flush();
    expect(queue.waiting, isEmpty);
    expect(server.col('pharmacy_products'), isEmpty);
    expect(server.col('pharmacy_trash').keys, ['5']);
  });

  test('already on the server: dropped, not refused', () async {
    server.down = true;
    await add('lg1700000000000001', 'صيدلية');
    server.down = false;
    final sent = queue.waiting.single;
    for (final w in sent['writes'] as List) {
      server.col('pharmacy_ledger')['lg1700000000000001'] = Map<String, dynamic>.from((w as Map)['data'] as Map)..remove('_su');
    }
    await queue.flush();
    expect(queue.waiting, isEmpty);
  });
}
