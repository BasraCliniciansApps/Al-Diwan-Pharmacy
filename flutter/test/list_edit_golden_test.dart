// Editing a saved list («تعديل الفاتورة») must write what the web's puEdit +
// puSave0 write (test/golden/list_edit.json is recorded from the real web
// functions by tool/gen_list_edit_golden.js). The deliberate differences: the
// list is an `update` of what changed (a field this app does not know stays);
// the product is an `update` of the changed fields; the documents carry `_su`
// (the list `_u` too); log ids are fixed; all of it is one transaction.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/display.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/purchase_entry.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:flutter_test/flutter_test.dart';

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) if (k != '_su' && k != '_u') k: _canon(v[k])};
  }
  if (v is List) return [for (final x in v) _canon(x)];
  return v;
}

String canon(Object? v) => jsonEncode(_canon(v));

void main() {
  final file = jsonDecode(File('test/golden/list_edit.json').readAsStringSync()) as Map;
  final now = DateTime.parse(file['now'] as String);
  const owner = 'VrZUN6AMvTPMklvhlZcwKlqJciY2';

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    final name = c['name'] as String;
    test('list edit: $name', () {
      final web = c['web'] as Map;
      final rec = (c['rec'] as Map).cast<String, dynamic>();
      final draft = (web['draft'] as Map).cast<String, dynamic>();
      final docs = <String, Json?>{
        'pharmacy_purchases/${rec['id']}': rec,
        'pharmacy_stock/_setup': {'on': false},
        'pharmacy_cost/_meta': {'on': c['split']},
      };
      for (final Map x in (c['products'] as List).cast<Map>()) {
        final id = x['pub']['id'];
        docs['pharmacy_products/$id'] = (x['pub'] as Map).cast<String, dynamic>();
        docs['pharmacy_stock/$id'] = (x['stock'] as Map).cast<String, dynamic>();
        docs['pharmacy_cost/$id'] = c['split'] == true ? (x['cost'] as Map?)?.cast<String, dynamic>() : null;
      }
      // read and gone: the items of the list that are not there
      for (final l in (rec['items'] as List).cast<Map>()) {
        for (final c in const ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost']) {
          docs.putIfAbsent('$c/${l['pid']}', () => null);
        }
      }
      final forms = Forms();
      final writes = buildPurchase(
        draft: draft,
        docs: docs,
        keepOrReplace: const {},
        seq: intOf((web['rec'] as Map)['seq']),
        supplierId: null,
        createdTs: '${now.toUtc().toIso8601String().substring(0, 23)}Z',
        mt: now.millisecondsSinceEpoch,
        actor: Actor(uid: owner, owner: true, name: 'المدير', email: 'owner@demo.invalid'),
        dispName: (p) => forms.dispName(p),
        dispPart: (p) => forms.dispName(p, part: true),
        today: '2026-12-26',
      );
      final theirs = (web['writes'] as List).cast<Map>();

      Map<String, Json> of(Iterable<Map> from, String collection) {
        final out = <String, Json>{};
        for (final w in from) {
          final path = w['path'] as String;
          if (path.startsWith('$collection/')) out.putIfAbsent(path, () => <String, dynamic>{}).addAll((w['data'] as Map).cast<String, dynamic>());
        }
        return out;
      }

      for (final col in ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost', 'pharmacy_moves']) {
        expect(canon(of(writes, col)), canon(of(theirs, col)), reason: col);
      }
      // the list: the server's copy with what changed
      final change = of(writes, 'pharmacy_purchases')['pharmacy_purchases/${rec['id']}']!;
      expect(writes.firstWhere((w) => w['path'] == 'pharmacy_purchases/${rec['id']}')['m'], 'update');
      final after = {...rec, ...change}..removeWhere((k, v) => v is Map && v.containsKey(r'$del'));
      expect(canon(after), canon(web['rec']), reason: 'the list');
      expect(of(writes, 'pharmacy_suppliers'), isEmpty);
      final logs = of(writes, 'pharmacy_log').values.toList();
      expect(canon([for (final l in logs) {for (final k in ['action', 'productId', 'name', 'changes']) k: l[k]}]), canon(web['logs']));
    });
  }
}
