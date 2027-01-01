// Adding an item through the app state and the outbox, with a fake server.
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/new_item.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:diwan_next/ui/stock_changes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Tests that wait for the save to give up waiting for the server.
const slow = Timeout(Duration(minutes: 2));
const code = '6291041500220';

Json item({String name = 'Sample New Syrup', List<String> barcodes = const [], int packs = 3}) => {
      'name': name,
      'department': 'Sample',
      'category': 'Sample',
      'price': 4000,
      'pricing': 'manual',
      'barcodes': barcodes,
      'rows': [
        {'e': '2028-05', 'q': packs, 'l': 0, 'pr': 0}
      ],
    };

class Rig {
  Rig(this.app, this.server, this.writer);
  final TestState app;
  final FakeRemote server;
  final FakeWriter writer;
  DateTime time = DateTime.utc(2026, 12, 26, 9);

  int get id => time.millisecondsSinceEpoch;
  Json? product(int n) => server.col('pharmacy_products')['$n'];
  OutboxOp get op => app.outbox.ops.single;
  Future<({int id, bool sent})> add({Json? it, int? n}) => app.saveNewItem(id: n ?? id, item: it ?? item());

  /// The process dies and the app is opened again on the same phone.
  Future<Outbox> reopen() async {
    app.outbox.close();
    final o = Outbox(db: app.db, writer: writer, remote: server, uid: () => ownerUid, now: () => time, onChanged: () {}, retryDelay: const Duration(hours: 1));
    await o.load();
    addTearDown(o.close);
    return o;
  }
}

Future<Rig> setup() async {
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
  app.seed(Role.owner(ownerUid), pub: d.pub, stock: d.stock, cost: d.cost);
  await app.outbox.setSelling(true);
  addTearDown(app.dispose);
  return rig;
}

Matcher refused(String part) => throwsA(isA<Refused>().having((e) => e.message, 'message', contains(part)));

void main() {
  test('one batch: product, stock, a count move and the log; no cost, no dlim', () async {
    final r = await setup();
    final done = await r.add();
    expect([done.sent, done.id], [true, r.id]);
    expect(r.writer.calls, 1);
    expect(r.product(r.id)!['name'], 'Sample New Syrup');
    expect(r.product(r.id)!.containsKey('dlim'), isFalse);
    expect(r.server.col('pharmacy_stock')['${r.id}']!['qty'], 3);
    expect(r.server.col('pharmacy_moves')['n${r.id}']!['kind'], 'count');
    expect(r.server.col('pharmacy_log').keys, ['n${r.id}']);
    expect(r.server.col('pharmacy_cost'), isEmpty);
    expect(r.app.outbox.ops, isEmpty);
  });

  test('an item made from the purchase table: no price yet, marked incomplete', () async {
    final r = await setup();
    await r.add(it: {'name': 'Sample Quick', 'brand': '', 'department': 'Sample', 'category': 'Sample', 'price': 0, 'pricing': 'manual', 'incomplete': true, 'rows': const []});
    final p = r.product(r.id)!;
    expect([p['incomplete'], p['price'], p['brand'], p['inStock']], [true, 0, 'GENERIC', false]);
    expect(r.server.col('pharmacy_stock')['${r.id}']!['qty'], 0);
    // without the mark a price is still asked for
    await expectLater(r.add(it: {...item(), 'price': 0}, n: r.id + 5), refused('اكتب سعر البيع'));
  });

  test('the id is already taken: another one, and the other item is untouched', () async {
    final r = await setup();
    r.server.put('pharmacy_products', '${r.id}', {'id': r.id, 'name': 'From the web'});
    final done = await r.add();
    expect(done.id, r.id + 1);
    expect(r.product(r.id)!['name'], 'From the web');
    expect(r.product(r.id + 1)!['name'], 'Sample New Syrup');
  });

  test('a move of another phone under the id: refused, and a retry takes a new one', () async {
    final r = await setup();
    final other = {'key': 'n${r.id}', 'uid': 'someone', 'ts': '2026-12-26T09:00:00.000Z'};
    // it arrives between the checks and the commit
    r.writer.onCommit = () => r.server.put('pharmacy_moves', 'n${r.id}', other);
    await expectLater(r.add(), refused('لم تُضف'));
    expect([r.op.failed, r.op.error], [true, 'clash']);
    expect(r.product(r.id), isNull);
    r.writer.onCommit = null;
    r.time = r.time.add(const Duration(seconds: 1));
    await r.app.outbox.retry(r.op.seq);
    expect(r.app.outbox.ops, isEmpty);
    expect(r.product(r.id)!['name'], 'Sample New Syrup', reason: 'under the new id');
    expect(r.server.col('pharmacy_moves')['n${r.id - 1000}'], other);
  });

  test('a move that exists is not our arrival unless its user and time are ours', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    expect((await r.add()).sent, isFalse);
    r.server.put('pharmacy_moves', 'n${r.id}', {'uid': ownerUid, 'ts': 'another time'});
    r.writer.mode = Mode.ok;
    await r.app.outbox.pump();
    expect([r.op.failed, r.op.error], [true, 'clash']);
  }, timeout: slow);

  test('our own move found by the check before sending: confirmed, not a clash', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    expect((await r.add()).sent, isFalse);
    final writes = OutboxOp.writesOf(r.op.chunks.first);
    final calls = r.writer.calls;
    // the first attempt lands right after «did it arrive?» was answered no
    r.server.afterRead = (path) {
      if (path != 'pharmacy_moves/n${r.id}') return;
      r.server.afterRead = null;
      r.writer.apply(writes);
    };
    r.writer.mode = Mode.ok;
    await r.app.outbox.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(r.writer.calls, calls, reason: 'not sent again');
    expect(r.server.col('pharmacy_products').values.where((p) => p['name'] == 'Sample New Syrup'), hasLength(1));
  }, timeout: slow);

  test('a barcode of a waiting new item cannot be attached to another', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    await r.add(it: item(barcodes: [code]));
    r.writer.mode = Mode.ok;
    await expectLater(r.app.saveStock(pid: 99, type: 'edit', body: {'edit': {'barcode': code}}), refused('الباركود'));
    expect(r.app.outbox.ops, hasLength(1));
  }, timeout: slow);

  test('with no connection the item waits on the phone, then goes up once', () async {
    final r = await setup();
    r.server.down = true;
    r.writer.mode = Mode.offline;
    final done = await r.add();
    expect([done.sent, done.id], [false, r.id]);
    // shown at once, before it goes up
    r.app.refresh();
    expect(r.app.product('${r.id}')!['name'], 'Sample New Syrup');
    expect(r.app.outbox.ops, hasLength(1));
    r.server.down = false;
    r.writer.mode = Mode.ok;
    await r.app.outbox.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(r.product(r.id)!['name'], 'Sample New Syrup');
    expect(r.server.col('pharmacy_stock')['${r.id}']!['qty'], 3);
  }, timeout: slow);

  test('the background run sends what waits, and says when nothing is left', () async {
    final r = await setup();
    r.server.down = true;
    r.writer.mode = Mode.offline;
    await r.add();
    expect(r.app.waitingUploads, 1);
    const quick = Duration(milliseconds: 100);
    expect(await r.app.uploadNow(limit: const Duration(milliseconds: 400), step: quick), isFalse);
    r.server.down = false;
    r.writer.mode = Mode.ok;
    expect(await r.app.uploadNow(limit: const Duration(seconds: 10), step: quick), isTrue);
    expect(r.app.waitingUploads, 0);
    expect(r.product(r.id)!['name'], 'Sample New Syrup');
  }, timeout: slow);

  test('a refused id check is not reported as no internet', () async {
    final r = await setup();
    r.server.denied.add('pharmacy_stock');
    await expectLater(r.add(), throwsA(isA<Refused>().having((e) => e.message, 'message', allOf(contains('صلاحية'), isNot(contains('إنترنت'))))));
    expect([r.app.outbox.ops.length, r.writer.calls], [0, 0]);
    r.server.denied.clear();
    r.server.down = true;
    // no connection is not a refusal: the item waits
    expect((await r.add()).sent, isFalse);
  });

  test('the answer is lost and the app restarts: one item', () async {
    final r = await setup();
    r.writer.mode = Mode.hangAfterApply;
    expect((await r.add()).sent, isFalse);
    expect(r.product(r.id), isNotNull);
    r.writer.mode = Mode.ok;
    final again = await r.reopen();
    await again.pump();
    expect(again.ops, isEmpty);
    expect(r.writer.calls, 1, reason: 'not sent twice');
    expect(r.server.col('pharmacy_moves'), hasLength(1));
  }, timeout: slow);

  test('a waiting item is in the catalogue at once, and a second save is refused', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    final before = r.app.products.length;
    await r.add(it: item(barcodes: [code]));
    r.app.refresh();
    expect(r.app.products, hasLength(before + 1));
    expect(r.app.product('${r.id}'), isNotNull);
    expect(r.op.isNew && r.op.isStock && !r.op.failed, isTrue);
    await expectLater(r.add(), refused('لم تُرسل'));
    // nor its barcode from another form
    await expectLater(r.add(it: item(name: 'Other', barcodes: [code]), n: r.id + 5), refused('الباركود'));
    expect(r.app.outbox.ops, hasLength(1));
  }, timeout: slow);

  test('the barcode of another item, archived too, is refused', () async {
    final r = await setup();
    r.app.engine.pub['99'] = {...r.app.engine.pub['99']!, 'barcode': code, 'arch': true};
    r.app.refresh();
    await expectLater(r.add(it: item(barcodes: [code])), refused('مسجَّل على مادة أخرى'));
    expect(r.writer.calls, 0);
  });

  test('the barcode is taken between saving and sending: not added', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    await r.add(it: item(barcodes: [code]));
    r.app.engine.pub['99'] = {...r.app.engine.pub['99']!, 'barcode': code};
    r.writer.mode = Mode.ok;
    await r.app.outbox.pump();
    expect([r.op.failed, r.op.error], [true, 'barcode']);
    expect(r.product(r.id), isNull);
  }, timeout: slow);

  test('given up: nothing is created', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    await r.add();
    expect(await r.app.outbox.discard(r.op.seq, user: ownerUid, owner: true), DiscardState.none);
    r.writer.mode = Mode.ok;
    await r.app.outbox.pump();
    expect(r.app.outbox.ops, isEmpty);
    expect(r.product(r.id), isNull);
    expect(r.server.col('pharmacy_moves'), isEmpty);
  }, timeout: slow);

  test('after a day it is sent only when asked', () async {
    final r = await setup();
    r.writer.mode = Mode.offline;
    await r.add();
    r.writer.mode = Mode.ok;
    final n = r.id;
    r.time = r.time.add(const Duration(hours: 25));
    await r.app.outbox.pump();
    expect(r.product(n), isNull);
    await r.app.outbox.retry(r.op.seq);
    expect(r.product(n), isNotNull);
    expect(r.app.outbox.ops, isEmpty);
  }, timeout: slow);

  test('refused by the server: kept as a problem, nothing created', () async {
    final r = await setup();
    r.writer.mode = Mode.deny;
    await expectLater(r.add(), refused('لم تُضف'));
    expect([r.op.failed, r.op.error], [true, 'permission-denied']);
    expect(r.product(r.id), isNull);
  });

  test('the switch off: nothing is stored or written', () async {
    final r = await setup();
    await r.app.outbox.setSelling(false);
    await expectLater(r.add(), refused('لا تملك صلاحية'));
    expect([r.app.outbox.ops.length, r.writer.calls], [0, 0]);
  });

  test('departments and their categories, as the web lists them', () {
    final s = {
      'departments': ['A', 'B', 'Old', 'OldUsed'],
      'subCategories': ['a1', 'b1', 'free', 'old'],
      'deptSubs': {'A': ['a1', 'gone'], 'B': ['b1']},
      'taxLegacy': {'d': ['Old', 'OldUsed'], 'c': ['old']},
    };
    expect(deptList(s, [{'department': 'OldUsed'}]), ['A', 'B', 'OldUsed']);
    expect(subsFor(s, 'A'), ['a1', 'free']);
    expect(subsFor(s, 'OldUsed'), ['free', 'old']);
  });

  test('the part size from the package, as partSizeCalc', () {
    expect(partSizeCalc('30', 3), '10');
    expect(partSizeCalc('Strip ١٠', 2), '5');
    for (final m in ['500mg', '2 x 10', '30/2', '10 ml', '25', '', 'none']) {
      expect(partSizeCalc(m, 2), '', reason: m);
    }
  });

  test('a similar name is found, a different one is not', () {
    final items = [{'name': 'Panadol Extra 500mg'}, {'name': 'Brufen 400mg'}];
    expect(similarNames('panadol extra', items), [items[0]]);
    expect(similarNames('Brufen 400 mq', items), [items[1]]);
    expect(similarNames('Ventolin', items), isEmpty);
  });

  test('what may not be saved', () {
    Json intent(Json it) => {'pid': 5, 'item': it};
    for (final bad in [
      {...item(), 'name': ' '},
      {...item(), 'price': 0},
      {...item(), 'category': ''},
      {...item(), 'pricing': 'percent'},
      {...item(), 'subCount': 3},
    ]) {
      expect(() => buildNewItem(intent(bad)), throwsA(anything), reason: '$bad');
    }
    expect(() => checkWritePath(newItemMove(5)), returnsNormally);
  });
}
