// «تسديد» on lists against the real puPay / puPaySupplier
// (tool/gen_list_pay_golden.js), and the decision on the server's copies.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_pay.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:flutter_test/flutter_test.dart';

List<Json> _list(Object? v) => [for (final x in v as List) (x as Map).cast<String, dynamic>()];

void main() {
  final cases = _list(jsonDecode(File('test/golden/list_pay.json').readAsStringSync()));
  final today = DateTime(2026, 12, 26, 9);

  for (final c in cases) {
    test('same payments as the web: ${c['name']}', () {
      final d = PurData(purchases: _list(c['lists'])..sort((a, b) => jsStr(a['id']).compareTo(jsStr(b['id']))), suppliers: const [], ledger: _list(c['ledger']));
      final id = c['list'] as String?;
      final lists = id != null ? [d.list(id)!] : owingLists(d, puKey(c['supplier']));
      final shares = spreadPayment(d, lists, (c['input'] as num).toDouble());
      final pay = buildListPay(pid: newPayPid(today), today: today, supplier: 'Sample Store', shares: shares);
      final decided = listPayDecision({for (final s in shares) s.id: d.list(s.id)}, pay, {for (final s in shares) s.id: d.linked(d.list(s.id)!)});
      expect(decided.outcome, ListPayOutcome.applied);
      final web = _list(c['saved']);
      expect([for (final s in shares) s.id], [for (final w in web) w['id']]);
      for (final w in web) {
        final u = decided.updates[w['id']]!;
        final entry = (w['payment'] as Map).cast<String, dynamic>();
        expect(u.paid, closeTo(w['paid'] as num, 1e-9), reason: '${w['id']}');
        expect(u.entry['amount'], closeTo(entry['amount'] as num, 1e-9));
        expect(u.entry['at'], entry['at']);
        expect([u.entry['pid'], u.entry['src']], [pay['pid'], 'm']);
      }
      expect(() => checkListPay(Role.owner(ownerUid), pay), returnsNormally);
    });
  }

  Json list(Json more) => {'id': 'a', 'items': [{'qty': 1, 'cost': 1000}], 'paid': 200, ...more};
  final pay = buildListPay(pid: newPayPid(today), today: today, supplier: 'S', shares: [(id: 'a', no: '1', amount: 500)]);
  ListPayOutcome on(Json? doc, [double linked = 0]) => listPayDecision({'a': doc}, pay, {'a': linked}).outcome;

  test('refused on the server copy: gone, cancelled, not enough left; done once', () {
    expect(on(list({})), ListPayOutcome.applied);
    expect(on(null), ListPayOutcome.missing);
    expect(on(list({'deleted': true})), ListPayOutcome.missing);
    expect(on(list({'cancelled': true})), ListPayOutcome.cancelled);
    expect(on(list({'paid': '600'})), ListPayOutcome.tooMuch);
    expect(on(list({'returnAmt': 400})), ListPayOutcome.tooMuch);
    expect(on(list({}), 400), ListPayOutcome.tooMuch);
    expect(on(list({'paid': 700, 'payments': [{'pid': pay['pid']}]})), ListPayOutcome.duplicate);
  });

  test('one refused list refuses them all', () {
    final two = buildListPay(pid: newPayPid(today), today: today, supplier: 'S', shares: [(id: 'a', no: '1', amount: 100), (id: 'b', no: '2', amount: 100)]);
    final r = listPayDecision({'a': list({}), 'b': list({'id': 'b', 'cancelled': true})}, two, const {});
    expect([r.outcome, r.updates.length], [ListPayOutcome.cancelled, 0]);
  });

  test('only the manager, a phone pid, positive amounts on named lists', () {
    final owner = Role.owner(ownerUid);
    expect(() => checkListPay(const Role(uid: 'b1', perms: {'purchases': true}), pay), throwsArgumentError);
    for (final bad in <Json>[
      {'pid': 'x-1'},
      {'pid': null},
      {'at': '26/12/2026'},
      {'parts': <Json>[]},
      {'parts': [{'id': 'a', 'amount': 0}]},
      {'parts': [{'id': 'a/b', 'amount': 1}]},
      {'parts': [{'id': '_s', 'amount': 1}]},
      {'parts': [{'id': 'a', 'amount': 1}, {'id': 'a', 'amount': 1}]},
    ]) {
      expect(() => checkListPay(owner, {...pay, ...bad}), throwsArgumentError, reason: '$bad');
    }
    expect(() => checkWritePath('pharmacy_purchases/a'), throwsArgumentError, reason: 'no batch or edit writes a list');
  });
}
