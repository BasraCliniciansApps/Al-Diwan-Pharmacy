// Cancelling a list and adding its left-out lines must write what the web's
// puCancel and puApplyLines write (test/golden/list_stock.json is recorded
// from the real web functions by tool/gen_list_stock_golden.js). The
// deliberate differences: the product is an `update` of the changed fields;
// the documents carry `_su` (the list `_u` too); the list is an update of what
// changed; dates taken off without batches are written whole (arrayRemove on
// the web); log ids are fixed; all of it is one transaction.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_edits.dart';
import 'package:diwan_next/core/list_stock.dart';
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
  final file = jsonDecode(File('test/golden/list_stock.json').readAsStringSync()) as Map;
  final now = DateTime.parse(file['now'] as String);
  const owner = 'VrZUN6AMvTPMklvhlZcwKlqJciY2';
  final actor = Actor(uid: owner, owner: true, name: 'المدير', email: 'owner@demo.invalid');

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    final name = c['name'] as String;
    test('list stock: $name', () {
      final web = c['web'] as Map;
      final rec = (c['rec'] as Map).cast<String, dynamic>();
      final id = rec['id'] as String;
      final docs = <String, Json?>{
        listPath(id): rec,
        'pharmacy_cost/_meta': {'on': c['split']},
      };
      for (final Map x in (c['products'] as List).cast<Map>()) {
        final pid = x['pub']['id'];
        docs['pharmacy_products/$pid'] = (x['pub'] as Map).cast<String, dynamic>();
        docs['pharmacy_stock/$pid'] = (x['stock'] as Map).cast<String, dynamic>();
        docs['pharmacy_cost/$pid'] = c['split'] == true ? (x['cost'] as Map?)?.cast<String, dynamic>() : null;
      }
      // read and gone: the items of the list that are not there
      for (final l in (rec['items'] as List).cast<Map>()) {
        for (final c in const ['pharmacy_products', 'pharmacy_stock', 'pharmacy_cost']) {
          docs.putIfAbsent('$c/${l['pid']}', () => null);
        }
      }
      final ts = '${now.toUtc().toIso8601String().substring(0, 23)}Z';
      final plan = c['run'] == 'cancel'
          ? planListCancel(id, others: [for (final o in c['others'] as List) (o as Map).cast<String, dynamic>()], today: '2026-12-26', ts: ts, mt: now.millisecondsSinceEpoch, actor: actor)
          : planListApply(id, [for (final i in c['idxs'] as List) i as int], ts: ts, mt: now.millisecondsSinceEpoch, actor: actor);
      final writes = plan(docs);
      final theirs = (web['writes'] as List).cast<Map>();

      Map<String, Json> of(Iterable<Map> from, String collection) {
        final out = <String, Json>{};
        for (final w in from) {
          final path = w['path'] as String;
          if (path.startsWith('$collection/')) out.putIfAbsent(path, () => <String, dynamic>{}).addAll((w['data'] as Map).cast<String, dynamic>());
        }
        return out;
      }

      // the web's arrayRemove/arrayUnion: the dates they leave
      Map<String, Json> resolved(Map<String, Json> stock) => {
            for (final e in stock.entries)
              e.key: {
                for (final f in e.value.entries)
                  f.key: f.value is Map && (f.value as Map).containsKey(r'$remove')
                      ? [for (final d in getDates(docs['${e.key}'])) if (!((f.value as Map)[r'$remove'] as List).contains(d)) d]
                      : f.value is Map && (f.value as Map).containsKey(r'$union')
                          ? ([...{...getDates(docs['${e.key}']), ...((f.value as Map)[r'$union'] as List).cast<String>()}]..sort())
                          : f.value,
              }
          };

      for (final col in ['pharmacy_products', 'pharmacy_cost', 'pharmacy_moves']) {
        expect(canon(of(writes, col)), canon(of(theirs, col)), reason: col);
      }
      expect(canon(of(writes, 'pharmacy_stock')), canon(resolved(of(theirs, 'pharmacy_stock'))), reason: 'pharmacy_stock');
      // the list: what changed on it
      final mine = of(writes, 'pharmacy_purchases')[listPath(id)]!;
      final after = {...rec, ...mine};
      expect(canon(after), canon(web['rec']), reason: 'the list');
      final logs = of(writes, 'pharmacy_log').values.toList();
      expect(canon([for (final l in logs) {for (final k in ['action', 'productId', 'name', 'changes']) k: l[k]}]), canon(web['logs']));
    });
  }
}

List<String> getDates(Json? stock) => [for (final d in (stock?['expiryDates'] as List? ?? const [])) '$d'];
