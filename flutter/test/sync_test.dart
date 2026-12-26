import 'dart:convert';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const products = 'pharmacy_products', stockC = 'pharmacy_stock', costC = 'pharmacy_cost', tombC = 'pharmacy_tomb';
final base = DateTime.utc(2026, 12, 26, 9);
int ms(int minutesAgo) => base.millisecondsSinceEpoch - minutesAgo * 60000;

void main() {
  late LocalDb db;
  late FakeRemote remote;
  late SyncEngine engine;
  final owner = Role.owner(ownerUid);
  const staff = Role(uid: 's1', perms: {'sell': true, 'stockView': true, 'stockEdit': true});

  var clock = base;

  SyncEngine make() => SyncEngine(
        db: db,
        remote: remote,
        onChanged: () {},
        now: () => clock,
        pageSize: 2,
        verifyDelay: const Duration(milliseconds: 1),
        retryDelay: const Duration(hours: 1),
      );

  Future<void> settle() async {
    for (var i = 0; i < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await engine.idle();
    }
  }

  setUp(() async {
    clock = base;
    db = await tempDb();
    remote = FakeRemote();
    for (var i = 1; i <= 5; i++) {
      remote.put(products, '$i', {'id': i, 'name': 'Item $i', 'price': 1000 * i, '_su': ms(60)});
      // cost fields still inside the stock document (cost split off)
      remote.put(stockC, '$i', {'id': i, 'qty': i, 'costPrice': 500 * i, 'lastPurchase': {'cost': 500}, 'markupPct': 3, '_su': ms(60)});
      remote.put(costC, '$i', {'id': i, 'costPrice': 700 * i, '_su': ms(60)});
    }
    remote.put(stockC, '_setup', {'on': true});
    remote.put(costC, '_meta', {'on': true});
    remote.put('pharmacy', 'susync', {'on': true});
    remote.put('pharmacy', 'metadata', {'lowStockThreshold': 4});
    engine = make();
  });

  tearDown(() async {
    await engine.stop();
    await db.close();
  });

  test('first load: paged, complete, settings read, system documents ignored', () async {
    await engine.start(owner);
    await settle();
    expect(engine.ready, isTrue);
    expect(engine.pub.length, 5);
    expect(engine.stock.length, 5);
    expect(engine.cost.length, 5);
    expect(remote.pageCalls[products], 3);
    expect(engine.settings['lowStockThreshold'], 4);
    expect(await db.count('stock'), 5);
  });

  test('delta apply stores documents and cursor together', () async {
    await engine.start(owner);
    await settle();
    remote.emit(products, {'2': {'id': 2, 'name': 'Item 2', 'price': 9999, '_su': ms(1)}, '9': {'id': 9, 'name': 'New', 'price': 1, '_su': ms(1)}});
    await settle();
    expect(engine.pub['2']!['price'], 9999);
    expect(engine.pub.length, 6);
    expect(await db.getMeta('cur_pub'), '${ms(1)}');
    expect((await db.load('pub'))['2']!['price'], 9999);
  });

  test('restart uses the stored cursor and does not reload', () async {
    await engine.start(owner);
    await settle();
    final cursor = int.parse((await db.getMeta('cur_pub'))!);
    expect(cursor, ms(65), reason: 'newest server stamp - 5 minutes');
    await engine.stop();
    remote.pageCalls.clear();
    engine = make();
    await engine.start(owner);
    await settle();
    expect(engine.ready, isTrue);
    expect(engine.pub.length, 5);
    expect(remote.pageCalls, isEmpty);
    expect(remote.watchedSince[products], cursor - 120000);
  });

  test('a phone clock one hour ahead skips no change and no deletion', () async {
    clock = base.add(const Duration(hours: 1));
    engine = make();
    await engine.start(owner);
    await settle();
    expect(await db.getMeta('cur_pub'), '${ms(65)}');
    expect(await db.getMeta('cur_tomb'), '${ms(65)}');
    // server time is an hour behind the phone
    remote.emit(products, {'2': {'id': 2, 'name': 'Item 2', 'price': 77, '_su': ms(1)}});
    remote.emit(tombC, {'4': {'id': '4', '_su': ms(1)}});
    await settle();
    expect(engine.pub['2']!['price'], 77);
    expect(engine.pub.containsKey('4'), isFalse);

    // and after a restart the same day
    await engine.stop();
    remote.pageCalls.clear();
    engine = make();
    await engine.start(owner);
    await settle();
    expect(remote.pageCalls, isEmpty);
    expect(remote.watchedSince[products], lessThan(ms(1)));
    expect(remote.watchedSince[tombC], lessThan(ms(1)));
  });

  test('tombstone deletes; tombstone older than a re-created item is skipped', () async {
    await engine.start(owner);
    await settle();
    remote.emit(tombC, {'3': {'id': '3', '_su': ms(2)}});
    await settle();
    expect(engine.pub.containsKey('3'), isFalse);
    expect(engine.stock.containsKey('3'), isFalse);
    expect(engine.cost.containsKey('3'), isFalse);
    expect(await db.suOf('pub', '3'), isNull);

    remote.emit(products, {'3': {'id': 3, 'name': 'Again', 'price': 5, '_su': ms(1)}});
    await settle();
    remote.emit(tombC, {'3': {'id': '3', '_su': ms(2)}});
    await settle();
    expect(engine.pub['3']!['name'], 'Again');
  });

  test('a removed change is not a deletion', () async {
    await engine.start(owner);
    await settle();
    remote.emit(stockC, {'1': remote.col(stockC)['1']!}, removed: true);
    remote.emit(products, {'1': remote.col(products)['1']!}, removed: true);
    await settle();
    expect(engine.stock.containsKey('1'), isTrue);
    expect(engine.pub.containsKey('1'), isTrue, reason: 'still on the server');

    remote.col(products).remove('2');
    remote.emit(products, {'2': {'id': 2}}, removed: true);
    await settle();
    expect(engine.pub.containsKey('2'), isFalse, reason: 'gone on the server');
  });

  test('interrupted first load shows nothing and resumes from the last page', () async {
    remote.failAfter[stockC] = 1;
    await engine.start(owner);
    await settle();
    expect(engine.ready, isFalse);
    expect(engine.stock, isEmpty, reason: 'no partial quantities');
    expect(await db.count('stock'), 0);
    expect(await db.getMeta('base_stock'), isNull);

    await engine.stop();
    remote.failAfter.clear();
    remote.pageCalls.clear();
    engine = make();
    await engine.start(owner);
    await settle();
    expect(engine.ready, isTrue);
    expect(engine.stock.length, 5);
    expect(remote.pageCalls[stockC], 3, reason: '4 pages in all; the first one was kept');
    expect(remote.pageCalls.containsKey(products), isFalse);
  });

  test('an empty server answer never deletes local data', () async {
    await engine.start(owner);
    await settle();
    for (final c in [products, stockC, costC]) {
      remote.col(c).clear();
    }
    await engine.fullReload();
    await settle();
    expect(engine.pub.length, 5);
    expect(engine.stock.length, 5);
    expect(await db.count('pub'), 5);
  });

  test('full reload replaces rows that are gone on the server', () async {
    await engine.start(owner);
    await settle();
    remote.col(products).remove('5');
    expect(await engine.fullReload(), isTrue);
    await settle();
    expect(engine.pub.length, 4);
  });

  test('full reload keeps the cached copy of documents with an unconfirmed sale', () async {
    await engine.start(owner);
    await settle();
    // the server has the sale already, the phone still counts it on top
    remote.col(stockC)['1']!['qty'] = 0;
    remote.col(stockC)['2']!['qty'] = 0;
    engine.held = () => {'$stockC/1'};
    expect(await engine.fullReload(), isTrue);
    expect(engine.stock['1']!['qty'], 1, reason: 'taking the server copy would subtract the sale twice');
    expect(engine.stock['2']!['qty'], 0);
    expect((await db.load('stock'))['1']!['qty'], 1);
  });

  test('permission error keeps the local data', () async {
    await engine.start(owner);
    await settle();
    remote.failCode = 'permission-denied';
    remote.failAfter[products] = 0;
    expect(await engine.fullReload(), isFalse);
    await settle();
    expect(engine.pub.length, 5);
    expect(engine.errors, contains('pub'));
  });

  test('the staff database holds no cost keys and never asks for cost', () async {
    remote.put(products, '1', {'id': 1, 'name': 'Leaky', 'costPrice': 12, '_su': ms(60)});
    await engine.start(staff);
    await settle();
    remote.emit(stockC, {'2': {'id': 2, 'qty': 1, 'costPrice': 1, 'lastPurchase': {'cost': 1}, 'markupPct': 1, '_su': ms(1)}});
    await settle();
    expect(engine.ready, isTrue);
    expect(remote.pageCalls.containsKey(costC), isFalse);
    expect(remote.watchers.containsKey(costC), isFalse);
    final rows = await db.rawJson();
    expect(rows.length, greaterThan(8));
    for (final row in rows) {
      final keys = (jsonDecode(row) as Map).keys;
      expect(keys, isNot(contains('costPrice')));
      expect(keys, isNot(contains('lastPurchase')));
      expect(keys, isNot(contains('markupPct')));
    }
  });

  test('a role without stock access gets no quantities', () async {
    await engine.start(owner);
    await settle();
    await engine.stop();
    remote.watchers.clear();
    engine = make();
    await engine.start(const Role(uid: 's2', perms: {'scan': true}));
    await settle();
    expect(engine.stock, isEmpty);
    expect(await db.count('stock'), 0);
    expect(await db.count('cost'), 0);
    expect(remote.watchers.containsKey(stockC), isFalse);
  });

  test('wipe removes stock, cost and cursors', () async {
    await engine.start(owner);
    await settle();
    await engine.wipe();
    expect(await db.rawJson(), isEmpty);
    expect(await db.getMeta('cur_stock'), isNull);
  });

  test('roles: login key and permissions as on the web', () {
    expect(loginKey('  Ali Ahmed.#1 '), 'ali_ahmed1');
    expect(owner.can('anything'), isTrue);
    expect(Role.fromDoc('x', {'perms': {'sell': true, 'scan': false}}).can('scan'), isFalse);
    expect(Role.provisional('x').perms.keys, ['sell', 'stockView']);
    expect(str(null), '');
  });
}
