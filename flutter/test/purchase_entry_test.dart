// Saving a new list: once, online, by the manager, never again by itself; what
// a lost answer leaves; the draft.
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/purchase_entry.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/sale/writes.dart' show Actor;
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:flutter_test/flutter_test.dart';


import 'support.dart';

final _owner = Role.owner(ownerUid);

void main() {
  late LocalDb db;
  late FakeRemote server;
  late FakeWriter writer;
  late Outbox box;
  var now = DateTime(2026, 12, 26, 9);

  Outbox build() => Outbox(db: db, writer: writer, remote: server, uid: () => ownerUid, onChanged: () {}, now: () => now);

  final draft = <String, dynamic>{'uid': 'utest01', 'supplier': 'S', 'no': '9', 'date': '2026-12-26', 'items': [{'pid': 1, 'qty': '4', 'cost': '1000'}]};

  Future<bool> save([Json? d]) {
    final x = d ?? draft;
    return box.purchase(
      by: _owner,
      listId: purchaseId(x),
      no: str(x['no']),
      move: purchaseMove(x),
      items: {1},
      reads: entryReads(x, supplierId: 's1790000000000'),
      refresh: entryItemPaths(x),
      plan: (docs) => buildPurchase(draft: x, docs: docs, keepOrReplace: const {}, seq: 1, supplierId: 's1790000000000', createdTs: '2026-12-26T09:00:00.000Z', mt: 1, actor: Actor(uid: ownerUid, owner: true, name: 'المدير', email: ''), dispName: (p) => str(p['name'])),
    );
  }

  int qty() => intOf(server.col('pharmacy_stock')['1']!['qty']);

  setUp(() async {
    db = await tempDb();
    server = FakeRemote();
    server.put('pharmacy_products', '1', {'id': 1, 'name': 'A', 'price': 2000, 'pricing': 'manual', 'inStock': true});
    server.put('pharmacy_stock', '1', {'id': 1, 'qty': 3, 'counted': true});
    writer = FakeWriter(server);
    now = DateTime(2026, 12, 26, 9);
    box = build();
    await box.load();
    await box.setSelling(true);
  });
  tearDown(() => db.close());

  test('saved once: the list, the stock, the move; the same draft again adds nothing', () async {
    expect(await save(), isTrue);
    expect(qty(), 7);
    expect(server.col('pharmacy_purchases').keys, ['puutest01']);
    expect(server.col('pharmacy_suppliers').keys, ['s1790000000000']);
    expect(server.col('pharmacy_moves').keys, ['pu:puutest01:utest01']);
    expect(box.ops, isEmpty);
    await expectLater(save(), throwsA(isA<EntryExists>()));
    expect((qty(), writer.purchased, box.ops.length), (7, 1, 0));
  });

  test('the statement, the entry month and a return amount are kept as the web keeps them', () async {
    // puSave0: returnAmt is a number, paid at most the net, cash pays the net
    expect(await save({...draft, 'uid': 'uretrn1', 'stmt': true, 'useEntry': true, 'returnAmt': '1500', 'paid': '1000'}), isTrue);
    final r = server.col('pharmacy_purchases')['puuretrn1']!;
    expect([r['stmt'], r['useEntry'], r['returnAmt'], r['paid']], [true, true, 1500.0, 1000.0]);
    // the helper names a new supplier each time
    server.col('pharmacy_suppliers').clear();
    expect(await save({...draft, 'uid': 'ucashh1', 'no': '10', 'cash': true, 'returnAmt': '500'}), isTrue);
    expect(server.col('pharmacy_purchases')['puucashh1']!['paid'], 3500.0);
    expect(server.col('pharmacy_purchases')['puucashh1']!['returnAmt'], 500.0);
    // more returned than bought: refused, nothing written
    server.col('pharmacy_suppliers').clear();
    await expectLater(() => save({...draft, 'uid': 'ubadxx1', 'no': '11', 'returnAmt': '5000'}), throwsA(isA<EntryBlocked>()));
    expect(server.col('pharmacy_purchases').keys, ['puuretrn1', 'puucashh1']);
    // paid beyond the net: kept at the net, as the web's Math.min
    server.col('pharmacy_suppliers').clear();
    expect(await save({...draft, 'uid': 'ubadxx2', 'no': '12', 'returnAmt': '1000', 'paid': '3500'}), isTrue);
    expect(server.col('pharmacy_purchases')['puubadxx2']!['paid'], 3000.0);
  });

  test('a negative cost or a count that is not whole is refused, naming the item', () async {
    for (final (field, value) in const [('cost', '-5'), ('cost', 'abc'), ('qty', '2.5'), ('qty', '-1'), ('bonus', '1.5'), ('bonus', '-2')]) {
      final bad = <String, dynamic>{...draft, 'items': [{'pid': 1, 'qty': '4', 'cost': '1000', field: value}]};
      expect(entryProblem(bad, (_) => 'A'), endsWith(': A'), reason: '$field $value');
      await expectLater(save(bad), throwsA(isA<EntryBlocked>().having((e) => e.message, 'message', endsWith(': A'))), reason: '$field $value');
    }
    final extra = <String, dynamic>{...draft, 'items': [{'pid': 1, 'q0': '4', 'cost': '1000', 'xb': [{'q': '1.5', 'expiry': '', 'batch': ''}]}]};
    await expectLater(save(extra), throwsA(isA<EntryBlocked>().having((e) => e.message, 'message', contains('الدفعة الإضافية'))));
    expect((qty(), server.col('pharmacy_purchases').length, box.ops.length), (3, 0, 0));
    expect(entryProblem(draft, (_) => 'A'), isNull);
  });

  test('switch off or refused: nothing written, nothing kept', () async {
    await box.setSelling(false);
    await expectLater(save(), throwsA(isA<SellingDisabled>()));
    expect(writer.calls, 0);
    await box.setSelling(true);
    writer.mode = Mode.deny;
    await expectLater(save(), throwsA(anything));
    expect((qty(), box.ops.length), (3, 0));
  });

  test('a lost answer: items blocked, found by the move, not sent again', () async {
    writer.mode = Mode.lost;
    expect(await save(), isFalse);
    expect(box.ops.single.isPurchase, isTrue);
    expect(box.hasOpForItem(1), isTrue);
    await expectLater(save(), throwsStateError);
    box = build();
    await box.load();
    await box.pump();
    expect(box.ops, isEmpty);
    expect((qty(), writer.calls), (7, 1));
  });

  test('a lost answer and nothing arrived: said after a few minutes, never resent', () async {
    writer.mode = Mode.offline;
    expect(await save(), isFalse);
    await box.pump();
    expect(box.ops.single.failed, isFalse);
    now = now.add(const Duration(minutes: 5));
    await box.pump();
    expect((box.ops.single.failed, box.ops.single.error), (true, 'lost'));
    expect(box.hasOpForItem(1), isFalse);
    await box.retry(box.ops.single.seq);
    expect((qty(), writer.calls), (3, 1));
    // the same draft can then be saved, once
    writer.mode = Mode.ok;
    expect(await save(), isTrue);
    expect(qty(), 7);
  });

  // as the app queues it: the plan is made again at the time of sending
  Future<bool> queue(Json x) {
    final actor = Actor(uid: ownerUid, owner: true, name: 'المدير', email: '');
    EditPlan plan(Json d) => (docs) => buildPurchase(draft: d, docs: docs, keepOrReplace: const {}, seq: 1, supplierId: null, createdTs: '2026-12-26T09:00:00.000Z', mt: 1, actor: actor, dispName: (p) => str(p['name']));
    box.purchasePlan = (intent) async {
      final d = (intent['draft'] as Map).cast<String, dynamic>();
      return (reads: entryReads(d), plan: plan(d));
    };
    return box.purchase(by: _owner, listId: purchaseId(x), no: str(x['no']), move: purchaseMove(x), items: {1}, reads: entryReads(x), refresh: entryItemPaths(x), intent: {'draft': x}, plan: plan(x));
  }

  test('with no connection two lists wait on the phone, then go up in order, once each', () async {
    writer.mode = Mode.offline;
    int shown() => intOf(box.overlay(server.col('pharmacy_stock'), 'pharmacy_stock')['1']!['qty']);
    box.shownDoc = (path) {
      final x = path.split('/');
      return x[0] == 'pharmacy_stock' ? box.overlay(server.col(x[0]), x[0])[x[1]] : server.col(x[0])[x[1]];
    };
    expect(await queue(draft), isFalse);
    expect(shown(), 7);
    expect(await queue({...draft, 'uid': 'utest02', 'no': '10'}), isFalse);
    // both are in the stock the screens show, before either goes up
    expect(shown(), 11);
    now = now.add(const Duration(days: 2));
    await box.pump();
    expect([for (final o in box.ops) o.failed], [false, false]);
    expect(qty(), 3);
    // the app was closed in between
    final plans = box.purchasePlan;
    box = build();
    box.purchasePlan = plans;
    await box.load();
    writer.mode = Mode.ok;
    await box.pump();
    expect(box.ops, isEmpty);
    expect(qty(), 11);
    expect(shown(), 11);
    expect(server.col('pharmacy_purchases').keys, ['puutest01', 'puutest02']);
    await box.pump();
    expect(qty(), 11);
  });

  test('a queued list the server refuses stays with what was typed in it', () async {
    writer.mode = Mode.offline;
    expect(await queue(draft), isFalse);
    writer.mode = Mode.deny;
    await box.pump();
    expect((box.ops.single.failed, qty()), (true, 3));
    expect((box.ops.single.data['intent'] as Map)['draft'], draft);
  });

  test('the writer refuses anything but a new list of the manager', () {
    Map<String, dynamic> w(String m, String path, Map data) => {'m': m, 'path': path, 'data': data};
    final list = w('set', 'pharmacy_purchases/puabcdef1', {'id': 'puabcdef1'});
    const reads = ['pharmacy_purchases/puabcdef1'];
    checkPurchaseWrites(_owner, reads, [list]);
    for (final bad in [
      [w('set', 'pharmacy_invoices/x', {})],
      [w('set', 'pharmacy_ledger/x', {})],
      [w('update', 'pharmacy_purchases/puabcdef1', {'paid': 1})],
      [w('set', 'pharmacy_products/1', {'price': 1})],
      [w('update', 'pharmacy_products/1', {'name': 'x'})],
      [w('setMerge', 'pharmacy_stock/1', {'id': 1, 'loose': 1})],
      [w('setMerge', 'pharmacy_cost/_meta', {'id': '_meta'})],
      [w('set', 'pharmacy_suppliers/s1790000000000', {'id': 's1790000000000'})],
    ]) {
      expect(() => checkPurchaseWrites(_owner, reads, [list, ...bad]), throwsArgumentError, reason: '${bad.single['path']}');
    }
    expect(() => checkPurchaseWrites(_owner, const [], [list]), throwsArgumentError);
    expect(() => checkPurchaseWrites(_owner, reads, []), throwsArgumentError);
    expect(() => checkPurchaseWrites(const Role(uid: 'b1', perms: {'purchases': true}), reads, [list]), throwsArgumentError);
    // a list all of bonus, and a gift list: of the bonus record only, no number, nothing paid
    checkPurchaseWrites(_owner, reads, [w('set', 'pharmacy_purchases/puabcdef1', {'id': 'puabcdef1', 'bonusOnly': true, 'autoBonus': true})]);
    checkPurchaseWrites(_owner, reads, [w('set', 'pharmacy_purchases/puabcdef1', {'id': 'puabcdef1', 'gift': true, 'bonusOnly': true, 'paid': 0})]);
    for (final bad in [
      {'id': 'puabcdef1', 'gift': true},
      {'id': 'puabcdef1', 'gift': true, 'bonusOnly': true, 'seq': 3},
      {'id': 'puabcdef1', 'gift': true, 'bonusOnly': true, 'paid': 500},
      {'id': 'puabcdef1', 'gift': false, 'bonusOnly': true},
    ]) {
      expect(() => checkPurchaseWrites(_owner, reads, [w('set', 'pharmacy_purchases/puabcdef1', bad)]), throwsArgumentError, reason: '$bad');
    }
  });
}
