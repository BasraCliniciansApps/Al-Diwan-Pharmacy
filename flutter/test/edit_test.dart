// Editing an issued invoice through the app state, with a fake server: every
// refusal, what happens between opening and saving, a lost answer, and what is
// kept of the stored invoice.
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/bill.dart';
import 'package:diwan_next/core/sale/cart.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final owner = Role.owner(ownerUid);
const seller = Role(uid: 's2', name: 'بائع', perms: {'sell': true, 'stockView': true});

class Phone {
  Phone(this.app, this.server, this.writer);
  final TestState app;
  final FakeRemote server;
  final FakeWriter writer;
  DateTime time = DateTime(2026, 12, 26, 12);

  Map<String, Json> col(String c) => server.col(c);
  Json inv(String id) => server.col('pharmacy_invoices')[id]!;
  int qty(int id) => intOf(server.col('pharmacy_stock')['$id']!['qty']);

  /// The seeded engine has no listeners: hand it the server's copies.
  void arrive() {
    app.engine.stock = {for (final e in col('pharmacy_stock').entries) e.key: Map.of(e.value)..remove('_su')};
    app.refresh();
  }

  Future<void> pass([Duration d = const Duration(seconds: 1)]) async => time = time.add(d);

  /// Issues [lines] and waits for the server.
  Future<String> sell(List<(int, num)> lines, {String paid = '', String customer = ''}) async {
    for (final (id, n) in lines) {
      app.cart.add(id, 'pack', n);
    }
    app.cart.bill
      ..paid = paid
      ..customer = customer;
    final inv = await app.issue(app.cart.bill);
    await until(() => app.outbox.pendingCount == 0);
    arrive();
    await pass();
    return str(inv['id']);
  }

  /// The edit screen's bill and cart for [opened].
  Cart cartOf(Json opened) => Cart(billOfInvoice(opened), app.saleEnv().copyWith(restore: deductedOf(opened)));

  List<String> moves(String id) => col('pharmacy_moves').keys.where((k) => k.startsWith('$id:edit:')).toList();
  List<String> logs(String id) => col('pharmacy_log').keys.where((k) => k.startsWith('e') && k.contains('_${id}_')).toList();
}

Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 500 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

Future<Phone> phone([Role? role]) async {
  final server = FakeRemote();
  final d = sampleData();
  d.stock['99']!['qty'] = 10;
  for (final e in d.pub.entries) {
    server.put('pharmacy_products', e.key, e.value);
    server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
  }
  final writer = FakeWriter(server);
  late Phone p;
  final app = TestState(await tempDb(), server: server, writer: writer, now: () => p.time);
  p = Phone(app, server, writer);
  final me = role ?? owner;
  app.seed(me, pub: d.pub, stock: d.stock, cost: me.owner ? d.cost : const {});
  await app.outbox.setSelling(true);
  addTearDown(app.dispose);
  return p;
}

Matcher refused(String part) => throwsA(isA<Refused>().having((e) => e.message, 'message', contains(part)));

void main() {
  test('an item edit corrects the stock by the difference, once, and logs under a new id each time', () async {
    final p = await phone();
    final start = p.qty(99);
    final id = await p.sell([(99, 2)]);
    expect(p.qty(99), start - 2);

    var opened = await p.app.openEdit(id);
    var cart = p.cartOf(opened)..setQty(99, 'pack', 3);
    expect(await p.app.saveItemEdit(opened, cart.bill), isTrue);
    expect(p.qty(99), start - 3);
    var inv = p.inv(id);
    expect((inv['items'] as List).single['qty'], 3);
    expect((inv['deductedLines'] as List).fold<num>(0, (s, l) => s + (l['n'] as num)), 3);
    expect(inv['total'], cart.bill.total);
    expect(inv['no'], opened['no']);
    expect(inv['issuedTs'], opened['issuedTs']);
    expect(inv['editedAt'], isNotNull);
    expect(p.moves(id), hasLength(1));
    expect(p.col('pharmacy_moves')[p.moves(id).single]!['kind'], 'edit');
    expect(p.logs(id), hasLength(1));
    expect(p.app.outbox.ops, isEmpty);

    await p.pass();
    p.arrive();
    opened = await p.app.openEdit(id);
    cart = p.cartOf(opened)..setQty(99, 'pack', 1);
    expect(await p.app.saveItemEdit(opened, cart.bill), isTrue);
    expect(p.qty(99), start - 1);
    expect(p.moves(id), hasLength(2));
    expect(p.logs(id), hasLength(2));
    // and a cancel returns exactly what is left deducted
    await p.pass();
    p.arrive();
    await p.app.cancelInvoice(id);
    await until(() => p.app.outbox.pendingCount == 0);
    expect(p.qty(99), start);
  });

  test('unknown fields, hand-typed lines, kept prices and old costs survive an edit', () async {
    final p = await phone();
    final id = await p.sell([(99, 1)]);
    final stored = p.inv(id);
    final price = (stored['items'] as List).single['price'], cost = (stored['items'] as List).single['cost'];
    expect(cost, isNotNull);
    stored['webOnly'] = {'a': 1};
    stored['dateLog'] = [{'from': 'x'}];
    stored['items'] = [
      {'name': 'سطر يدوي', 'qty': 1, 'price': 500},
      {...(stored['items'] as List).single as Map, 'webNote': 'n'},
    ];
    // the manager changed the price and the cost since
    p.col('pharmacy_products')['99']!['price'] = (price as num) + 1000;
    p.app.engine.pub = {for (final e in p.col('pharmacy_products').entries) e.key: Map.of(e.value)};
    p.app.engine.cost = {...p.app.engine.cost, '99': {'id': 99, 'costPrice': (cost as num) + 777}};
    p.app.refresh();

    final opened = await p.app.openEdit(id);
    final cart = p.cartOf(opened)..setQty(99, 'pack', 2);
    cart.add(98, 'pack', 1);
    expect(await p.app.saveItemEdit(opened, cart.bill), isTrue);
    final inv = p.inv(id);
    final items = (inv['items'] as List).cast<Map>();
    expect(items.first, {'name': 'سطر يدوي', 'qty': 1, 'price': 500});
    expect((items[1]['price'], items[1]['cost'], items[1]['webNote'], items[1]['qty']), (price, cost, 'n', 2));
    expect(items[2]['pid'], 98);
    expect(inv['webOnly'], {'a': 1});
    expect(inv['dateLog'], [{'from': 'x'}]);
    expect(inv['total'], 500 + price * 2 + (items[2]['price'] as num));
    expect(inv['byUid'], opened['byUid']);
  });

  test('who may not, and when not: nothing is written', () async {
    final p = await phone();
    final id = await p.sell([(99, 1)]);
    final stock = p.qty(99);

    // with no connection it opens from the phone's own copy
    p.server.down = true;
    expect((await p.app.openEdit(id))['id'], id);
    p.server.down = false;

    await p.app.outbox.setSelling(false);
    await expectLater(p.app.openEdit(id), refused('غير مفعّل'));
    await p.app.outbox.setSelling(true);

    p.inv(id)['cancelled'] = true;
    await expectLater(p.app.openEdit(id), refused('ملغاة'));
    p.inv(id)['cancelled'] = false;
    p.inv(id)['deleted'] = true;
    await expectLater(p.app.openEdit(id), refused('محذوفة'));
    expect(p.writer.edited, 0);
    expect(p.qty(99), stock);
  });

  test('a seller edits only their own invoice', () async {
    final p = await phone(seller);
    final id = await p.sell([(99, 1)]);
    var opened = await p.app.openEdit(id);
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 2)).bill), isTrue);
    await p.pass();
    p.inv(id)['byUid'] = 'other';
    await expectLater(p.app.openEdit(id), refused('لا تملك صلاحية'));
    // taken over between opening and saving
    p.inv(id)['byUid'] = seller.uid;
    opened = await p.app.openEdit(id);
    p.inv(id)['byUid'] = 'other';
    final before = p.qty(99);
    await expectLater(p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 1)).bill), refused('لا تملك صلاحية'));
    expect(p.qty(99), before);
    expect(p.app.outbox.ops, isEmpty);
  });

  test('anything unsent or refused on the invoice or its items blocks the edit', () async {
    final p = await phone();
    final id = await p.sell([(99, 1)], paid: '0', customer: 'زبون');
    final other = await p.sell([(98, 1)]);
    // another sale of the same item waits
    p.writer.mode = Mode.offline;
    p.app.cart.add(99, 'pack', 1);
    await p.app.issue(p.app.cart.bill);
    await expectLater(p.app.openEdit(id), refused('لمادة من هذه الفاتورة'));
    // adding that item to another invoice is refused too
    final opened = await p.app.openEdit(other);
    final cart = p.cartOf(opened)..add(99, 'pack', 1);
    await expectLater(p.app.saveItemEdit(opened, cart.bill), refused('لمادة من هذه الفاتورة'));
    p.writer.mode = Mode.ok;
    await p.app.outbox.pump();
    await until(() => p.app.outbox.pendingCount == 0);
    p.arrive();

    // a payment waiting on the invoice
    p.app.invoices.complete = true;
    await p.app.invoices.reload();
    p.writer.mode = Mode.offline;
    await p.app.pay('زبون', [(invoice: p.app.invoiceView.firstWhere((i) => i['id'] == id), take: 500)], wait: const Duration(milliseconds: 50));
    await expectLater(p.app.openEdit(id), refused('دفعة'));
    expect(p.writer.edited, 0);
  });

  test('a payment, a cancel or a web edit between opening and saving: refused, nothing changed', () async {
    for (final meanwhile in <void Function(Json)>[
      (inv) => inv['payments'] = [{'pid': 'z', 'amount': 100}],
      (inv) => inv['cancelled'] = true,
      (inv) => inv['editedAt'] = '2026-12-26T09:00:00.000Z',
      (inv) => inv['notes'] = 'من الموقع',
    ]) {
      final p = await phone();
      final id = await p.sell([(99, 2)]);
      final opened = await p.app.openEdit(id);
      meanwhile(p.inv(id));
      final stock = p.qty(99), server = Map.of(p.inv(id));
      await expectLater(p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 3)).bill), refused(invoiceChanged));
      expect(p.qty(99), stock);
      expect(p.inv(id), server);
      expect(p.moves(id), isEmpty);
      expect(p.app.outbox.ops, isEmpty);
      final form = DataForm.of(opened)..notes = 'x';
      await expectLater(p.app.saveDataEdit(opened, form), refused(invoiceChanged));
      expect(p.inv(id), server);
    }
  });

  test('what may not be saved', () async {
    final p = await phone();
    final id = await p.sell([(99, 2)]);
    final opened = await p.app.openEdit(id);
    Future<void> no(String part, void Function(Cart) change) async {
      final cart = p.cartOf(opened);
      change(cart);
      expect(() => p.app.previewEdit(opened, cart.bill), refused(part));
      await expectLater(p.app.saveItemEdit(opened, cart.bill), refused(part));
      expect(p.app.outbox.ops, isEmpty, reason: part);
    }

    await no('بلا مواد', (c) => c.remove(99, 'pack'));
    await no('منتهية', (c) => c.bill.items.add(BillLine(pid: 99, name: 'x', qty: 1, price: 1, unit: 'pack', exp: '2020-01')));
    await no('الخصم أكبر', (c) => c.bill.discount = '999999999');
    opened['paid'] = p.inv(id)['paid'] = 100;
    await no('اسم الزبون', (c) => c.bill.customer = '');
    opened['paid'] = p.inv(id)['paid'] = '';
    p.col('pharmacy_stock').remove('98');
    p.app.engine.stock = {...p.app.engine.stock}..remove('98');
    p.app.refresh();
    await no('غير موجودة في المخزن', (c) => c.bill.items.add(BillLine(pid: 98, name: 'x', qty: 1, price: 1, unit: 'pack')));
    expect(p.writer.edited, 0);
  });

  test('a seller: no sale beyond the shelf and no larger discount', () async {
    final p = await phone(seller);
    p.col('pharmacy_stock')['99']!['counted'] = true;
    p.arrive();
    final id = await p.sell([(99, 1)]);
    final opened = await p.app.openEdit(id);
    var cart = p.cartOf(opened)..bill.items.single.qty = 1000;
    await expectLater(p.app.saveItemEdit(opened, cart.bill), refused('المتوفر لا يكفي'));
    cart = p.cartOf(opened)..bill.discount = '100000';
    await expectLater(p.app.saveItemEdit(opened, cart.bill), refused('الخصم'));
    final form = DataForm.of(opened)..discount = '1';
    final allow = p.cartOf(opened).limits().allow;
    if (allow < 1) await expectLater(p.app.saveDataEdit(opened, form), refused('خصم'));
    expect(p.writer.edited, 0);
  });

  test('refused by the server: said, and nothing left behind', () async {
    final p = await phone();
    final id = await p.sell([(99, 1)]);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.deny;
    await expectLater(p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 2)).bill), refused('لا تملك الصلاحية'));
    expect(p.app.outbox.ops, isEmpty);
  });

  test('the answer is lost but the edit arrived: looked up, not sent again', () async {
    final p = await phone();
    final start = p.qty(99);
    final id = await p.sell([(99, 1)]);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.lost;
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 3)).bill), isFalse);
    expect(p.app.outbox.ops.single.isEdit, isTrue);
    expect(p.app.cancelBlock(id), editUnconfirmed);
    expect(p.app.outbox.hasOpForItem(99), isTrue);
    await expectLater(p.app.openEdit(id), refused(editUnconfirmed));
    final calls = p.writer.calls;
    // also after the app was killed
    await p.app.outbox.load();
    await p.app.outbox.pump();
    expect(p.app.outbox.ops, isEmpty);
    expect(p.writer.calls, calls);
    expect(p.qty(99), start - 3);
  });

  test('the answer is lost and nothing arrived: after a few minutes it is said, and no longer blocks', () async {
    final p = await phone();
    final id = await p.sell([(99, 1)]);
    final stock = p.qty(99);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.offline;
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 3)).bill), isFalse);
    final calls = p.writer.calls;
    await p.pass(const Duration(minutes: 1));
    await p.app.outbox.pump();
    expect(p.app.outbox.ops.single.failed, isFalse);
    await p.pass(const Duration(minutes: 5));
    // without a connection nothing is concluded
    p.server.down = true;
    await p.app.outbox.pump();
    expect(p.app.outbox.ops.single.failed, isFalse);
    p.server.down = false;
    await p.app.outbox.pump();
    final op = p.app.outbox.ops.single;
    expect((op.failed, op.error), (true, 'lost'));
    expect(p.app.outbox.hasOpFor(id), isFalse);
    expect(p.app.outbox.hasOpForItem(99), isFalse);
    await p.app.outbox.retry(op.seq);
    expect(p.writer.calls, calls);
    expect(p.qty(99), stock);
    await p.app.outbox.dismissEdit(op.seq);
    expect(p.app.outbox.ops, isEmpty);
  });

  test('a transaction that runs again after it was applied changes nothing more', () async {
    final p = await phone();
    final start = p.qty(99);
    final id = await p.sell([(99, 1)]);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.retried;
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 3)).bill), isTrue);
    expect(p.writer.edited, 1);
    expect(p.qty(99), start - 3);
  });

  test('a data edit: the paid amount and the date are recorded as the web records them', () async {
    final p = await phone();
    final id = await p.sell([(99, 2)], paid: '100', customer: 'زبون');
    final stock = p.qty(99);
    var opened = await p.app.openEdit(id);
    await expectLater(p.app.saveDataEdit(opened, DataForm.of(opened)..customer = ''), refused('اسم الزبون'));
    await expectLater(p.app.saveDataEdit(opened, DataForm.of(opened)..date = '2027-01-01'), refused('تاريخ'));
    await expectLater(p.app.saveDataEdit(opened, DataForm.of(opened)..date = '2026-02-30'), refused('تاريخ'));
    final form = DataForm.of(opened)
      ..paid = '300'
      ..date = '2026-12-01'
      ..doctor = 'دكتور سامي';
    expect(await p.app.saveDataEdit(opened, form), isTrue);
    var inv = p.inv(id);
    expect((inv['paid'], inv['date'], inv['doctor']), (300, '2026-12-01', 'د. سامي'));
    expect((inv['payments'] as List).single, {'at': '2026-12-26', 'amount': 200, 'adj': true});
    expect((inv['dateLog'] as List).single['from'], '2026-12-26');
    expect(p.qty(99), stock);
    expect(p.moves(id), isEmpty);

    // paid in full
    await p.pass();
    opened = await p.app.openEdit(id);
    expect(await p.app.saveDataEdit(opened, DataForm.of(opened)..paid = '999999'), isTrue);
    inv = p.inv(id);
    expect(inv['paid'], '');
    expect(inv['payments'], hasLength(1));
  });

  test('a seller keeps a granted discount only while the lines still carry it', () async {
    final p = await phone(seller);
    final id = await p.sell([(99, 2)]);
    p.inv(id)['discount'] = '1000'; // granted by the manager
    var opened = await p.app.openEdit(id);
    // lines removed, the discount left as it is
    await expectLater(p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 1)).bill), refused('خصم'));
    expect(p.writer.edited, 0);
    // nothing about the money changed: kept
    expect(await p.app.saveItemEdit(opened, p.cartOf(opened).bill..notes = 'x'), isTrue);
    await p.pass();
    p.arrive();
    opened = await p.app.openEdit(id);
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 3)).bill), isTrue);
  });

  test('a lost edit that was told does not keep the invoice from being cancelled', () async {
    final p = await phone();
    final id = await p.sell([(99, 1)]);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.offline;
    await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 2)).bill);
    await p.pass(const Duration(minutes: 5));
    await p.app.outbox.pump();
    expect(p.app.outbox.ops.single.failed, isTrue);
    expect(p.app.outbox.ops.single.invoiceIds, isEmpty);
    p.writer.mode = Mode.ok;
    await p.app.cancelInvoice(id);
    await until(() => p.inv(id)['cancelled'] == true);
    expect(p.qty(99), 10);
  });

  test('only the author or the manager looks up a lost edit', () async {
    final p = await phone(seller);
    final id = await p.sell([(99, 1)]);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.lost;
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 2)).bill), isFalse);
    await p.pass(const Duration(minutes: 5));
    final d = sampleData();
    p.app.seed(const Role(uid: 's9', name: 'آخر', perms: {'sell': true}), pub: d.pub, stock: d.stock);
    await p.app.outbox.pump();
    expect((p.app.outbox.ops.single.isEdit, p.app.outbox.ops.single.failed), (true, false));
    p.app.seed(owner, pub: d.pub, stock: d.stock, cost: d.cost);
    await p.app.outbox.pump();
    expect(p.app.outbox.ops, isEmpty);
  });

  test('while an edit is unconfirmed its items are not sold, and no number is used up', () async {
    final p = await phone();
    final other = await p.sell([(99, 1)]);
    final id = await p.sell([(99, 1)]);
    final last = str(p.inv(id)['no']);
    final opened = await p.app.openEdit(id);
    p.writer.mode = Mode.lost;
    expect(await p.app.saveItemEdit(opened, (p.cartOf(opened)..setQty(99, 'pack', 2)).bill), isFalse);
    p.writer.mode = Mode.ok;
    final stock = p.qty(99);
    p.app.cart.add(99, 'pack', 1);
    await expectLater(p.app.issue(p.app.cart.bill), refused('يجري التأكد من تعديل'));
    expect(p.app.cart.bill.items, hasLength(1));
    // cancelling another invoice writes that item's stock too
    await expectLater(p.app.cancelInvoice(other), refused('يجري التأكد من تعديل'));
    expect(p.qty(99), stock);
    // other items sell
    p.app.cart.clear();
    p.app.cart.add(98, 'pack', 1);
    await p.app.issue(p.app.cart.bill);
    await until(() => p.app.outbox.ops.length == 1 || p.app.outbox.ops.isEmpty);
    await p.app.outbox.pump();
    await until(() => p.app.outbox.ops.isEmpty);
    p.arrive();
    p.app.cart.add(99, 'pack', 1);
    final sale = await p.app.issue(p.app.cart.bill);
    expect(int.parse(str(sale['no']).split('-').last), int.parse(last.split('-').last) + 2);
  });

  test('minus then plus on an item over two batches keeps the invoice price, so does the split', () async {
    final p = await phone();
    final id = await p.sell([(100, 2)]);
    final items = (p.inv(id)['items'] as List).cast<Map>();
    expect(items, hasLength(2));
    final price = items.first['price'] as num;
    p.col('pharmacy_products')['100']!['price'] = price + 1000;
    p.app.engine.pub = {for (final e in p.col('pharmacy_products').entries) e.key: Map.of(e.value)};
    p.app.refresh();
    final opened = await p.app.openEdit(id);
    var cart = p.cartOf(opened)
      ..step(100, 'pack', -1)
      ..step(100, 'pack', 1);
    expect([for (final it in cart.bill.items) it.price], [price, price]);
    cart = p.cartOf(opened);
    final lines = cart.bill.items;
    cart.split(100, 'pack', [(e: lines.last.exp, pr: lines.last.bpr, n: 1)]);
    cart.split(100, 'pack', [for (final it in billOfInvoice(opened).items) (e: it.exp, pr: it.bpr, n: it.qty)]);
    expect([for (final it in cart.bill.items) it.price], [price, price]);
  });
}
