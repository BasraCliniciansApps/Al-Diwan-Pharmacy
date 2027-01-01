// Sending a supplier payment: once, online, by the manager, with the switch on,
// and never again by itself.
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/supplier_pay.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/supplier_pay.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  late LocalDb db;
  late FakeRemote server;
  late FakeWriter writer;
  late SupplierPayments pays;
  late Role? role;
  var on = true;
  final now = DateTime.utc(2026, 12, 26, 9);

  Json record([String net = '1000']) => buildSupplierPay(id: newLedgerId(now), now: now, supplier: 'Sample Store', date: '2026-12-26', math: supplierPayMath(net: net)!, by: 'accounts');
  SupplierPayments build() => SupplierPayments(db: db, remote: server, writer: writer, role: () => role, enabled: () => on, onChanged: () {}, timeout: const Duration(milliseconds: 100));
  Map<String, Json> ledger() => server.col('pharmacy_ledger');

  setUp(() async {
    db = await tempDb();
    server = FakeRemote();
    writer = FakeWriter(server);
    role = Role.owner(ownerUid);
    on = true;
    pays = build();
  });
  tearDown(() => db.close());

  test('saved once; the same record again changes nothing', () async {
    final pay = record();
    expect(await pays.send(pay), PaySent.saved);
    expect(pays.pending, isNull);
    final stored = Map.of(ledger()[pay['id']]!);
    expect(await pays.send({...pay, 'gross': 5, 'net': 5}), PaySent.saved);
    expect(ledger().length, 1);
    expect(ledger()[pay['id']], stored);
    expect(writer.ledgered, 1);
  });

  test('switch off, not the manager: refused, nothing sent', () async {
    on = false;
    expect(pays.blocked, isNotNull);
    await expectLater(pays.send(record()), throwsStateError);
    on = true;
    for (final r in [const Role(uid: 'b1', perms: {'purchases': true}), null]) {
      role = r;
      await expectLater(pays.send(record()), throwsStateError);
    }
    expect(writer.calls, 0);
    expect(ledger(), isEmpty);
  });

  test('offline: kept on the phone, sent once when the server answers, also after a restart', () async {
    server.down = true;
    final a = record(), b = record('2000');
    expect(await pays.send(a), PaySent.queued);
    expect(await pays.send({...b, 'id': newLedgerId(now.add(const Duration(seconds: 1)))}), PaySent.queued);
    await pays.flush();
    expect([writer.calls, pays.queue.waiting.length, pays.pending], [0, 2, null]);
    pays.queue.close();
    pays = build();
    await pays.load();
    server.down = false;
    await pays.flush();
    await pays.flush();
    expect(pays.queue.waiting, isEmpty);
    expect([ledger().length, writer.ledgered], [2, 2]);
  });

  test('refused by the server: not kept', () async {
    writer.mode = Mode.deny;
    expect(await pays.send(record()), PaySent.denied);
    expect(pays.pending, isNull);
    expect(ledger(), isEmpty);
  });

  for (final (mode, there) in [(Mode.lost, true), (Mode.hangAfterApply, true), (Mode.offline, false), (Mode.hang, false)]) {
    test('no answer ($mode): kept, read back, never sent by itself', () async {
      final pay = record();
      writer.mode = mode;
      expect(await pays.send(pay), PaySent.unclear);
      expect(pays.pending!['id'], pay['id']);
      await expectLater(pays.send(record('5')), throwsStateError);
      final sent = writer.calls;

      // the app starts again
      pays = build();
      await pays.load();
      expect(pays.pending, pay);
      server.down = true;
      expect(await pays.check(), PayCheck.unknown);
      server.down = false;
      expect(await pays.check(), there ? PayCheck.saved : PayCheck.missing);
      expect(writer.calls, sent, reason: 'a check only reads');
      if (there) {
        expect(pays.pending, isNull);
      } else {
        expect(pays.missing, isTrue);
        writer.mode = Mode.ok;
        expect(await pays.resend(), PaySent.saved);
        expect(pays.pending, isNull);
      }
      expect(ledger().keys, [pay['id']]);
    });
  }

  test('an unanswered record the server lacks can be dropped', () async {
    writer.mode = Mode.offline;
    await pays.send(record());
    await pays.discard();
    expect(pays.pending, isNull);
    pays = build();
    await pays.load();
    expect(pays.pending, isNull);
  });
}
