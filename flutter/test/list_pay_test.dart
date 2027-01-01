// Sending «تسديد»: once, online, by the manager, with the switch on, never again
// by itself; and the warning when a payment vanishes from its list.
import 'dart:convert';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_pay.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/list_pay.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/supplier_pay.dart' show PayCheck;
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const _lists = 'pharmacy_purchases';

void main() {
  late LocalDb db;
  late FakeRemote server;
  late FakeWriter writer;
  late ListPayments pays;
  late Role? role;
  var on = true;
  var now = DateTime(2026, 12, 26, 9);

  ListPayments build() => ListPayments(db: db, remote: server, writer: writer, role: () => role, enabled: () => on, now: () => now, onChanged: () {}, timeout: const Duration(milliseconds: 100));
  Json pay([double a = 600, double b = 100]) => buildListPay(pid: newPayPid(now), today: now, supplier: 'S', shares: [(id: 'a', no: '1', amount: a), (id: 'b', no: '2', amount: b)]);
  Json doc(String id) => server.col(_lists)[id]!;
  PurData data() => PurData(purchases: [for (final e in server.col(_lists).values) e], suppliers: const [], ledger: const []);

  setUp(() async {
    db = await tempDb();
    server = FakeRemote();
    for (final id in ['a', 'b']) {
      server.put(_lists, id, {'id': id, 'supplier': 'S', 'items': [{'qty': 1, 'cost': 1000}], 'paid': 0, 'notes': 'kept', '_su': 1});
    }
    writer = FakeWriter(server);
    role = Role.owner(ownerUid);
    on = true;
    now = DateTime(2026, 12, 26, 9);
    pays = build();
  });
  tearDown(() => db.close());

  test('every list once, other fields untouched; the same payment again adds nothing', () async {
    final p = pay();
    expect(await pays.send(p), ListSent.saved);
    expect([doc('a')['paid'], doc('b')['paid'], doc('a')['notes']], [600, 100, 'kept']);
    expect(await pays.send(p), ListSent.saved);
    expect(puPayments(doc('a')).length, 1);
    expect(writer.listPaid, 1);
    expect(pays.made.length, 2);
  });

  test('switch off or not the manager: nothing is sent', () async {
    on = false;
    await expectLater(pays.send(pay()), throwsStateError);
    on = true;
    role = const Role(uid: 'b1', perms: {'purchases': true});
    await expectLater(pays.send(pay()), throwsStateError);
    expect(writer.calls, 0);
  });

  test('offline, cancelled, too much after a fresh linked return: nothing written or kept', () async {
    server.put('pharmacy_ledger', 'r', {'id': 'r', 'kind': 'ret', 'listId': 'a', 'amount': 500});
    expect(await pays.send(pay()), ListSent.tooMuch);
    server.put('pharmacy_ledger', 'r', {'id': 'r', 'kind': 'ret', 'listId': 'a', 'amount': 500, 'del': true});
    doc('b')['cancelled'] = true;
    expect(await pays.send(pay()), ListSent.cancelled);
    server.col(_lists).remove('b');
    expect(await pays.send(pay()), ListSent.missing);
    expect(writer.calls, 0);
    expect(pays.pending, isNull);
    expect(doc('a')['paid'], 0);
  });

  test('offline: kept on the phone, paid once when the server answers', () async {
    server.down = true;
    expect(await pays.send(pay()), ListSent.queued);
    await pays.flush();
    expect([writer.calls, doc('a')['paid'], pays.queue.waiting.length], [0, 0, 1]);
    server.down = false;
    await pays.flush();
    await pays.flush();
    expect([doc('a')['paid'], doc('b')['paid'], pays.queue.waiting.length, writer.listPaid], [600, 100, 0, 1]);
    pays.queue.close();
  });

  test('a waiting payment the lists no longer take stays, with the reason', () async {
    server.down = true;
    await pays.send(pay());
    server.down = false;
    doc('b')['cancelled'] = true;
    await pays.flush();
    expect(pays.queue.waiting.single['error'], 'القائمة ملغاة');
    expect([writer.calls, doc('a')['paid']], [0, 0]);
    pays.queue.close();
  });

  test('over more than 100 lists: refused before anything is stored or read', () async {
    final many = buildListPay(pid: newPayPid(now), today: now, supplier: 'S', shares: [for (var i = 0; i <= maxPayLists; i++) (id: 'l$i', no: '$i', amount: 1)]);
    expect(await pays.send(many), ListSent.tooMany);
    expect((pays.pending, writer.calls), (null, 0));
    expect(await db.getDevice('list_pay'), anyOf(isNull, ''));
    // a record left by the build that stored it first is dropped, not resent
    await db.setDevice('list_pay', jsonEncode(many));
    await pays.load();
    expect(await pays.resend(), ListSent.tooMany);
    expect((pays.pending, writer.calls), (null, 0));
  });

  test('refused by the server: not kept', () async {
    writer.mode = Mode.deny;
    expect(await pays.send(pay()), ListSent.denied);
    expect(pays.pending, isNull);
    expect(pays.made, isEmpty);
  });

  test('any failure after sending started counts as unanswered', () async {
    writer.onCommit = () => throw StateError('plugin');
    expect(await pays.send(pay()), ListSent.unclear);
    expect(pays.pending, isNotNull);
  });

  for (final (mode, there) in [(Mode.lost, true), (Mode.hangAfterApply, true), (Mode.offline, false), (Mode.hang, false)]) {
    test('no answer ($mode): kept, read back, never sent by itself', () async {
      final p = pay();
      writer.mode = mode;
      expect(await pays.send(p), ListSent.unclear);
      await expectLater(pays.send(pay(1, 1)), throwsStateError);
      final sent = writer.calls;
      pays = build();
      await pays.load();
      expect(pays.pending!['pid'], p['pid']);
      server.down = true;
      expect(await pays.check(), PayCheck.unknown);
      server.down = false;
      expect(await pays.check(), there ? PayCheck.saved : PayCheck.missing);
      expect(writer.calls, sent, reason: 'a check only reads');
      if (!there) {
        writer.mode = Mode.ok;
        expect(await pays.resend(), ListSent.saved);
      }
      expect(pays.pending, isNull);
      expect([doc('a')['paid'], puPayments(doc('a')).length], [600, 1]);
      expect(pays.made.length, 2);
    });
  }

  test('a payment saved over by an old copy is reported until dismissed; nothing is rewritten', () async {
    final old = Map<String, dynamic>.of(doc('a'));
    await pays.send(pay());
    final before = now;
    expect(pays.lost(data(), before), isEmpty, reason: 'a copy read no later than the payment says nothing');
    now = now.add(const Duration(minutes: 5));
    expect(pays.lost(data(), now), isEmpty);

    server.put(_lists, 'a', old);
    final sent = writer.calls;
    pays = build();
    await pays.load();
    expect([for (final m in pays.lost(data(), now)) '${m['id']}:${m['amount']}:${m['supplier']}'], ['a:600:S']);
    expect(writer.calls, sent);
    // the list deleted altogether counts too
    server.col(_lists).remove('b');
    expect(pays.lost(data(), now).length, 2);
    await pays.forget(pays.lost(data(), now).first);
    expect([for (final m in pays.lost(data(), now)) m['id']], ['b']);
  });
}
