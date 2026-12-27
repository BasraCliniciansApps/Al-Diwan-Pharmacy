// «الوارد» numbers against the real web functions (tool/gen_purchases_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:flutter_test/flutter_test.dart';

List<Json> _list(Object? v) => [for (final x in v as List) (x as Map).cast<String, dynamic>()];

/// The repository hands documents over in id order.
List<Json> _byId(Object? v) => _list(v)..sort((a, b) => jsStr(a['id']).compareTo(jsStr(b['id'])));

PurData dataOf(Map<String, dynamic> c) => PurData(
      purchases: _byId(c['lists']),
      suppliers: _byId(c['suppliers']),
      ledger: [for (final e in _byId(c['ledger'])) if (const ['ret', 'pay'].contains(e['kind'])) e],
    );

void main() {
  final cases = _list(jsonDecode(File('test/golden/purchases.json').readAsStringSync()));

  for (final c in cases) {
    test('same numbers as the web: ${c['name']}', () {
      final d = dataOf(c);
      expect([for (final r in d.purchases) r['id']], c['order']);
      for (final w in _list(c['results'])) {
        final r = d.list('${w['id']}')!;
        final why = '${c['name']} ${w['id']}';
        expect(puTotalOf(r), closeTo(w['total'] as num, 1e-9), reason: why);
        expect(d.netOf(r), closeTo(w['net'] as num, 1e-9), reason: why);
        expect(d.remaining(r), closeTo(w['remaining'] as num, 1e-9), reason: why);
        expect(d.returnsOf(r), closeTo(w['returns'] as num, 1e-9), reason: why);
        expect(puIsBonusOnly(r), w['bonusOnly'], reason: why);
        expect(puMonthOf(r), w['month'], reason: why);
      }
      expect(d.names.values.toList()..sort(), c['names']);

      // «المستحقات»
      final debt = d.debt.values.toList()..sort((a, b) => b.owed.compareTo(a.owed));
      expect([for (final g in debt) {'name': g.name, 'owed': '${fmtNum(g.owed)} د.ع'}], c['debt']);
      expect('${fmtNum(d.owedTotal)} د.ع', c['owedTotal']);

      // «أرصدة المذاخر»
      final web = _list(c['balances']);
      expect(d.balances.length, web.length);
      for (final w in web) {
        final b = d.balances[puKey(w['name'])]!;
        expect(b.name, w['name']);
        for (final (got, key) in [(b.buy, 'buy'), (b.ret, 'ret'), (b.paid, 'paid'), (b.disc, 'disc'), (b.bal, 'bal')]) {
          expect(got, closeTo(w[key] as num, 1e-9), reason: '${w['name']} $key');
        }
      }
    });
  }

  test('the cases cover what the two numbers differ on', () {
    final d = dataOf(cases.first);
    // a payment and a return without a list lower only the estimate
    expect(d.owedTotal, greaterThan(d.estimateTotal));
    expect(d.balances[puKey('Paid Only')]!.bal, lessThan(0));
    expect(d.balances[puKey('Unknown Name')], isNull);
    final rows = d.supplierRows;
    expect([for (final r in rows) r.owed], [for (final r in rows) r.owed].toList()..sort((a, b) => b.compareTo(a)));
    expect(rows.firstWhere((r) => r.key == '').name, 'بلا مذخر');
    expect(rows.firstWhere((r) => r.name == 'Nothing Yet').closed, isTrue);
    expect(rows.firstWhere((r) => r.name == 'Sample Store').phone, '0000 111');
    expect(rows.fold(0.0, (s, r) => s + r.owed), closeTo(d.owedTotal, 1e-9));
    expect(rows.fold(0.0, (s, r) => s + r.estimate), closeTo(d.estimateTotal, 1e-9));
  });

  test('lists: bonus-only hidden, search by supplier, number and item, month and supplier filters', () {
    final d = dataOf(cases.first);
    Set<Object?> ids(List<Json> l) => {for (final r in l) r['id']};
    expect(ids(d.search()), isNot(anyOf(contains('p06'), contains('p10'))));
    expect(ids(d.search()), contains('p05'));
    expect(ids(d.search(query: ' ITEM b ')), {'p01'});
    expect(ids(d.search(query: 'n-p03')), {'p03'});
    expect(ids(d.search(supplier: puKey('Strings'))), {'p08', 'p09'});
    expect(ids(d.search(month: '2026-11')), {'p09'});
    expect(d.months(), ['2026-11', '2026-10']);
  });

  test('a list entered by its entry date takes the local month', () {
    const ts = '2026-10-31T23:30:00.000Z';
    final local = DateTime.parse(ts).toLocal();
    expect(puMonthOf({'useEntry': true, 'createdTs': ts, 'date': '2026-01-01'}), '${local.year}-${'${local.month}'.padLeft(2, '0')}');
  });
}
