// «المصروفات»: what may be written to pharmacy_expenses, and by whom.
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/expense_write.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const owner = Role(uid: ownerUid, owner: true);
const id = 'exabc1230000';
const at = '2027-01-01T10:00:00.000Z';
const fresh = {'id': id, 'date': '2026-12-01', 'cat': 'إيجار', 'amount': 750000, 'note': '', 'type': '', 'by': 'المدير', 'ts': at, 'upd': at, '_u': at};
const change = {'id': id, 'date': '2026-12-01', 'amount': 800000, 'note': 'زيادة', 'upd': at, '_u': at};
const gone = {'id': id, 'del': true, 'upd': at, '_u': at};

void main() {
  test('allowed: a new record, a change, a deletion mark', () {
    for (final e in [fresh, change, gone]) {
      checkExpense(owner, e);
    }
  });

  test('refused: another account, another field, a bad value', () {
    void no(Map<String, dynamic> e, [Role by = owner]) => expect(() => checkExpense(by, e), throwsArgumentError);
    no(fresh, const Role(uid: 'x', owner: true));
    no(fresh, const Role(uid: ownerUid, owner: false));
    no({...fresh, 'id': '_meta'});
    no({...fresh, 'id': 'ex1/../x'});
    no({...fresh, 'amount': 0});
    no({...fresh, 'amount': '5'});
    no({...fresh, 'date': '12/2026'});
    no({...fresh, 'cat': ' '});
    no({...fresh, 'extra': 1});
    no({...change, 'cat': 'رواتب'});
    no({...gone, 'del': false});
    no({...gone, 'amount': 1});
    no({...fresh, '_u': 'x'});
    no({'id': id});
  });

  test('written once; a change keeps the record; deleted stays deleted', () async {
    final server = FakeRemote();
    final writer = FakeWriter(server);
    Future<bool> send(Map<String, dynamic> e) => saveExpense(writer: writer, enabled: () => true, by: owner, expense: e);
    expect(await send(change), isFalse);
    expect(await send(fresh), isTrue);
    expect(await send({...fresh, 'amount': 1}), isFalse);
    expect(await send(change), isTrue);
    final doc = server.col('pharmacy_expenses')[id]!;
    expect((doc['amount'], doc['cat'], doc['ts']), (800000, 'إيجار', at));
    expect(await send(gone), isTrue);
    expect(server.col('pharmacy_expenses')[id]!['del'], isTrue);
    expect(await send(change), isFalse);
    expect(await send(gone), isFalse);
  });

  test('the write switch off: nothing sent', () {
    final writer = FakeWriter(FakeRemote());
    expect(() => saveExpense(writer: writer, enabled: () => false, by: owner, expense: fresh), throwsStateError);
    expect(writer.calls, 0);
  });
}
