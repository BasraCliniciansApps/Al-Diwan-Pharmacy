// «المصروفات» without a connection: kept on the phone, sent later, in order.
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/expense_store.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const id = 'exabc1230000', at = '2027-01-01T10:00:00.000Z';
const fresh = {'id': id, 'date': '2026-12-01', 'cat': 'إيجار', 'amount': 750000, 'note': '', 'type': '', 'by': 'المدير', 'ts': at, 'upd': at, '_u': at};
const change = {'id': id, 'date': '2026-12-01', 'amount': 800000, 'note': '', 'upd': at, '_u': at};

void main() {
  late LocalDb db;
  late FakeRemote server;
  late FakeWriter writer;
  var on = true;

  ExpenseStore make([Role? who]) => ExpenseStore(db: db, remote: server, writer: writer, role: () => who ?? Role.owner(ownerUid), enabled: () => on, onChanged: () {});

  setUp(() async {
    db = await tempDb(noIsolate: true);
    server = FakeRemote();
    writer = FakeWriter(server);
    on = true;
  });

  test('offline: kept and shown; it survives closing the app; sent in order', () async {
    writer.mode = Mode.offline;
    final first = make();
    await first.load();
    await first.put(Map.of(fresh));
    await first.put(Map.of(change));
    await first.send();
    expect((first.unsent, server.col('pharmacy_expenses').length), (2, 0));
    expect(first.records!.single['amount'], 800000);
    first.close();

    final next = make();
    await next.load();
    expect(next.unsent, 2);
    writer.mode = Mode.ok;
    await next.send();
    expect(next.unsent, 0);
    final doc = server.col('pharmacy_expenses')[id]!;
    expect((doc['amount'], doc['cat']), (800000, 'إيجار'));
    expect(next.records!.single['amount'], 800000);
    next.close();
  });

  test('an answer lost: written once', () async {
    writer.mode = Mode.offline;
    final s = make();
    await s.put(Map.of(fresh));
    await s.send();
    server.put('pharmacy_expenses', id, Map.of(fresh));
    writer.mode = Mode.ok;
    await s.send();
    expect((s.unsent, server.col('pharmacy_expenses').length), (0, 1));
    s.close();
  });

  test('refused by the server: kept, and said', () async {
    writer.mode = Mode.deny;
    final s = make();
    await s.put(Map.of(fresh));
    await s.send();
    expect((s.unsent, s.refused), (1, true));
    s.close();
  });

  test('read once, shown offline; signing out takes the records, not what waits', () async {
    server.put('pharmacy_expenses', id, Map.of(fresh));
    final s = make();
    expect(await s.refresh(), isTrue);
    s.close();
    server.down = true;
    final again = make();
    await again.load();
    expect(await again.refresh(), isFalse);
    expect(again.records!.single['amount'], 750000);
    writer.mode = Mode.offline;
    await again.put(Map.of(change));
    await again.forget();
    expect(again.unsent, 1);
    again.close();
  });

  test('another account, or the switch off: nothing is kept', () async {
    final staff = make(const Role(uid: 'x', owner: false));
    await expectLater(staff.put(Map.of(fresh)), throwsArgumentError);
    expect(staff.records, isNull);
    on = false;
    await expectLater(make().put(Map.of(fresh)), throwsStateError);
    expect(writer.calls, 0);
  });
}
