// Issuing and cancelling through the app state, with a fake server.
import 'dart:convert';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final owner = Role.owner(ownerUid);

Future<({TestState app, FakeRemote server, FakeWriter writer})> setup() async {
  final server = FakeRemote();
  final d = sampleData();
  for (final e in d.pub.entries) {
    server.put('pharmacy_products', e.key, e.value);
    server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
  }
  final writer = FakeWriter(server);
  final app = TestState(await tempDb(), server: server, writer: writer);
  app.seed(owner, pub: d.pub, stock: d.stock, cost: d.cost);
  await app.outbox.setSelling(true);
  addTearDown(app.dispose);
  return (app: app, server: server, writer: writer);
}

Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 500 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

Matcher refused(String part) => throwsA(isA<Refused>().having((e) => e.message, 'message', contains(part)));

void main() {
  test('the bill leaves the cart once stored: it cannot be issued twice', () async {
    final s = await setup();
    s.writer.mode = Mode.hang;
    s.app.cart.add(99, 'pack', 1);
    final bill = s.app.cart.bill;
    final first = s.app.issue(bill);
    await until(() => s.app.outbox.pendingCount == 1);
    expect(s.app.cart.bill.isEmpty, isTrue);
    await expectLater(s.app.issue(s.app.cart.bill), refused('يجري إصدار'));
    await first;
    await expectLater(s.app.issue(s.app.cart.bill), refused('أضف مادة'));
    expect(s.app.outbox.pendingCount, 1);
  });

  test('refused by the server while waiting: not reported as issued', () async {
    final s = await setup();
    s.writer.mode = Mode.deny;
    s.app.cart.add(99, 'pack', 1);
    await expectLater(s.app.issue(s.app.cart.bill), throwsA(isA<SaleNotSynced>().having((e) => e.title, 'title', 'لم تتزامن الفاتورة')));
    expect(s.app.cart.bill.isEmpty, isTrue);
    expect(s.app.outbox.ops.single.failed, isTrue);
  });

  test('a refused sale is shown as sold, but the next sale and cancel are not built on it', () async {
    final s = await setup(); // product 98: three on the shelf
    int shown() => intOf(s.app.rawStock(98)!['qty']);
    final start = intOf(s.server.col('pharmacy_stock')['98']!['qty']);
    // the seeded engine has no listeners: hand it the server's stock as they would
    void arrive() {
      s.app.engine.stock = {for (final e in s.server.col('pharmacy_stock').entries) e.key: Map.of(e.value)..remove('_su')};
      s.app.refresh();
    }

    s.app.cart.add(98, 'pack', 1);
    final first = await s.app.issue(s.app.cart.bill);
    await until(() => s.app.outbox.pendingCount == 0);
    arrive();
    expect(shown(), start - 1);
    s.writer.mode = Mode.deny;
    s.app.cart.add(98, 'pack', 2);
    await expectLater(s.app.issue(s.app.cart.bill), throwsA(isA<SaleNotSynced>()));
    await until(() => shown() == start - 3);

    Map line(OutboxOp op) => ((OutboxOp.writesOf(op.chunks.single).firstWhere((w) => w['path'] == op.chunks.single['move'])['data'] as Map)['lines'] as List).single as Map;
    s.writer.mode = Mode.offline;
    s.app.cart.add(98, 'pack', 1);
    await s.app.issue(s.app.cart.bill);
    final sale = s.app.outbox.ops.last;
    expect((line(sale)['q'], line(sale)['dq'], line(sale)['systemQtyAtCount']), (start - 2, -1, start - 1));

    s.writer.mode = Mode.ok;
    await s.app.outbox.pump();
    await until(() => s.app.outbox.pendingCount == 1); // the refused one stays
    arrive();
    s.writer.mode = Mode.offline;
    await s.app.cancelInvoice('${first['id']}');
    final cancel = s.app.outbox.ops.last;
    expect((cancel.kind, line(cancel)['q'], line(cancel)['dq']), ('cancel', start - 1, 1));
  });

  test('no cancel before the first sync, nor without the stock to restore', () async {
    final s = await setup();
    s.app.cart.add(99, 'pack', 1);
    final inv = await s.app.issue(s.app.cart.bill);
    s.app.engine.ready = false;
    await expectLater(s.app.cancelInvoice('${inv['id']}'), refused('لم تكتمل المزامنة بعد'));
    expect(s.app.outbox.ops, isEmpty);
    final product = s.server.col('pharmacy_products')['99']!;
    final stock = s.server.col('pharmacy_stock')['99']!;
    final stored = {...s.server.col('pharmacy_invoices')['${inv['id']}']!, 'id': inv['id']};
    for (final missing in ['product', 'stock']) {
      expect(
        () => buildCancel(invoice: stored, product: (_) => missing == 'product' ? null : product, rawStock: (_) => missing == 'stock' ? null : stock, actor: s.app.actor(), now: DateTime(2026, 12, 26)),
        throwsA(isA<SaleBlocked>()),
        reason: missing,
      );
    }
  });

  test('a queued cancel is not called done', () async {
    final s = await setup();
    s.app.cart.add(99, 'pack', 1);
    final inv = await s.app.issue(s.app.cart.bill);
    s.writer.mode = Mode.offline;
    expect(await s.app.cancelInvoice('${inv['id']}'), 'سُجّل الإلغاء على الهاتف وينتظر الإرسال');
    expect(s.app.outbox.cancelPending('${inv['id']}'), isTrue);
  });

  test('a refused cancel says so, and giving it up restores the invoice', () async {
    final s = await setup();
    s.app.cart.add(99, 'pack', 1);
    final inv = await s.app.issue(s.app.cart.bill);
    final id = '${inv['id']}';
    Future<Json> local() async => (jsonDecode((await s.app.db.raw.query('invoices', where: 'id = ?', whereArgs: [id])).single['json'] as String) as Map).cast<String, dynamic>();
    s.writer.mode = Mode.deny;
    expect(await s.app.cancelInvoice(id), 'رفض الخادم الإلغاء، ولم تُلغَ الفاتورة');
    expect((await local())['cancelled'], isNot(true), reason: 'refused: the debt must not stay hidden');
    expect(await s.app.outbox.discard(s.app.outbox.ops.single.seq, user: ownerUid, owner: true), DiscardState.none);
    expect((await local())['cancelled'], isNot(true));
  });

  test('received below the total is credit, with the switch off', () async {
    final s = await setup();
    s.app.cart.add(99, 'pack', 1);
    final cart = s.app.cart, total = cart.bill.total;
    expect(cart.creditState().src, '');
    cart
      ..calc = true
      ..received = '${total - 750}';
    expect(cart.creditState(), (src: 'calc', paid: total - 750));
    cart.received = '$total';
    expect(cart.creditState().src, '');
    cart
      ..credit = true
      ..paidNow = '250'
      ..received = '500';
    expect(cart.creditState(), (src: 'paid', paid: 250));
    cart.zero = true;
    expect(cart.creditState(), (src: 'zero', paid: 0));
    cart.clear();
    expect((cart.credit, cart.zero, cart.calc, cart.paidNow, cart.received), (false, false, false, '', ''));
  });
}
