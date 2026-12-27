// The cache of «الوارد»: who gets it, what goes into it and when it is deleted.
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/purchase_repo.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const _cols = ['pharmacy_purchases', 'pharmacy_suppliers', 'pharmacy_ledger'];
const buyer = Role(uid: 'b1', name: 'مشتريات', perms: {'purchases': true});

void seedPurchases(FakeRemote r) {
  r.put(_cols[0], 'p1', {'id': 'p1', 'supplier': 'Sample Store', 'no': '1', 'date': '2026-12-01', 'items': [{'name': 'Item A', 'qty': 10, 'cost': 1000}], '_su': 1000000});
  r.put(_cols[0], 'p2', {'id': 'p2', 'supplier': 'Sample Store', 'no': '2', 'date': '2026-12-02', 'items': [{'name': 'Item B', 'qty': 1, 'cost': 500}], '_su': 2000000});
  // an old record without a server stamp
  r.put(_cols[0], 'p3', {'id': 'p3', 'supplier': 'Old', 'no': '3', 'date': '2025-01-01', 'items': [{'name': 'Item C', 'qty': 1, 'cost': 700}]});
  r.put(_cols[1], 's1', {'id': 's1', 'name': 'Sample Store', 'phone': '0000', '_su': 1500000});
  r.put(_cols[2], 'y1', {'id': 'y1', 'kind': 'pay', 'supplier': 'Sample Store', 'gross': 2000, '_su': 1600000});
  r.put(_cols[2], 'r1', {'id': 'r1', 'kind': 'ret', 'listId': 'p1', 'amount': 300, '_su': 1700000});
  r.put(_cols[2], 'c1', {'id': 'c1', 'kind': 'close', 'month': '2026-11', '_su': 1800000});
  r.put(_cols[2], 'x1', {'id': 'x1', 'kind': 'pay', 'supplier': 'Sample Store', 'gross': 999, 'del': true, '_su': 1900000});
}

void main() {
  late LocalDb db;
  late FakeRemote remote;
  late DateTime now;
  late PurchaseRepo repo;
  var denials = 0;

  PurchaseRepo build() => PurchaseRepo(db: db, remote: remote, onChanged: () {}, now: () => now, onDenied: () => denials++, pageSize: 2);
  Future<int> cached() async => await db.count('pu') + await db.count('pusup') + await db.count('pulg');
  int reads() => _cols.fold(0, (s, c) => s + (remote.pageCalls[c] ?? 0) + (remote.sinceCalls[c] ?? 0));

  setUp(() async {
    db = await tempDb();
    remote = FakeRemote();
    seedPurchases(remote);
    now = DateTime(2026, 12, 26, 12);
    denials = 0;
    repo = build();
  });
  tearDown(() => db.close());

  test('paged full read; the ledger keeps only live returns, payments and closed months', () async {
    await repo.setRole(Role.owner(ownerUid));
    await repo.open();
    final d = repo.data!;
    expect(d.purchases.length, 3);
    expect([for (final e in d.returns) e['id']], ['r1']);
    expect([for (final e in d.pays) e['id']], ['y1']);
    expect(await db.count('pulg'), 3);
    expect(d.owedTotal, 9700 + 500 + 700);
    expect(d.estimateTotal, 9700 + 500 + 700 - 2000);
    expect(remote.pageCalls[_cols[2]], 3, reason: 'four documents, two a page, and the empty one');
    expect(repo.updated, now);
  });

  test('delta after three minutes; only a full read drops a deleted list', () async {
    await repo.setRole(buyer);
    await repo.open();
    final full = reads();

    await repo.refresh();
    expect(reads(), full, reason: 'too soon to read again');

    now = now.add(const Duration(minutes: 3));
    remote.col(_cols[0]).remove('p2');
    remote.put(_cols[0], 'p4', {'id': 'p4', 'supplier': 'New', 'date': '2026-12-03', 'items': [{'qty': 1, 'cost': 100}], '_su': 3000000});
    remote.put(_cols[2], 'y1', {'id': 'y1', 'kind': 'pay', 'supplier': 'Sample Store', 'gross': 2000, 'del': true, '_su': 3100000});
    await repo.refresh();
    expect(remote.sinceCalls[_cols[0]], 1);
    expect(repo.data!.purchases.length, 4, reason: 'a hard delete does not arrive by delta');
    expect(repo.data!.list('p4'), isNotNull);
    expect(repo.data!.pays, isEmpty, reason: 'a soft delete does');

    await repo.refresh(full: true);
    expect(repo.data!.list('p2'), isNull);
    expect(repo.data!.purchases.length, 3);
    expect(await db.count('pu'), 3);
  });

  test('a day later the whole is read again', () async {
    await repo.setRole(buyer);
    await repo.open();
    final pages = remote.pageCalls[_cols[0]]!;
    remote.col(_cols[0]).remove('p2');
    now = now.add(const Duration(hours: 24));
    await repo.open();
    expect(remote.pageCalls[_cols[0]], greaterThan(pages));
    expect(repo.data!.list('p2'), isNull);
  });

  test('a first load that fails leaves nothing to total', () async {
    remote.failAfter[_cols[2]] = 1;
    remote.failCode = 'resource-exhausted';
    await repo.setRole(buyer);
    await repo.open();
    expect(repo.data, isNull);
    expect(repo.failed, isTrue);
    expect(await cached(), 0, reason: 'no half copy');

    remote.failAfter.clear();
    await repo.refresh(full: true);
    expect(repo.failed, isFalse);
    expect(repo.data!.purchases.length, 3);
  });

  test('offline: the stored copy and when it was read', () async {
    await repo.setRole(buyer);
    await repo.open();
    final at = repo.updated;
    await repo.stop();

    remote.down = true;
    now = now.add(const Duration(days: 2));
    repo = build();
    await repo.setRole(buyer);
    await repo.open();
    expect(repo.data!.purchases.length, 3);
    expect(repo.offline, isTrue);
    expect(repo.failed, isFalse);
    expect(repo.updated, at);
  });

  test('after a failure the next automatic read waits three minutes; «تحديث» does not', () async {
    remote.down = true;
    await repo.setRole(buyer);
    await repo.open();
    expect(repo.offline, isTrue);
    remote.down = false;
    await repo.open();
    await repo.refresh();
    expect(reads(), 0, reason: 'too soon');
    now = now.add(const Duration(minutes: 3));
    await repo.open();
    expect(repo.data!.purchases.length, 3);

    remote.down = true;
    await repo.refresh(full: true);
    remote.down = false;
    final before = reads();
    await repo.refresh();
    expect(reads(), before);
    await repo.refresh(full: true);
    expect(reads(), greaterThan(before));
  });

  test('other roles never receive it, whatever they call', () async {
    for (final role in const [
      Role(uid: 'u1', perms: {'sell': true, 'stockView': true, 'customers': true}),
      Role(uid: 'u2', perms: {'stockEdit': true, 'invList': true}),
      Role(uid: 'u3', perms: {'purchases': false}),
    ]) {
      await repo.setRole(role);
      await repo.open();
      await repo.refresh(full: true);
      expect(repo.data, isNull);
    }
    await repo.setRole(Role.provisional('u4'));
    await repo.open();
    expect(reads(), 0);
    expect(await cached(), 0);
    expect((await db.rawJson()).join(), isNot(contains('cost')));
  });

  test('losing «purchases» deletes the cache and its cursors', () async {
    await repo.setRole(buyer);
    await repo.open();
    expect(await cached(), greaterThan(0));
    await repo.setRole(const Role(uid: 'b1', perms: {'sell': true}));
    expect(repo.data, isNull);
    expect(await cached(), 0);
    for (final k in ['pu_full', 'pu_at', for (final c in ['pu', 'pusup', 'pulg']) 'pu_cur_$c']) {
      expect(await db.getMeta(k), isNull, reason: k);
    }
  });

  test('the server refusing a read deletes the cache', () async {
    await repo.setRole(buyer);
    await repo.open();
    remote.denied.add(_cols[0]);
    now = now.add(const Duration(minutes: 5));
    await repo.refresh();
    expect(repo.data, isNull);
    expect(repo.denied, isTrue);
    expect(denials, 1);
    expect(await cached(), 0);
  });

  test('a read still under way at logout writes nothing', () async {
    await repo.setRole(buyer);
    final loading = repo.open();
    await repo.stop();
    await db.wipe();
    await loading;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await cached(), 0);
    expect(repo.data, isNull);
  });

  group('in the app', () {
    Future<TestState> signedIn(Map<String, bool> perms) async {
      remote.put('pharmacy_users', 'u1', {'name': 'موظف', 'perms': perms, 'active': true});
      final app = TestState(db, server: remote, now: () => now);
      app.start();
      await app.login('sample@demo.invalid', 'synthetic');
      await _until(() async => app.role != null);
      // the app's own catalogue load runs in the background: let it finish, so
      // that the database is not closed under it when a test ends
      await app.engine.idle();
      return app;
    }

    test('logout deletes it', () async {
      final app = await signedIn({'purchases': true});
      await app.purchases.open();
      expect(await cached(), greaterThan(0));
      await app.logout();
      expect(app.purchases.data, isNull);
      expect(await cached(), 0);
      expect((await db.rawJson()).join(), isNot(contains('cost')));
      app.dispose();
    });

    test('the permission taken away: deleted on the next role check, never read again', () async {
      final app = await signedIn({'purchases': true});
      await app.purchases.open();
      expect(await cached(), greaterThan(0));
      remote.put('pharmacy_users', 'u1', {'name': 'موظف', 'perms': {'sell': true}, 'active': true});
      await app.recheckRole();
      expect(await cached(), 0);
      expect(app.purchases.data, isNull);
      final before = reads();
      await app.purchases.open();
      await app.purchases.refresh(full: true);
      expect(reads(), before);
      app.dispose();
    });

    test('nothing is read at app start, and a seller never reads it', () async {
      final app = await signedIn({'sell': true, 'stockView': true});
      await app.purchases.open();
      expect(reads(), 0);
      expect(await cached(), 0);
      app.dispose();
    });
  });
}

Future<void> _until(Future<bool> Function() ok) async {
  for (var i = 0; i < 200 && !await ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(await ok(), isTrue);
}
