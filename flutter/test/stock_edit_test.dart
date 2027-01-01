// Stock changes through the app state and the outbox, with a fake server.
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/core/stock.dart';
import 'package:diwan_next/core/stock_edit.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:diwan_next/ui/stock_changes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Tests that wait for the save to give up waiting for the server.
const slow = Timeout(Duration(minutes: 2));

class Rig {
  Rig(this.app, this.server, this.writer);
  final TestState app;
  final FakeRemote server;
  final FakeWriter writer;
  DateTime time = DateTime.utc(2026, 12, 26, 9);

  Json stock(int id) => server.col('pharmacy_stock')['$id']!;
  Json pub(int id) => server.col('pharmacy_products')['$id']!;
  int get moves => server.col('pharmacy_moves').length;

  /// Units in the batches and in the quantity of item 100 (packs of 10).
  (int, int) get units {
    final s = stock(100);
    final bt = (s['bt'] as Map).values.fold<int>(0, (a, b) => a + intOf((b as Map)['q']) * 10 + intOf(b['l']));
    return (bt, intOf(s['qty']) * 10 + intOf(s['loose']));
  }

  String shown(int id) => stockMeaning(mergeProduct(pub(id), stock(id), null));
  Future<bool> receive(int id, int q, {String e = '2028-05', int l = 0}) => app.saveStock(pid: id, type: 'receive', body: {
        'receive': {'q': q, 'l': l, 'e': e, 'pr': 0}
      });
  Future<bool> count(int id, List<Json> rows, {String? from}) => app.saveStock(pid: id, type: 'count', body: {'rows': rows}, shown: from ?? shown(id));
  Future<bool> edit(int id, Json edit) => app.saveStock(pid: id, type: 'edit', body: {'edit': edit});

  OutboxOp get op => app.outbox.ops.single;
  Future<void> pump() => app.outbox.pump();

  /// The process dies and the app is opened again on the same phone.
  Future<Outbox> reopen() async {
    app.outbox.close();
    final o = Outbox(db: app.db, writer: writer, remote: server, uid: () => ownerUid, now: () => time, onChanged: () {}, retryDelay: const Duration(hours: 1));
    await o.load();
    addTearDown(o.close);
    return o;
  }
}

Future<Rig> setup({Role? role}) async {
  final server = FakeRemote();
  final d = sampleData();
  for (final e in d.pub.entries) {
    server.put('pharmacy_products', e.key, e.value);
    server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
  }
  final writer = FakeWriter(server);
  late Rig rig;
  final app = TestState(await tempDb(), server: server, writer: writer, now: () => rig.time);
  rig = Rig(app, server, writer);
  app.seed(role ?? Role.owner(ownerUid), pub: d.pub, stock: d.stock, cost: d.cost);
  await app.outbox.setSelling(true);
  addTearDown(app.dispose);
  return rig;
}

Matcher refused(String part) => throwsA(isA<Refused>().having((e) => e.message, 'message', contains(part)));

Json row(String e, int q, [int l = 0]) => {'e': e, 'q': q, 'l': l, 'pr': 0};

void main() {
  test('receive adds to what is there, records one count move and no cost', () async {
    final r = await setup();
    expect(await r.receive(99, 4), isTrue);
    expect(r.stock(99)['qty'], 6);
    expect((r.stock(99)['bt'] as Map)['2028_05'], {'q': 4, 'l': 0});
    final move = r.server.col('pharmacy_moves').values.single;
    expect([move['kind'], move['inv'], move['no']], ['count', '', '']);
    expect(r.server.col('pharmacy_cost'), isEmpty);
    expect(r.server.col('pharmacy_invoices'), isEmpty);
    expect(r.app.invoices.list, isEmpty, reason: 'no invoice row on the phone either');
    expect(r.app.outbox.ops, isEmpty);
  });

  test('a count changes the batches; the same totals write no move', () async {
    final r = await setup();
    expect(await r.count(100, [row('2027-02', 2, 3), row('2029-03', 0)]), isTrue);
    expect(r.units, (23, 23));
    expect(r.moves, 0, reason: 'only the distribution changed');
    expect((r.stock(100)['bt'] as Map)['2027_02'], {'q': 2, 'l': 3});
    expect(await r.count(100, [row('2027-02', 1, 14)]), isTrue);
    expect(r.units, (24, 24), reason: '14 parts roll into a pack and 4');
    expect(r.moves, 1);
  });

  test('who may: switch off, a seller and «invList» write nothing', () async {
    final r = await setup();
    await r.app.outbox.setSelling(false);
    await expectLater(r.receive(99, 1), refused('صلاحية'));
    for (final perms in [
      {'sell': true},
      {'sell': true, 'invList': true}
    ]) {
      final s = await setup(role: Role(uid: 'u5', name: 'x', perms: perms, ord: 3));
      expect(s.app.canEditStock, isFalse);
      await expectLater(s.receive(99, 1), refused('صلاحية'));
      expect(s.writer.calls, 0);
    }
    final editor = await setup(role: const Role(uid: 'u6', name: 'y', perms: {'stockEdit': true, 'stockView': true}, ord: 4));
    expect(await editor.receive(99, 1), isTrue);
    expect(r.writer.calls, 0);
  });

  test('price only when manual; a barcode of another item is refused', () async {
    final r = await setup();
    r.pub(99)['pricing'] = 'percent';
    await expectLater(r.edit(99, {'price': 9000}), refused('يُعدَّل من الموقع'));
    await expectLater(r.edit(98, {'barcode': '6291041500213'}), refused('مادة أخرى'));
    expect(r.writer.calls, 0);
    expect(await r.edit(98, {'price': 9000, 'barcode': '6291041500220', 'minQty': 3}), isTrue);
    expect(r.pub(98)['price'], 9000);
    expect(r.pub(98)['barcodes'], ['6291041500220']);
    expect(r.stock(98)['minQty'], 3);
    expect(r.moves, 0);
  });

  test('with no connection the change waits on the phone, then goes up once', () async {
    final r = await setup();
    final was = intOf(r.stock(99)['qty']);
    r.server.down = true;
    r.writer.mode = Mode.offline;
    expect(await r.receive(99, 1), isFalse);
    expect(r.app.outbox.ops, hasLength(1));
    expect(intOf(r.stock(99)['qty']), was);
    r.server.down = false;
    r.writer.mode = Mode.ok;
    await r.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(intOf(r.stock(99)['qty']), was + 1);
  });

  test('a count is refused when the server changed since the screen opened', () async {
    final r = await setup();
    final seen = r.shown(99);
    r.stock(99)['qty'] = 1;
    await expectLater(r.count(99, [row('', 5)], from: seen), throwsA(isA<StockRefused>().having((e) => e.reload, 'reload', isTrue)));
    expect(r.writer.calls, 0);
    expect(r.app.outbox.ops, isEmpty);
  });

  test('while one change waits, the item takes no other; a sale of it goes after it', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    expect(await r.count(100, [row('2027-02', 5)]), isFalse);
    await expectLater(r.receive(100, 1), refused('لم تُرسل'));
    r.app.refresh();
    expect(intOf(r.app.rawStock(100)!['qty']), 5, reason: 'the screens show the pending count');
    r.app.cart.add(100, 'pack', 1);
    await r.app.issue(r.app.cart.bill);
    expect(r.server.col('pharmacy_invoices'), isEmpty, reason: 'held behind the count');
    r.writer.mode = Mode.ok;
    await r.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(r.units, (40, 40));
    expect(r.server.col('pharmacy_invoices'), hasLength(1));
  }, timeout: slow);

  test('a waiting count is never sent onto a changed stock; only removed', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    await r.count(99, [row('', 9)]);
    r.stock(99)['qty'] = 1; // sold elsewhere meanwhile
    r.writer.mode = Mode.ok;
    await r.pump();
    expect([r.op.state, r.op.error], ['failed', 'changed']);
    expect(r.stock(99)['qty'], 1);
    r.app.refresh();
    expect(intOf(r.app.rawStock(99)!['qty']), 2, reason: 'a refused count is not shown as done');
    await r.app.outbox.retry(r.op.seq);
    await r.pump();
    expect([r.op.state, r.stock(99)['qty'], r.moves], ['failed', 1, 0]);
    expect(await r.app.outbox.probeDiscard(r.op.seq, user: ownerUid, owner: true), DiscardState.none);
    expect(await r.app.outbox.discard(r.op.seq, user: ownerUid, owner: true), DiscardState.none);
    expect(r.app.outbox.ops, isEmpty);
    expect(r.stock(99)['qty'], 1);
  }, timeout: slow);

  test('a waiting receive is written anew onto the stock as it is then', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    expect(await r.receive(100, 2), isFalse);
    // another device sells one pack of the first batch
    r.stock(100).addAll({'qty': 1, 'bt': {'2027_02': {'q': 0, 'l': 3}, '2029_03': {'q': 1, 'l': 0}}});
    r.writer.mode = Mode.ok;
    await r.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(r.units, (33, 33));
    expect((r.stock(100)['bt'] as Map)['2027_02'], {'q': 0, 'l': 3});
    expect(r.moves, 1);
  }, timeout: slow);

  test('after a day a count is not sent at all; a receive only when asked', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    await r.count(99, [row('', 9)]);
    await r.receive(98, 5);
    r.writer.mode = Mode.ok;
    r.time = r.time.add(const Duration(hours: 25));
    final calls = r.writer.calls;
    await r.pump();
    expect(r.writer.calls, calls);
    expect(r.app.outbox.ops.every(r.app.outbox.isStale), isTrue);
    for (final o in r.app.outbox.ops) {
      await r.app.outbox.retry(o.seq);
    }
    await r.pump();
    expect(r.stock(99)['qty'], 2);
    expect(r.stock(98)['qty'], 3 + 5);
    expect(r.app.outbox.ops.single.pid, 99);
  }, timeout: slow);

  test('a refused count or edit offers no second try; a refused receive does', () async {
    final r = await setup();
    r.writer.mode = Mode.deny;
    await expectLater(r.count(99, [row('', 9)]), refused('رفض الخادم'));
    await expectLater(r.receive(98, 1), refused('رفض الخادم'));
    r.writer.mode = Mode.ok;
    for (final o in r.app.outbox.ops) {
      await r.app.outbox.retry(o.seq);
    }
    await r.pump();
    expect(r.app.outbox.ops.single.pid, 99);
    expect([r.stock(99)['qty'], r.stock(98)['qty']], [2, 4]);
  });

  // one rig each: a commit that never answers holds the queue behind it
  for (final (what, save, check) in <(String, Future<bool> Function(Rig), void Function(Rig))>[
    ('with a move', (r) => r.receive(99, 4), (r) => expect([r.stock(99)['qty'], r.moves], [6, 1])),
    ('without a move', (r) => r.edit(98, {'price': 9000}), (r) => expect([r.pub(98)['price'], r.moves], [9000, 0])),
  ]) {
    test('a lost answer and a restart, $what: applied once, not sent again', () async {
      final r = await setup();
      r.writer.mode = Mode.hangAfterApply;
      expect(await save(r), isFalse);
      r.writer.mode = Mode.ok;
      final calls = r.writer.calls;
      final o = await r.reopen();
      await o.pump();
      expect(o.ops, isEmpty);
      expect(r.writer.calls, calls, reason: 'found on the server, not sent again');
      check(r);
    }, timeout: slow);
  }

  test('the switch off: the outbox itself refuses a stock change', () async {
    final r = await setup();
    await r.app.outbox.setSelling(false);
    await expectLater(r.app.outbox.enqueueStock(user: ownerUid, name: 'x', intent: {'pid': 99}, chunk: Chunk('', []), basis: ''), throwsA(isA<SellingDisabled>()));
    expect(r.app.outbox.ops, isEmpty);
  });

  test('a new price brings the discount limit with it: the manager from the cost', () async {
    final r = await setup();
    r.pub(99).addAll({'price': 5000, 'dlim': 15});
    r.server.put('pharmacy_cost', '99', {'id': 99, 'costPrice': 4000});
    expect(await r.edit(99, {'price': 4300}), isTrue);
    expect([r.pub(99)['price'], r.pub(99)['dlim']], [4300, 0]);
    expect(r.pub(99).containsKey('costPrice'), isFalse);
    expect(await r.edit(99, {'price': 5000}), isTrue);
    expect(r.pub(99)['dlim'], 15);
    // the cost not split off yet: still in the stock document
    r.pub(98).addAll({'price': 5000, 'dlim': 15});
    r.stock(98)['costPrice'] = 4000;
    expect(await r.edit(98, {'price': 8000}), isTrue);
    expect(r.pub(98)['dlim'], 45);
    // no cost anywhere: left alone
    r.pub(97).addAll({'price': 5000, 'dlim': 15});
    expect(await r.edit(97, {'price': 100}), isTrue);
    expect(r.pub(97)['dlim'], 15);
  });

  test('without the cost a lower price keeps the lowest price the limit allowed', () async {
    final r = await setup(role: const Role(uid: 'u6', name: 'y', perms: {'stockEdit': true, 'stockView': true}, ord: 4));
    r.pub(99).addAll({'price': 5000, 'dlim': 15});
    // a cost this account must not read changes nothing
    r.server.put('pharmacy_cost', '99', {'id': 99, 'costPrice': 100});
    expect(await r.edit(99, {'price': 4300}), isTrue);
    expect(r.pub(99)['dlim'], 1, reason: '1% off 4300 is not below 4250');
    expect(await r.edit(99, {'price': 4000}), isTrue);
    expect(r.pub(99)['dlim'], 0);
    r.pub(98).addAll({'price': 5000, 'dlim': 15});
    expect(await r.edit(98, {'price': 6000}), isTrue);
    expect(r.pub(98)['dlim'], 15);
    expect(await r.edit(97, {'price': 10}), isTrue);
    expect(r.pub(97).containsKey('dlim'), isFalse);
  });

  test('a count leaves the server at the counted numbers, whatever is stored there', () async {
    final r = await setup();
    r.stock(100).addAll({'qty': 1, 'loose': 13});
    expect(await r.count(100, [row('2027-02', 2, 1)]), isTrue);
    expect([r.stock(100)['qty'], r.stock(100)['loose']], [2, 1]);
    final line = ((r.server.col('pharmacy_moves').values.single['lines']) as List).single as Map;
    expect([line['dq'], line['dl'], line['systemQtyAtCount']], [1, -12, 1]);
    r.stock(99)['qty'] = -2;
    expect(await r.count(99, [row('', 5)]), isTrue);
    expect(r.stock(99)['qty'], 5);
  });

  // ---- a sale queued behind a change that does not arrive ----
  /// A count of item 100 waits without a network and a sale of it is made on top.
  Future<OutboxOp> countThenSell(Rig r, {Duration between = Duration.zero}) async {
    r.writer.mode = Mode.offline;
    await r.count(100, [row('2027-02', 7)]);
    final count = r.app.outbox.ops.single;
    r.time = r.time.add(between);
    r.app.cart.add(100, 'pack', 1);
    await r.app.issue(r.app.cart.bill);
    return count;
  }

  /// Only the sale reached the server: one pack off what was there, nothing of
  /// the count.
  void onlyTheSale(Rig r) {
    expect(r.server.col('pharmacy_invoices'), hasLength(1));
    expect(r.units, (13, 13));
    expect((r.stock(100)['bt'] as Map)['2027_02'], {'q': 0, 'l': 3});
  }

  test('the count is refused: the sale behind it is written anew', () async {
    final r = await setup();
    await countThenSell(r);
    r.writer.mode = Mode.ok;
    r.writer.script.add(Mode.deny);
    await r.pump();
    expect([r.op.kind, r.op.state], ['stock', 'failed']);
    onlyTheSale(r);
  }, timeout: slow);

  test('the count is given up: the sale behind it is written anew', () async {
    final r = await setup();
    final count = await countThenSell(r);
    expect(await r.app.outbox.discard(count.seq, user: ownerUid, owner: true), DiscardState.none);
    // and a second sale made before the first one has left
    r.app.cart.add(100, 'part', 1);
    await r.app.issue(r.app.cart.bill);
    r.writer.mode = Mode.ok;
    await r.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(r.units, (12, 12));
  }, timeout: slow);

  test('the count gets a day old: the sale behind it is written anew', () async {
    final r = await setup();
    await countThenSell(r, between: const Duration(hours: 23));
    r.time = r.time.add(const Duration(hours: 2));
    r.writer.mode = Mode.ok;
    await r.pump();
    expect([r.op.kind, r.app.outbox.isStale(r.op)], ['stock', true]);
    onlyTheSale(r);
  }, timeout: slow);

  test('typed numbers: Arabic digits, no sign, no fraction', () {
    expect(wholeNumber('١٢'), 12);
    expect(wholeNumber('۳'), 3);
    expect(wholeNumber(' '), isNull);
    expect([wholeNumber('-1'), wholeNumber('1.5'), wholeNumber('a')], [-1, -1, -1]);
    expect(normCount({'subCount': 10}, 1, 25), (q: 3, l: 5));
    expect(hasRetail({'subCount': 10}), isTrue);
  });
}
