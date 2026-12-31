// Parity with the web's supplier-invoice import: every case was produced by
// the real impcore.js / fuzzy.js and impui.js apply() under node
// (tool/gen_imp_golden.js); the Dart port must give the same JSON.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/imp_core.dart';
import 'package:diwan_next/core/js.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sorted keys; a whole double is the int (5 and 5.0 are the same number).
Object? canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => k as String).toList()..sort();
    return {for (final k in keys) k: canon(v[k])};
  }
  if (v is List) return [for (final x in v) canon(x)];
  if (v is double && v.isFinite && v == v.truncateToDouble() && v.abs() < 9e15) return v.toInt();
  return v;
}

Json obj(Object? m) => (m as Map).cast<String, dynamic>();

final _nameOf = <String, String Function(Json p)>{
  'full': (p) => '${tpl(p, 'name')} | ${tpl(p, 'cnt')}${numberAt(p, 'id') < 33 ? ' hard capsules | VIATRIS' : ' Piece | MED CASTLE'}',
  'brand': (p) => '${str(p['name'])} ${str(p['brand'])}',
};

Object? run(String fn, List a) => switch (fn) {
      'numOf' => impNumOf(a[0]),
      'groupLines' => impGroupLines(a[0] as List?),
      'parseLines' => impParseLines(a[0] as List?),
      'suggestMissing' => impSuggestMissing(a[0] as Map?),
      'nameOf' => impNameOf(a[0]),
      'packOf' => impPackOf(a[0]),
      'keyOf' => impKeyOf(a[0]),
      'tokens' => impTokens(a[0]),
      'expiryOf' => impExpiryOf(a[0]),
      'expParse' => impExpParse(a[0]),
      'sizeOf' => impSizeOf(a[0]),
      'wordsFromPdfItems' => impWordsFromPdfItems(a[0] as List?, a[1], a[2]),
      'match' => impMatch(a[0] as List, a[1] as List, a[2] as Map?, a[3] == null ? null : _nameOf[a[3]]),
      'score' => impScore(a[0] as List, obj(a[1]), obj(a[2]), a[3]),
      'osa' => fuzzyOsa(a[0] as String, a[1] as String, a[2] as int),
      'tol' => fuzzyTol(a[0] as int),
      'norm' => fuzzyNorm(a[0]),
      'fold' => fuzzyFold(a[0]),
      'apply' => impApplyRows(a[0] as List, a[1] as Map?, a[2] as List, a[3] as List,
          name: (p) => str(p['name']) + (truthy(p['cnt']) ? ' | ${jsStr(p['cnt'])}' : ''),
          hasRetail: (p) => truthy(p['sub']),
          now: a[4] as num),
      _ => 'unknown function $fn',
    };

void main() {
  final cases = (jsonDecode(File('test/golden/imp.json').readAsStringSync()) as List).cast<Map>();

  test('golden cases are there', () => expect(cases.length, greaterThanOrEqualTo(300)));

  test('import core parity with the web', () {
    final failures = <String>[];
    for (final c in cases) {
      final input = jsonEncode(c['in']);
      String got;
      try {
        // a fresh copy: the port must not depend on (or leak) changes to its inputs
        got = jsonEncode(canon(run(c['fn'] as String, jsonDecode(input) as List)));
      } catch (e, st) {
        got = 'threw $e ${st.toString().split('\n').take(3).join(' | ')}';
      }
      final want = jsonEncode(canon(c['out']));
      if (got != want) failures.add('${c['fn']} $input\n   web: $want\n  dart: $got');
    }
    expect(failures, isEmpty, reason: '${failures.length}/${cases.length} differ:\n${failures.take(10).join('\n')}');
  });

  test('apply does not change its inputs', () {
    final items = [
      {'pid': 1, 'qty': 5, 'bonus': '', 'cost': 1, 'expiry': '2027-05', 'batch': ''}
    ];
    final map = {'k': {'pid': 1, 'c': 1}};
    final before = jsonEncode([items, map]);
    impApplyRows(items, map, [
      {'pid': 1, 'qty': 2, 'exp': '2028-01', 'key': 'k', 'state': 'green', 'picked': true}
    ], [
      {'id': 1, 'name': 'A', 'arch': true}
    ], name: (p) => str(p['name']), hasRetail: (_) => false, now: 1);
    expect(jsonEncode([items, map]), before);
  });
}
