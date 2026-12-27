// Debt payments (exactly once, whatever happens) and the complete history.
import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/data/invoice_repo.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final owner = Role.owner(ownerUid);
const cashier = Role(uid: 'c1', name: 'محاسب', perms: {'customers': true});

Json invoice(String id, {num qty = 10, Object? paid = '5000', String customer = 'زبون تجريبي', String date = '2026-12-01', int su = 1000}) => {
      'id': id,
      'no': 'INV-$id',
      'issued': true,
      'customer': customer,
      'date': date,
      'issuedTs': '${date}T09:00:00.000Z',
      'items': [{'name': 'Sample', 'qty': qty, 'price': 1000}],
      'paid': paid,
      'byUid': 'u9',
      '_su': su,
    };

class Setup {
  Setup(this.app, this.server, this.writer);
  TestState app;
  final FakeRemote server;
  final FakeWriter writer;

  Json cloud(String id) => server.col('pharmacy_invoices')[id]!;
  Json shown(String id) => app.invoiceView.firstWhere((i) => i['id'] == id);
  num remaining(String id) => invRemaining(shown(id));

  /// The process dies; the same database is opened again.
  Future<void> restart(LocalDb db, Role role) async {
    app.outbox.close();
    await app.invoices.stop();
    app = TestState(db, server: server, writer: writer);
    app.seed(role);
    await app.outbox.load();
    await app.invoices.start(role);
  }
}

Future<Setup> setup({Role? role, List<Json>? invoices, LocalDb? db}) async {
  final server = FakeRemote();
  for (final i in invoices ?? [invoice('a'), invoice('b', qty: 3, paid: '0', date: '2026-12-02')]) {
    server.put('pharmacy_invoices', i['id'] as String, Map.of(i));
  }
  final writer = FakeWriter(server);
  final app = TestState(db ?? await tempDb(), server: server, writer: writer);
  app.seed(role ?? owner);
  await app.outbox.setSelling(true);
  await app.invoices.start(role ?? owner);
  addTearDown(() => app.outbox.close());
  return Setup(app, server, writer);
}

Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 500 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

// Long enough for a loaded CI runner; only the offline cases wait all of it.
const quick = Duration(seconds: 2);

Future<({bool failed, String message})> pay(Setup s, double amount) {
  final g = s.app.customers.values.single;
  return s.app.pay(g.name, cuAllocate(g, amount).parts, wait: quick);
}

void main() {
  test('a down payment stored as text is added to, not replaced', () async {
    final s = await setup();
    expect(s.app.customers.values.single.owed, 8000);
    final r = await s.app.pay('x', [(invoice: s.shown('a'), take: 2000.0)], wait: quick);
    expect(r.message, 'تم تسجيل الدفعة');
    expect(s.cloud('a')['paid'], 7000);
    expect(s.cloud('a')['paid'], isA<num>());
    expect(s.remaining('a'), 3000);
    expect(s.app.outbox.ops, isEmpty);
    final rec = paymentsOf(s.cloud('a')).single;
    expect((rec['by'], rec['byUid'], rec['amount'], rec['at']), ('المدير', ownerUid, 2000, '2026-12-26'));
  });

  test('spread over the oldest first; offline it waits, is shown, and is sent once', () async {
    final s = await setup();
    s.writer.mode = Mode.offline;
    final r = await pay(s, 6000);
    expect(r.message, 'حُفظت على الهاتف وستُرسل عند توفر الاتصال');
    expect(s.app.outbox.ops.single.chunks, hasLength(2));
    expect((s.remaining('a'), s.remaining('b')), (0, 2000), reason: 'shown at once');
    expect(s.app.outbox.hasOpFor('b'), isTrue);
    expect(s.cloud('a')['paid'], '5000');
    s.writer.mode = Mode.ok;
    await s.app.outbox.pump();
    await s.app.outbox.pump();
    expect((s.cloud('a')['paid'], s.cloud('b')['paid']), (10000, 1000));
    expect((s.remaining('a'), s.remaining('b')), (0, 2000));
    expect(s.writer.paid, 2);
    expect(s.app.outbox.ops, isEmpty);
  });

  test('the reply is lost: a restart sends the same pid and it counts once', () async {
    final db = await tempDb();
    final s = await setup(db: db);
    s.writer.mode = Mode.hangAfterApply;
    await s.app.pay('x', [(invoice: s.shown('a'), take: 2000.0)], wait: quick);
    final pid = s.app.outbox.pendingPays('a').single['pid'];
    expect(s.remaining('a'), 3000);
    s.writer.mode = Mode.ok;
    await s.restart(db, owner);
    expect(s.app.outbox.pendingPays('a').single['pid'], pid);
    expect(s.remaining('a'), 3000, reason: 'the server copy and the pending one are one payment');
    await s.app.outbox.pump();
    expect(s.cloud('a')['paid'], 7000);
    expect(paymentsOf(s.cloud('a')), hasLength(1));
    expect(s.writer.paid, 1);
    expect(s.app.outbox.ops, isEmpty);
  });

  test('cancelled or gone before sending: nothing written, the others recorded', () async {
    final s = await setup();
    s.writer.mode = Mode.offline;
    await pay(s, 8000);
    s.cloud('a')['cancelled'] = true;
    s.writer.mode = Mode.ok;
    await s.app.outbox.pump();
    expect(s.cloud('a')['paid'], '5000');
    expect(s.cloud('b')['paid'], 3000);
    final op = s.app.outbox.ops.single;
    expect(op.failed, isTrue);
    expect(paymentReport(op), contains('لم تُسجَّل الدفعة لأن الفاتورة INV-a أُلغيت. راجِع المبلغ المستلم مع الزبون.'));
    expect(paymentReport(op), contains('سُجّلت 3,000 د.ع على الفاتورة INV-b'));
    expect(s.app.outbox.pendingPays('a'), isEmpty, reason: 'a refused payment is not shown as paid');

    final gone = await setup(invoices: [invoice('a')]);
    final line = (invoice: gone.shown('a'), take: 100.0);
    gone.server.col('pharmacy_invoices').clear();
    final r = await gone.app.pay('x', [line], wait: quick);
    expect(r.failed, isTrue);
    expect(r.message, contains('لم تعد موجودة'));
    expect(gone.server.col('pharmacy_invoices'), isEmpty, reason: 'never recreated');
  });

  test('refused for lack of permission', () async {
    final s = await setup();
    s.writer.mode = Mode.deny;
    final r = await pay(s, 500);
    expect(r.failed, isTrue);
    expect(r.message, contains('لا تملك صلاحية تسجيل الدفعة على السحابة. يلزم أن يسجّلها المدير.'));
    expect(s.cloud('a')['paid'], '5000');
    s.writer.mode = Mode.ok;
    await s.app.outbox.retry(s.app.outbox.ops.single.seq);
    expect(s.cloud('a')['paid'], 5500);
  });

  test('switch off or no permission: nothing is queued', () async {
    final s = await setup();
    await s.app.outbox.setSelling(false);
    expect(s.app.payBlock, 'البيع غير مفعّل على هذا الهاتف');
    await expectLater(pay(s, 100), throwsA(isA<Refused>()));
    await expectLater(s.app.outbox.enqueuePayment(user: 'u', customer: 'x', parts: [(inv: 'a', no: 'n', pay: {'pid': 'p'})]), throwsA(isA<SellingDisabled>()));
    expect(s.app.outbox.ops, isEmpty);
    await s.app.outbox.setSelling(true);
    s.app.seed(const Role(uid: 's2', perms: {'sell': true}));
    expect(s.app.payBlock, 'لا تملك صلاحية تسجيل الدفعات');
    expect(s.writer.calls, 0);
  });

  test('another device paid meanwhile: still recorded, the excess shows', () async {
    final s = await setup(invoices: [invoice('a')]);
    s.writer.mode = Mode.offline;
    await pay(s, 5000);
    s.cloud('a')['paid'] = 9000;
    s.writer.mode = Mode.ok;
    await s.app.outbox.pump();
    expect(s.cloud('a')['paid'], 14000);
    expect(invExcess(s.shown('a')), 4000);
  });

  test('giving up a payment: judged by the pids on the server', () async {
    final s = await setup();
    s.writer.script.addAll([Mode.ok, Mode.offline]);
    s.writer.mode = Mode.offline;
    await pay(s, 8000);
    final seq = s.app.outbox.ops.single.seq;
    await until(() => !s.app.outbox.isSending(seq));
    expect(await s.app.outbox.discard(seq, user: 'x', owner: false), DiscardState.forbidden);
    expect(await s.app.outbox.discard(seq, user: ownerUid, owner: true), DiscardState.partial);
    // the second had arrived after all
    final p = s.app.outbox.pendingPays('b').single;
    s.writer.mode = Mode.ok;
    await s.writer.commitPayment('b', p);
    expect(await s.app.outbox.discard(seq, user: ownerUid, owner: true, expected: DiscardState.partial), DiscardState.arrived);
    expect(s.app.outbox.ops, isEmpty);
    expect(s.cloud('b')['paid'], 3000);

    final none = await setup();
    none.writer.mode = Mode.offline;
    await pay(none, 500);
    final n = none.app.outbox.ops.single.seq;
    await until(() => !none.app.outbox.isSending(n));
    expect(await none.app.outbox.discard(n, user: ownerUid, owner: true), DiscardState.none);
    expect(none.remaining('a'), 5000);
  });

  test('no approval by age for a payment', () async {
    final s = await setup();
    s.writer.mode = Mode.offline;
    await pay(s, 500);
    final op = s.app.outbox.ops.single;
    final old = OutboxOp(seq: op.seq, uid: op.uid, inv: op.inv, kind: 'payment', createdMs: 0, data: op.data);
    expect(s.app.outbox.isStale(old), isFalse);
  });

  group('cancel and the debt', () {
    /// A credit sale that reached the server, then a cancel.
    Future<(Setup, String)> sold() async {
      final s = await setup(invoices: []);
      final d = sampleData();
      for (final e in d.pub.entries) {
        s.server.put('pharmacy_products', e.key, e.value);
        s.server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
      }
      s.app.seed(owner, pub: d.pub, stock: d.stock, cost: d.cost);
      s.app.cart.add(99, 'pack', 1);
      s.app.cart.bill
        ..paid = '0'
        ..customer = 'زبون تجريبي';
      final inv = await s.app.issue(s.app.cart.bill);
      await s.app.invoices.reload();
      return (s, '${inv['id']}');
    }

    test('refused: the debt shows again, with what the server holds now', () async {
      final (s, id) = await sold();
      final owed = s.app.customers.values.single.owed;
      expect(owed, greaterThan(0));
      // meanwhile another device collected 250
      final cloud = s.cloud(id);
      s.writer.mode = Mode.deny;
      s.writer.onCommit = () => cloud['paid'] = 250;
      expect(await s.app.cancelInvoice(id), 'رفض الخادم الإلغاء، ولم تُلغَ الفاتورة');
      await until(() => s.app.customers.values.isNotEmpty && s.app.customers.values.single.owed == owed - 250);
      expect(s.app.outbox.ops.single.failed, isTrue);
    });

    test('an update skipped while the cancel waited is read once it is given up', () async {
      final (s, id) = await sold();
      final owed = s.app.customers.values.single.owed;
      s.writer.mode = Mode.offline;
      await s.app.cancelInvoice(id);
      expect(s.app.customers, isEmpty);
      // a payment from another device arrives and the cursor passes it
      s.cloud(id)['paid'] = 250;
      final t = DateTime.utc(2026, 12, 26, 12).millisecondsSinceEpoch;
      s.server.emit('pharmacy_invoices', {id: {...s.cloud(id), '_su': t}});
      var marked = false;
      for (var i = 0; i < 300 && !marked; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        marked = await s.app.db.getMeta('reread:pharmacy_invoices/$id') != null;
      }
      expect(marked, isTrue);
      final seq = s.app.outbox.ops.single.seq;
      await until(() => !s.app.outbox.isSending(seq));
      expect(await s.app.outbox.discard(seq, user: ownerUid, owner: true), DiscardState.none);
      await until(() => s.app.customers.values.isNotEmpty && s.app.customers.values.single.owed == owed - 250);
      expect(await s.app.db.getMeta('reread:pharmacy_invoices/$id'), isNull);
    });

    test('a payment part waiting or refused: cancel says why, and nothing is thrown loose', () async {
      final s = await setup();
      s.app.seed(owner);
      s.writer.script.addAll([Mode.ok, Mode.offline]);
      s.writer.mode = Mode.offline;
      await pay(s, 8000);
      expect(s.app.cancelBlock('b'), contains('دفعة'));
      expect(s.app.cancelBlock('a'), isNull, reason: 'its part arrived');
      await expectLater(s.app.cancelInvoice('b'), throwsA(isA<Refused>()));
      // the op is filed under «a»: its cancel is not refused by the store
      final op = await s.app.outbox.enqueueCancel(user: ownerUid, invId: 'a', build: () => SaleDocs({...s.shown('a'), 'cancelled': true}, []));
      expect(op.kind, 'cancel');
    });

    test('a payment on a sale not yet sent says what it waits for', () async {
      final (s, _) = await sold();
      s.writer.mode = Mode.offline;
      s.app.cart.add(99, 'pack', 1);
      s.app.cart.bill
        ..paid = '0'
        ..customer = 'زبون ثان';
      final inv = await s.app.issue(s.app.cart.bill);
      await s.app.invoices.reload();
      final r = await s.app.pay('x', [(invoice: s.shown('${inv['id']}'), take: 250.0)], wait: quick);
      expect(r.message, contains('تُرسل الدفعة بعد وصول فاتورة البيع'));
      expect(s.writer.paid, 0);
    });
  });

  test('losing «الزبائن» removes the cached invoices, not the unsent work', () async {
    final s = await setup(role: cashier);
    s.writer.mode = Mode.offline;
    await s.app.pay('x', [(invoice: s.shown('b'), take: 100.0)], wait: quick);
    await s.app.invoices.stop();
    await s.app.invoices.start(const Role(uid: 'c1', perms: {}));
    expect([for (final r in await s.app.db.raw.query('invoices')) r['id']], ['b'], reason: 'it has an unsent payment');
    expect(await s.app.db.getMeta('inv_full'), isNull);
    expect(s.app.outbox.ops, hasLength(1));
  });

  test('resume: the full history rides its listener, others fetch when old', () async {
    var time = DateTime(2026, 12, 26, 12);
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', invoice('a'));
    final r = InvoiceRepo(db: await tempDb(), remote: server, onChanged: () {}, now: () => time);
    await r.start(const Role(uid: 's', perms: {'sell': true}));
    expect(server.invoiceFetches, 1);
    await r.resume();
    expect(server.invoiceFetches, 1);
    time = time.add(const Duration(minutes: 11));
    await r.resume();
    expect(server.invoiceFetches, 2);
    await r.stop();
    await r.start(owner);
    expect(r.synced, isFalse, reason: 'nothing heard from the server yet');
    server.emit('pharmacy_invoices', {});
    await until(() => r.synced);
    server.pageCalls.clear();
    await r.resume();
    expect(server.pageCalls, isEmpty);
    await r.stop();
  });

  group('the complete history', () {
    List<Json> many(int n) => [for (var i = 0; i < n; i++) invoice('${1000 + i}', su: 1000 + i)];

    InvoiceRepo repo(LocalDb db, FakeRemote server) => InvoiceRepo(db: db, remote: server, onChanged: () {}, project: 'demo-diwan', pageSize: 100);

    Future<FakeRemote> serverWith(List<Json> docs) async {
      final server = FakeRemote();
      for (final d in docs) {
        server.put('pharmacy_invoices', d['id'] as String, Map.of(d));
      }
      return server;
    }

    test('paged, resumed after an interruption, then only changes from a stored cursor', () async {
      final db = await tempDb();
      final server = await serverWith(many(450));
      server.failAfter['pharmacy_invoices'] = 2;
      var r = repo(db, server);
      await r.start(cashier);
      expect(r.complete, isFalse);
      expect(r.list, hasLength(100), reason: 'the first page shows while the rest is missing');
      expect((await db.raw.query('invoices')), hasLength(200));
      await r.stop();

      server.failAfter.clear();
      server.pageCalls.clear();
      r = repo(db, server);
      await r.start(cashier);
      expect(r.complete, isTrue);
      expect(r.list, hasLength(450));
      expect(server.pageCalls['pharmacy_invoices'], 3, reason: 'from the third page on');
      expect(server.watchedSince['pharmacy_invoices'], 0, reason: 'newest _su 1449, less two minutes');

      // a payment on the oldest invoice, delivered by the listener
      final t = DateTime.utc(2026, 12, 26).millisecondsSinceEpoch;
      server.emit('pharmacy_invoices', {'1000': {...server.col('pharmacy_invoices')['1000']!, 'paid': 9000, '_su': t}});
      await until(() => r.list.any((i) => i['id'] == '1000' && i['paid'] == 9000));
      expect(await db.getMeta('inv_cur'), '$t');
      await r.stop();

      server.pageCalls.clear();
      r = repo(db, server);
      await r.start(cashier);
      expect(r.complete, isTrue);
      expect(server.pageCalls, isEmpty, reason: 'no second download');
      expect(server.watchedSince['pharmacy_invoices'], t - 120000);
      await r.stop();

      // cleared with the cache
      await db.wipe();
      expect(await db.getMeta('inv_full'), isNull);
    });

    test('a full refresh drops what the server no longer has, not unsent work', () async {
      final db = await tempDb();
      final server = await serverWith(many(150));
      final r = InvoiceRepo(db: db, remote: server, onChanged: () {}, project: 'demo-diwan', pageSize: 100, keep: () => (changing: const <String>{}, pending: const {'1001'}));
      await r.start(owner);
      server.col('pharmacy_invoices')
        ..remove('1000')
        ..remove('1001')
        ..remove('1149');
      expect(await r.fullReload(), isTrue);
      final ids = {for (final i in r.list) i['id']};
      expect(ids, isNot(contains('1000')));
      expect(ids, isNot(contains('1149')));
      expect(ids, contains('1001'));
      server.down = true;
      expect(await r.fullReload(), isFalse);
      expect(r.list, hasLength(148));
      await r.stop();
    });

    test('sellers without «الزبائن» keep the old reading', () async {
      final db = await tempDb();
      final server = await serverWith(many(5));
      final r = repo(db, server);
      await r.start(const Role(uid: 's', perms: {'sell': true}));
      expect(server.pageCalls, isEmpty);
      expect(r.list, hasLength(5));
      await r.stop();
    });
  });
}
