// Customers, statement and payment allocation must match the web
// (test/golden/customers.json, recorded by tool/gen_customers_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:flutter_test/flutter_test.dart';

double n(Object? v) => (v as num).toDouble();
Matcher close(Object? v) => closeTo(n(v), 1e-9);

void main() {
  final golden = jsonDecode(File('test/golden/customers.json').readAsStringSync()) as Map;
  List<Json> list(Object? v) => [for (final x in v as List) (x as Map).cast<String, dynamic>()];

  test('totals, remaining, grouping, order and search', () {
    for (final set in list(golden['sets'])) {
      final invoices = list(set['invoices']);
      final rows = list(set['rows']);
      for (var i = 0; i < invoices.length; i++) {
        expect(invTotalOf(invoices[i]), close(rows[i]['total']), reason: '${invoices[i]}');
        expect(invRemaining(invoices[i]), close(rows[i]['remaining']), reason: '${invoices[i]}');
      }
      final groups = cuGroups(invoices);
      final want = list(set['groups']);
      expect(groups.keys, [for (final g in want) g['key']]);
      for (final w in want) {
        final g = groups[w['key']]!;
        expect(g.name, w['name']);
        expect([for (final b in g.invs) b['id']], w['ids']);
        expect(g.owed, close(w['owed']));
        expect(g.total, close(w['total']));
        expect(g.last, w['last']);
      }
      for (final l in list(set['lists'])) {
        expect([for (final g in cuList(groups, all: l['all'] as bool, query: l['q'] as String)) g.key], l['keys'], reason: 'all=${l['all']} q=${l['q']}');
      }
    }
  });

  test('statement rows and running balance', () {
    for (final set in list(golden['sets'])) {
      final groups = cuGroups(list(set['invoices']));
      for (final w in list(set['groups'])) {
        final got = cuStmt(groups[w['key']]!);
        final want = list(w['stmt']);
        expect(got.length, want.length);
        for (var i = 0; i < want.length; i++) {
          expect([got[i].date, got[i].kind, got[i].no], [want[i]['date'], want[i]['kind'], want[i]['no']], reason: '${w['key']} $i');
          expect(got[i].debit, close(want[i]['debit']));
          expect(got[i].credit, close(want[i]['credit']));
          expect(got[i].bal, close(want[i]['bal']));
        }
      }
    }
  });

  test('a spread payment and a single payment take what the web takes', () {
    var spread = 0, single = 0;
    for (final set in list(golden['sets'])) {
      final invoices = list(set['invoices']);
      final groups = cuGroups(invoices);
      for (final w in list(set['groups'])) {
        for (final p in list(w['pay'])) {
          final plan = cuAllocate(groups[w['key']]!, floatOf(p['input']));
          final want = list(p['parts']);
          expect([for (final x in plan.parts) x.invoice['id']], [for (final x in want) x['id']], reason: '${w['key']} ${p['input']}');
          for (var i = 0; i < want.length; i++) {
            expect(plan.parts[i].take, close(want[i]['take']));
            expect(paidAfter(plan.parts[i].invoice, plan.parts[i].take), close(want[i]['paid']));
            spread++;
          }
        }
      }
      for (final s in list(set['single'])) {
        final inv = invoices.firstWhere((b) => b['id'] == s['id']);
        expect(singlePay(inv, parseAmount(s['input'] as String)), close(s['take']));
        single++;
      }
    }
    expect(spread, greaterThan(20));
    expect(single, greaterThan(20));
  });

  test('the payment record and the merge of unsent payments', () {
    final rec = (golden['record'] as Map).cast<String, dynamic>();
    expect(newPay(pid: '<pid>', now: DateTime(2026, 12, 26, 9), amount: 1500, by: 'بائع', byUid: 'sellerUid0001'), rec);
    expect(newPid(), matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
    for (final m in list(golden['merge'])) {
      final merged = mergePays((m['invoice'] as Map).cast<String, dynamic>(), list(m['pending']));
      expect(merged['paid'], close(m['paid']));
      expect((merged['payments'] as List).length, m['count']);
    }
  });

  test('Arabic digits', () {
    expect(parseAmount('٢٬٥٠٠٫٥'), 2500.5);
    expect(parseAmount(' ۱۰۰۰ '), 1000);
    expect(parseAmount('12,500'), 12500);
    expect(parseAmount('abc').isNaN, isTrue);
    expect(parseAmount('').isNaN, isTrue);
  });
}
