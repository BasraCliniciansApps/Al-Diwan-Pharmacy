// The outbox with a fake server: whatever crashes or is refused, a sale reaches
// the server once or not at all, and nothing is written while the switch is off.
import 'dart:async';

import 'package:diwan_next/core/display.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/sale/bill.dart';
import 'package:diwan_next/core/sale/cart.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/core/stock.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

class Rig {
  Rig(this.db, this.server) : writer = FakeWriter(server);
  final LocalDb db;
  final FakeRemote server;
  final FakeWriter writer;
  DateTime time = DateTime.utc(2026, 12, 26, 9);
  String? user = 'u1';
  final confirmed = <String, Json?>{};
  late Outbox outbox;
  Duration retryDelay = const Duration(hours: 1);

  Future<Outbox> open() async {
    outbox = Outbox(
      db: db,
      writer: writer,
      remote: server,
      uid: () => user,
      now: () => time,
      onChanged: () {},
      onConfirmed: (d) async => confirmed.addAll(d),
      retryDelay: retryDelay,
    );
    await outbox.load();
    return outbox;
  }

  /// The process dies and the app is opened again.
  Future<Outbox> restart() {
    outbox.close();
    return open();
  }

  int qty(int id) => intOf(server.col('pharmacy_stock')['$id']!['qty']);

  Future<OutboxOp> cancel(OutboxOp sale) => outbox.enqueueCancel(
        user: user!,
        invId: sale.inv,
        before: sale.invoice,
        build: () => buildCancel(
          invoice: sale.invoice,
          product: (id) => mergeProduct(server.col('pharmacy_products')['$id']!, server.col('pharmacy_stock')['$id'], null),
          actor: Actor(uid: user!, owner: true, name: 'المدير', email: 'sample@demo.invalid'),
          rawStock: (id) => server.col('pharmacy_stock')['$id'],
          now: time,
        ),
      );

  Future<OutboxOp> sell(List<int> ids, {int n = 1}) => outbox.enqueueSale(
        user: user!,
        userCode: '1',
        build: (invId, no) {
          Json? product(int id) {
            final pub = server.col('pharmacy_products')['$id'];
            return pub == null ? null : mergeProduct(pub, outbox.overlay(server.col('pharmacy_stock'), 'pharmacy_stock')['$id'], null);
          }

          final bill = Bill();
          final env = SaleEnv(product: product, today: time, dispName: (p, part) => Forms().dispName(p, part: part), owner: true);
          final cart = Cart(bill, env);
          for (final id in ids) {
            cart.add(id, 'pack', n);
          }
          return buildSale(bill: bill, env: env, actor: Actor(uid: user!, owner: true, name: 'المدير', email: 'sample@demo.invalid'), rawStock: (id) => server.col('pharmacy_stock')['$id'], invId: invId, no: no, now: time);
        },
      );
}

Future<Rig> rig({bool selling = true, int products = 20}) async {
  final server = FakeRemote();
  for (var i = 1; i <= products; i++) {
    server.put('pharmacy_products', '$i', {'id': i, 'name': 'Sample $i', 'price': 1000});
    server.put('pharmacy_stock', '$i', {'id': i, 'qty': 10, 'counted': true});
  }
  final r = Rig(await tempDb(), server);
  await r.open();
  if (selling) await r.outbox.setSelling(true);
  addTearDown(() => r.outbox.close());
  return r;
}

/// Waits for background work of the pump.
Future<void> until(bool Function() ok) async {
  for (var i = 0; i < 500 && !ok(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(ok(), isTrue);
}

void main() {
  test('the switch is off by default: nothing is stored, no number is used', () async {
    final r = await rig(selling: false);
    expect(r.outbox.sellingEnabled, isFalse);
    await expectLater(r.sell([1]), throwsA(isA<SellingDisabled>()));
    await expectLater(r.outbox.enqueueCancel(user: 'u1', invId: 'x', build: () => SaleDocs({'no': 'n'}, [])), throwsA(isA<SellingDisabled>()));
    await r.outbox.pump();
    expect(r.writer.calls, 0);
    expect(await r.db.raw.query('outbox'), isEmpty);
    expect(await r.db.raw.query('invoices'), isEmpty);
    expect((await r.db.raw.query('device')).where((e) => '${e['key']}'.startsWith('seq:')), isEmpty);
    await r.outbox.setSelling(true);
    final op = await r.sell([1]);
    expect(op.no, endsWith('-0001'));
  });

  test('a sale is confirmed, numbered in sequence and leaves nothing behind', () async {
    final r = await rig();
    final a = await r.sell([1], n: 2);
    await r.outbox.settle(a, const Duration(seconds: 5));
    final b = await r.sell([1]);
    await r.outbox.settle(b, const Duration(seconds: 5));
    expect(a.no, matches(r'^INV-1[A-HJ-NP-Z2-9]{3}-0001$'));
    expect(b.no, a.no.replaceFirst('0001', '0002'));
    expect(r.qty(1), 7);
    expect(r.outbox.ops, isEmpty);
    expect(r.server.col('pharmacy_invoices').length, 2);
    expect(r.server.col('pharmacy_moves').keys, contains('${a.inv}:sale'));
    expect(r.confirmed.keys, contains('pharmacy_stock/1'));
  });

  test('crash after storing, before sending: sent once after the restart', () async {
    final r = await rig();
    await r.sell([1]);
    await r.restart();
    await r.outbox.pump();
    expect(r.writer.calls, 1);
    expect(r.qty(1), 9);
    expect(r.outbox.ops, isEmpty);
  });

  test('crash after the server applied it, before the answer: not sent again', () async {
    final r = await rig();
    r.writer.mode = Mode.hangAfterApply;
    await r.sell([1]);
    unawaited(r.outbox.pump());
    await until(() => r.qty(1) == 9);
    r.writer.mode = Mode.ok;
    await r.restart();
    expect(r.outbox.heldPaths, contains('pharmacy_stock/1'));
    await r.outbox.pump();
    expect(r.writer.calls, 1);
    expect(r.qty(1), 9);
    expect(r.outbox.ops, isEmpty);
    expect(r.outbox.heldPaths, isEmpty);
  });

  test('a commit still outstanding is never sent a second time', () async {
    final r = await rig();
    r.writer.mode = Mode.hang;
    final op = await r.sell([1]);
    await r.outbox.settle(op, const Duration(milliseconds: 100));
    await until(() => r.writer.calls == 1);
    r.outbox.userChanged();
    unawaited(r.outbox.pump());
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(r.writer.calls, 1);
  });

  test('16 products: two chunks, a failure in between repeats only the second', () async {
    final r = await rig();
    r.writer.script.addAll([Mode.ok, Mode.offline]);
    final op = await r.sell([for (var i = 1; i <= 16; i++) i]);
    expect(op.chunks.length, 2);
    await r.outbox.pump();
    expect(r.outbox.ops.single.done, {0});
    expect(r.qty(1), 9);
    expect(r.qty(16), 10);
    // the unsent chunk is still counted on the phone
    expect(intOf(r.outbox.overlay(r.server.col('pharmacy_stock'), 'pharmacy_stock')['16']!['qty']), 9);
    expect(intOf(r.outbox.overlay(r.server.col('pharmacy_stock'), 'pharmacy_stock')['1']!['qty']), 9);
    await r.restart();
    await r.outbox.pump();
    expect(r.writer.calls, 3);
    expect([for (var i = 1; i <= 16; i++) r.qty(i)], everyElement(9));
    expect(r.outbox.ops, isEmpty);
    expect(r.server.col('pharmacy_moves').keys.toList()..sort(), ['${op.inv}:sale#0', '${op.inv}:sale#1']);
  });

  test('offline: stays pending, counted in the stock, sent later', () async {
    final r = await rig();
    r.writer.mode = Mode.offline;
    final op = await r.sell([1], n: 3);
    await r.outbox.pump();
    expect(r.outbox.ops.single.state, 'pending');
    expect(r.qty(1), 10);
    expect(intOf(r.outbox.overlay(r.server.col('pharmacy_stock'), 'pharmacy_stock')['1']!['qty']), 7);
    r.writer.mode = Mode.ok;
    await r.outbox.pump();
    expect(r.qty(1), 7);
    expect(r.outbox.hasOpFor(op.inv), isFalse);
  });

  test('refused while the move exists: it had arrived', () async {
    final r = await rig();
    final op = await r.sell([1]);
    r.writer.apply(OutboxOp.writesOf(op.chunks.first));
    await r.outbox.pump();
    expect(r.outbox.ops, isEmpty);
    expect(r.qty(1), 9);
  });

  test('refused without a move: kept as failed, nothing changed; retry or resolve', () async {
    final r = await rig();
    r.writer.mode = Mode.deny;
    final op = await r.sell([1]);
    await r.outbox.pump();
    expect(r.outbox.ops.single.failed, isTrue);
    expect(r.outbox.ops.single.error, 'permission-denied');
    expect(r.qty(1), 10);
    expect(r.outbox.heldPaths, isEmpty);
    // a failed operation is not repeated by itself
    await r.outbox.pump();
    await r.restart();
    await r.outbox.pump();
    expect(r.writer.calls, 1);
    // a later sale of another invoice still goes
    r.writer.mode = Mode.ok;
    await r.sell([2]);
    await r.outbox.pump();
    expect(r.qty(2), 9);
    await r.outbox.retry(op.seq);
    expect(r.qty(1), 9);
    expect(r.outbox.ops, isEmpty);

    r.writer.mode = Mode.deny;
    final other = await r.sell([3]);
    await r.outbox.pump();
    expect(await r.outbox.discard(other.seq, user: 'u1', owner: true), DiscardState.none);
    expect(r.outbox.ops, isEmpty);
    expect((await r.db.raw.query('invoices', where: 'id = ?', whereArgs: [other.inv])), isEmpty);
    expect(r.qty(3), 10);
  });

  test('a cancel waits until the sale of its invoice was sent', () async {
    final r = await rig();
    r.writer.mode = Mode.offline;
    final op = await r.sell([1]);
    await expectLater(r.outbox.enqueueCancel(user: 'u1', invId: op.inv, build: () => SaleDocs({'no': 'n'}, [])), throwsStateError);
  });

  // FirestoreSource refuses a read that has a write of this phone on top.
  test('a cancel is not confirmed from a stock count with a pending sale on it', () async {
    final r = await rig();
    final sale = await r.sell([1], n: 2);
    await r.outbox.pump();
    expect((r.outbox.pendingCount, r.qty(1)), (0, 8));
    r.confirmed.clear();
    r.server.pending.add('pharmacy_stock/1'); // another sale of product 1 waits
    await r.cancel(sale);
    for (var i = 0; i < 3; i++) {
      await r.outbox.pump();
      expect((r.outbox.pendingCount, r.outbox.ops.single.failed, r.writer.calls), (1, false, 2));
      expect(r.confirmed, isEmpty, reason: 'nothing was taken into the cache');
    }
    r.server.pending.clear();
    await r.outbox.pump();
    expect((r.outbox.pendingCount, r.writer.calls, r.qty(1)), (0, 2, 10));
    expect(intOf(r.confirmed['pharmacy_stock/1']!['qty']), 10);
  });

  test('a move that is only pending proves nothing: neither sent again nor done', () async {
    final r = await rig();
    r.writer.script.add(Mode.hangAfterApply);
    final op = await r.sell([1]);
    unawaited(r.outbox.pump());
    await until(() => r.writer.calls == 1 && r.qty(1) == 9);
    await r.restart();
    r.server.pending.add(op.chunks.single['move'] as String);
    await r.outbox.pump();
    expect((r.outbox.pendingCount, r.outbox.ops.single.failed, r.writer.calls, r.confirmed.length), (1, false, 1, 0));
    r.server.pending.clear();
    await r.outbox.pump();
    expect((r.outbox.pendingCount, r.writer.calls, r.qty(1)), (0, 1, 9));
  });

  test('a read refused as pending is retried by itself, also for a refused sale', () async {
    final r = await rig();
    r.retryDelay = const Duration(milliseconds: 50);
    await r.restart();
    r.server.pending.add('pharmacy_stock/1');
    await r.sell([1]);
    await r.outbox.pump();
    expect(r.outbox.pendingCount, 1);
    r.server.pending.clear();
    await until(() => r.outbox.pendingCount == 0); // no pump from outside
    // refused: nothing is left to send, only the re-read is owed
    r.confirmed.clear();
    r.writer.mode = Mode.deny;
    r.server.pending.add('pharmacy_stock/2');
    await r.sell([2]);
    await r.outbox.pump();
    expect(r.outbox.ops.single.failed, isTrue);
    expect(r.confirmed, isEmpty);
    r.server.pending.clear();
    await until(() => r.confirmed.containsKey('pharmacy_stock/2'));
  });

  // Sent again much later: batches, dates and counts are worked out anew.
  Map<String, dynamic> batches(Map<String, int> packs) => {
        for (final e in packs.entries) btKey(e.key, 0): {'q': e.value, 'l': 0}
      };
  void stockNow(Rig r, int id, Map<String, int> packs) => r.server.put('pharmacy_stock', '$id', {'id': id, 'qty': packs.values.fold(0, (a, b) => a + b), 'counted': true, 'bt': batches(packs), 'expiryDates': [...packs.keys], 'expiryDate': packs.keys.first});
  int inBatch(Rig r, int id, String exp) => intOf(((r.server.col('pharmacy_stock')['$id']!['bt'] as Map)[btKey(exp, 0)] as Map?)?['q']);
  Map<String, dynamic> move(Rig r, String path) => r.server.col('pharmacy_moves')[path.split('/')[1]]!;
  Map firstLine(Rig r, String path) => (move(r, path)['lines'] as List).first as Map;

  test('retrying a refused sale uses the stock of now: same number and move, taken once', () async {
    final r = await rig();
    stockNow(r, 1, {'2027-01': 10});
    r.writer.mode = Mode.deny;
    final op = await r.sell([1], n: 2);
    await r.outbox.pump();
    expect(r.outbox.ops.single.failed, isTrue);
    // meanwhile another device received a new batch and sold from the old one
    stockNow(r, 1, {'2027-01': 6, '2027-09': 4});
    r.writer.mode = Mode.ok;
    await r.outbox.retry(op.seq);
    expect(r.outbox.pendingCount, 0);
    expect((r.qty(1), inBatch(r, 1, '2027-01'), inBatch(r, 1, '2027-09')), (8, 4, 4));
    final path = op.chunks.single['move'] as String;
    expect((firstLine(r, path)['q'], firstLine(r, path)['dq'], firstLine(r, path)['systemQtyAtCount']), (8, -2, 10));
    expect((move(r, path)['no'], r.server.col('pharmacy_invoices')[op.inv]!['no']), (op.no, op.no));
    final log = r.server.col('pharmacy_log')['${op.inv}_1']!;
    expect(((log['changes'] as List).single as Map)['from'], '10');
    expect(((log['changes'] as List).single as Map)['to'], '8');
    expect(r.writer.calls, 2);
  });

  test('an operation older than a day is rebuilt, and waits while the server cannot be read', () async {
    final r = await rig();
    stockNow(r, 1, {'2027-01': 10});
    r.writer.mode = Mode.offline;
    final op = await r.sell([1]);
    await r.outbox.pump();
    r.time = r.time.add(const Duration(hours: 25));
    stockNow(r, 1, {'2027-01': 3, '2027-09': 4});
    r.writer.mode = Mode.ok;
    r.server.down = true;
    final before = r.writer.calls;
    await r.outbox.retry(op.seq);
    expect((r.writer.calls, r.outbox.pendingCount), (before, 1));
    r.server.down = false;
    await r.outbox.pump();
    expect(r.outbox.pendingCount, 0);
    expect((r.qty(1), inBatch(r, 1, '2027-01'), inBatch(r, 1, '2027-09')), (6, 2, 4));
  });

  test('two chunks, the second refused: only the second is rebuilt on retry', () async {
    final r = await rig();
    for (var i = 1; i <= 16; i++) {
      stockNow(r, i, {'2027-01': 10});
    }
    r.writer.script.addAll([Mode.ok, Mode.deny]);
    final op = await r.sell([for (var i = 1; i <= 16; i++) i]);
    await r.outbox.pump();
    expect(r.outbox.ops.single.failed, isTrue);
    expect(r.outbox.ops.single.done, {0});
    final first = op.chunks[0]['move'] as String, second = op.chunks[1]['move'] as String;
    final firstMove = '${move(r, first)}';
    final last = intOf(((OutboxOp.writesOf(op.chunks[1]).firstWhere((w) => w['path'] == second)['data'] as Map)['lines'] as List).single['p']);
    final other = last == 1 ? 2 : 1; // a product of the first chunk
    stockNow(r, last, {'2027-01': 4, '2027-09': 5});
    await r.outbox.retry(op.seq);
    expect(r.outbox.pendingCount, 0);
    expect(r.writer.calls, 3);
    expect((r.qty(last), inBatch(r, last, '2027-01'), inBatch(r, last, '2027-09')), (8, 3, 5));
    expect(r.qty(other), 9, reason: 'the first chunk is not applied again');
    expect('${move(r, first)}', firstMove);
    expect((second.endsWith('#1'), firstLine(r, second)['q'], move(r, second)['no']), (true, 8, op.no));
  });

  test('retrying a refused cancel restores onto the stock of now', () async {
    final r = await rig();
    stockNow(r, 1, {'2027-01': 10});
    final sale = await r.sell([1], n: 2);
    await r.outbox.pump();
    r.writer.mode = Mode.deny;
    final cancel = await r.cancel(sale);
    await r.outbox.pump();
    expect(r.outbox.ops.single.failed, isTrue);
    stockNow(r, 1, {'2027-01': 1, '2027-09': 4});
    r.writer.mode = Mode.ok;
    await r.outbox.retry(cancel.seq);
    expect(r.outbox.pendingCount, 0);
    expect((r.qty(1), inBatch(r, 1, '2027-01'), inBatch(r, 1, '2027-09')), (7, 3, 4));
    expect(r.server.col('pharmacy_invoices')[sale.inv]!['cancelled'], isTrue);
    expect(firstLine(r, cancel.chunks.single['move'] as String)['q'], 7);
  });

  test('a product gone from the stock: the retried sale stays refused, nothing sent', () async {
    final r = await rig();
    r.writer.mode = Mode.deny;
    final op = await r.sell([1]);
    await r.outbox.pump();
    r.server.col('pharmacy_stock').remove('1');
    r.writer.mode = Mode.ok;
    await r.outbox.retry(op.seq);
    expect((r.outbox.ops.single.failed, r.outbox.ops.single.error, r.writer.calls), (true, 'not-found', 1));
    expect(r.server.col('pharmacy_moves'), isEmpty);
  });

  test('logout keeps the operations and the switch; only their owner sends them', () async {
    final r = await rig();
    r.writer.mode = Mode.offline;
    await r.sell([1]);
    await r.outbox.pump();
    await r.db.wipe();
    r.writer.mode = Mode.ok;
    final before = r.writer.calls;
    r.user = 'u2';
    await r.restart();
    expect(r.outbox.sellingEnabled, isTrue);
    await r.outbox.pump();
    expect(r.writer.calls, before);
    r.user = null;
    await r.outbox.pump();
    expect(r.writer.calls, before);
    r.user = 'u1';
    r.outbox.userChanged();
    await r.outbox.pump();
    expect(r.qty(1), 9);
    expect(r.outbox.ops, isEmpty);
  });

  test('turning the switch off still sends what was already issued', () async {
    final r = await rig();
    r.writer.mode = Mode.offline;
    await r.sell([1]);
    await r.outbox.pump();
    await r.outbox.setSelling(false);
    r.writer.mode = Mode.ok;
    await r.outbox.pump();
    expect(r.qty(1), 9);
    await expectLater(r.sell([1]), throwsA(isA<SellingDisabled>()));
  });

  test('older than a day: asks before sending', () async {
    final r = await rig();
    final op = await r.sell([1]);
    r.time = r.time.add(const Duration(hours: 25));
    await r.outbox.pump();
    expect(r.writer.calls, 0);
    expect(r.outbox.isStale(r.outbox.ops.single), isTrue);
    await r.outbox.retry(op.seq);
    expect(r.qty(1), 9);
  });

  test('giving up: only the manager or the issuer, and never while it is on its way', () async {
    final r = await rig();
    r.writer.mode = Mode.hang;
    final op = await r.sell([1]);
    await r.outbox.settle(op, const Duration(milliseconds: 100));
    await until(() => r.writer.calls == 1);
    expect(await r.outbox.discard(op.seq, user: 'u2', owner: false), DiscardState.forbidden);
    expect(await r.outbox.discard(op.seq, user: 'u1', owner: false), DiscardState.sending);
    expect(r.outbox.ops, hasLength(1));
  });

  test('a refused operation can be given up at once', () async {
    final r = await rig();
    r.writer.mode = Mode.deny;
    final gate = r.server.stockGate = Completer<void>();
    final op = await r.sell([1]);
    unawaited(r.outbox.pump());
    await until(() => op.failed);
    expect(r.outbox.isSending(op.seq), isFalse);
    expect(await r.outbox.probeDiscard(op.seq, user: 'u1', owner: false), DiscardState.none);
    gate.complete();
  });

  test('giving up: the server is asked first', () async {
    final r = await rig();
    r.writer.mode = Mode.offline;
    final op = await r.sell([1]);
    await r.outbox.pump();
    r.server.down = true;
    expect(await r.outbox.discard(op.seq, user: 'u1', owner: true), DiscardState.offline);
    r.server.down = false;
    // it had arrived after all: confirmed, not thrown away
    r.writer.apply(OutboxOp.writesOf(op.chunks.first));
    expect(await r.outbox.discard(op.seq, user: 'u1', owner: true), DiscardState.arrived);
    expect(r.outbox.ops, isEmpty);
    expect(await r.db.raw.query('invoices', where: 'id = ?', whereArgs: [op.inv]), hasLength(1));
  });

  test('giving up a partly applied operation is told apart', () async {
    final r = await rig();
    r.writer.script.addAll([Mode.ok, Mode.offline]);
    final op = await r.sell([for (var i = 1; i <= 16; i++) i]);
    await r.outbox.pump();
    expect(await r.outbox.discard(op.seq, user: 'u1', owner: true), DiscardState.partial, reason: 'the user was told nothing was sent');
    expect(r.outbox.ops, hasLength(1));
    expect(await r.outbox.discard(op.seq, user: 'u1', owner: true, expected: DiscardState.partial), DiscardState.partial);
    expect(r.outbox.ops, isEmpty);
    expect(await r.db.raw.query('invoices', where: 'id = ?', whereArgs: [op.inv]), hasLength(1), reason: 'the first part holds the invoice');
  });

  test('another account signed in: an arrived sale is settled by reading, not sending', () async {
    final r = await rig();
    r.writer.mode = Mode.hangAfterApply;
    await r.sell([1]);
    unawaited(r.outbox.pump());
    await until(() => r.qty(1) == 9);
    r.writer.mode = Mode.ok;
    r.user = 'u2';
    await r.restart();
    await r.outbox.pump();
    expect(r.writer.calls, 1);
    expect(r.outbox.ops, isEmpty);
    expect(r.outbox.heldPaths, isEmpty);
  });

  test('only the five collections, never a settings document', () {
    for (final ok in ['pharmacy_invoices/1a', 'pharmacy_moves/1a:sale#0', 'pharmacy_stock/12', 'pharmacy_products/12', 'pharmacy_log/1a_12']) {
      checkWritePath(ok);
    }
    for (final bad in ['pharmacy_stock/_setup', 'pharmacy_users/u1', 'pharmacy_cost/12', 'pharmacy_tomb/12', 'pharmacy/metadata', 'pharmacy_stock', 'pharmacy_stock/1/x/2', 'pharmacy_stock/']) {
      expect(() => checkWritePath(bad), throwsArgumentError, reason: bad);
    }
  });

  test('database version 1 is migrated, not dropped', () async {
    final db = await tempDb();
    final path = db.raw.path;
    await db.raw.execute('DROP TABLE outbox');
    await db.raw.execute('DROP TABLE invoices');
    await db.raw.execute('DROP TABLE device');
    await db.commit(put: {'pub': [(id: '1', su: 1, data: {'id': 1})]});
    await db.raw.execute('PRAGMA user_version = 1');
    await db.close();
    final again = await LocalDb.open(databaseFactoryFfi, path);
    expect(await again.count('pub'), 1);
    expect(await again.raw.query('outbox'), isEmpty);
    expect(await again.getDevice('selling'), isNull);
  });
}
