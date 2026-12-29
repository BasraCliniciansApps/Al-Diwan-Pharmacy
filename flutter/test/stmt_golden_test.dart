// «سجل الطلبيات» and the hub of «السجلات» must read the lists and the ledger
// as the web does (test/golden/stmt.json is recorded from the real web
// lgStmtData, lgRowLabel, the close bar's sum and lgRenderHub's badges by
// tool/gen_stmt_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/ledger.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:flutter_test/flutter_test.dart';

/// Whole numbers as JSON writes them in JS.
Object? _n(Object? v) => v is double && v == v.roundToDouble() ? v.toInt() : v;

void main() {
  final file = jsonDecode(File('test/golden/stmt.json').readAsStringSync()) as Map;
  List<Json> maps(Object? v) => [for (final x in v as List) (x as Map).cast<String, dynamic>()];
  final d = PurData(purchases: maps(file['lists']), suppliers: [{'name': 'Sample Store'}, {'name': 'zeta'}], ledger: maps(file['ledger']));
  // the web's clock: 12:00 in Baghdad
  final now = DateTime(2026, 12, 26, 12);

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    test('statement: ${c['name']}', () {
      final rows = stmtRows(d, from: c['from'] as String, to: c['to'] as String, sup: c['sup'] as String, group: c['group'] as bool, ord: c['ord'] as String, now: now);
      final got = [
        for (final x in rows)
          {'t': x.t, 'm': x.m, 'id': x.rec['id'], 'sup': x.sup, 'no': x.no, 'total': _n(x.total), 'ret': _n(x.ret), 'net': _n(x.net), 'label': stmtRowLabel(x), 'subs': [for (final e in x.subs) e['id']]}
      ];
      expect(jsonEncode(got), jsonEncode(c['rows']));
      final s = stmtSum(rows), w = c['sum'] as Map;
      expect([_n(s.total), _n(s.ret), _n(s.net), s.n], [w['total'], w['ret'], w['net'], w['n']]);
    });
  }

  test('statement: the close bar\'s unrecovered returns of each month', () {
    for (final List m in (file['unrec'] as List).cast<List>()) {
      expect(_n(monthUnrec(d, m[0] as String, now: now)), m[1]);
    }
  });

  test('hub: the badges', () {
    final b = hubBadges(d, now: now, days: file['days'] as int, hasProduct: (id) => id == '1');
    final w = file['badges'] as Map;
    expect([b.pending, b.late, _n(b.unrec), b.blink, b.unify], [w['pending'], w['late'], w['unrec'], w['blink'], w['unify']]);
  });

  test('statement: the supplier list in Arabic order', () {
    expect(supplierNames(d), file['names']);
  });
}
