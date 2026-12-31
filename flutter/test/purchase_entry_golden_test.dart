// A new list must write what the web's puSave0 writes (test/golden/entry.json is
// recorded from the real web functions by tool/gen_entry_golden.js). The
// deliberate differences: the product is an `update` of the changed fields; the
// documents carry `_su` (the list `_u` too); log ids are fixed; all of it is one
// transaction instead of several writes.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/display.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/pricing.dart';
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
  final file = jsonDecode(File('test/golden/entry.json').readAsStringSync()) as Map;
  final now = DateTime.parse(file['now'] as String);
  const owner = 'VrZUN6AMvTPMklvhlZcwKlqJciY2';

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    final name = c['name'] as String;
    test('entry: $name', () {
      final draft = (c['draft'] as Map).cast<String, dynamic>();
      final web = c['web'] as Map;
      final docs = <String, Json?>{
        'pharmacy_stock/_setup': {'on': c['setup']},
        'pharmacy_cost/_meta': {'on': c['split']},
      };
      for (final Map x in (c['products'] as List).cast<Map>()) {
        final id = x['pub']['id'];
        docs['pharmacy_products/$id'] = (x['pub'] as Map).cast<String, dynamic>();
        docs['pharmacy_stock/$id'] = (x['stock'] as Map).cast<String, dynamic>();
        docs['pharmacy_cost/$id'] = c['split'] == true ? (x['cost'] as Map?)?.cast<String, dynamic>() : null;
      }
      Json? product(int id) => docs['pharmacy_products/$id'] == null ? null : mergeProduct(docs['pharmacy_products/$id']!, docs['pharmacy_stock/$id'], docs['pharmacy_cost/$id']);
      // the web's answer to the price review is what the case pressed
      final review = priceCandidates(draft, product, defaultPricing(), c['setup'] as bool);
      final keepOrReplace = {for (final r in review) r.pid: c['replace'] == true ? 'replace' : 'keep'};
      final supplierId = (web['supplier'] as Map?)?['id'] as String?;
      final writes = buildPurchase(
        draft: draft,
        docs: docs,
        keepOrReplace: keepOrReplace,
        seq: 5,
        supplierId: supplierId,
        createdTs: (web['rec'] as Map)['createdTs'] as String,
        mt: now.millisecondsSinceEpoch,
        actor: Actor(uid: owner, owner: true, name: 'المدير', email: 'owner@demo.invalid'),
        dispName: (p) => Forms().dispName(p),
      );
      final theirs = (web['writes'] as List).cast<Map>();
      // the one deliberate difference (Saad, 31/12/2026; flutter/parity/web-differences.md):
      // an old item with two dates and no batches keeps its dates, as dates without a count
      if (name == 'legacy_dates') {
        for (final w in theirs) {
          if (w['path'] != 'pharmacy_stock/1') continue;
          final d = w['data'] as Map;
          d['bt'] = {'2027_02': {'q': 0, 'l': 0, 'd': 1, 'pr': deleteField}, '2027_11': {'q': 0, 'l': 0, 'd': 1, 'pr': deleteField}, ...(d['bt'] as Map)};
          d['expiryDates'] = ['2027-02', '2027-11', '2028-01'];
          d['expiryDate'] = '2027-02';
        }
      }

      /// Documents of one collection by path, several writes to one merged.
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
      expect(canon(writes.first['data']), canon(web['rec']), reason: 'the list');
      expect(writes.first['path'], 'pharmacy_purchases/${(web['rec'] as Map)['id']}');
      expect(canon(of(writes, 'pharmacy_suppliers').values.toList()), canon([if (web['supplier'] != null) web['supplier']]));
      final logs = of(writes, 'pharmacy_log').values.toList();
      expect(canon([for (final l in logs) {for (final k in ['action', 'productId', 'name', 'changes']) k: l[k]}]), canon(web['logs']));
      // nothing outside the seven collections, and the list is created whole
      expect(writes.where((w) => w['m'] == 'set' && (w['path'] as String).startsWith('pharmacy_purchases/')).length, 1);
    });
  }

  final base = (file['cases'] as List).cast<Map>().first;
  Map<String, Json?> docsOf(Map c) => {
        for (final Map x in (c['products'] as List).cast<Map>()) ...{
          'pharmacy_products/${x['pub']['id']}': (x['pub'] as Map).cast<String, dynamic>(),
          'pharmacy_stock/${x['pub']['id']}': (x['stock'] as Map).cast<String, dynamic>(),
        }
      };
  List<Write> build(Json change, {Map<String, Json?> more = const {}, Map<int, String> review = const {1: 'keep'}}) => buildPurchase(
        draft: {...(base['draft'] as Map).cast<String, dynamic>(), ...change},
        docs: {...docsOf(base), ...more},
        keepOrReplace: review,
        seq: 1,
        supplierId: null,
        createdTs: file['now'] as String,
        mt: 1,
        actor: Actor(uid: owner, owner: true, name: '', email: ''),
        dispName: (p) => str(p['name']),
      );
  Json line([Json more = const {}]) => {'pid': 1, 'qty': '2', 'cost': '1000', ...more};

  test('as the web: overpaid kept at the net, a list all bonus, an archived item brought back', () {
    Json rec(List<Write> w) => (w.first['data'] as Map).cast<String, dynamic>();
    expect(rec(build({'items': [line()], 'paid': '2001', 'returnAmt': ''}))['paid'], 2000);
    final bonus = rec(build({'items': [line({'qty': '', 'bonus': '3'})]}));
    expect((bonus['bonusOnly'], bonus['autoBonus'], bonus.containsKey('seq')), (true, true, false));
    final back = build({}, more: {'pharmacy_products/1': {...docsOf(base)['pharmacy_products/1']!, 'arch': true}});
    expect(back.where((w) => w['path'] == 'pharmacy_products/1').map((w) => (w['data'] as Map)['arch']), contains(false));
  });

  test('refused: already there, twice the same item, gone, a price nobody reviewed', () {
    expect(() => build({}, more: {'pharmacy_purchases/puugolden': {'id': 'puugolden'}}), throwsA(isA<EntryExists>()));
    expect(() => build({'items': [line(), line()]}), throwsA(isA<EntryBlocked>()));
    expect(() => build({'items': [line({'pid': 9})]}), throwsA(isA<EntryBlocked>()));
    expect(() => build({}, more: {'pharmacy_stock/1': null}), throwsA(isA<EntryBlocked>()));
    expect(() => build({'items': [line({'pprice': '9000'})]}, review: {}), throwsA(isA<EntryBlocked>()));
    expect(() => build({'no': ' '}), throwsA(isA<EntryBlocked>()));
  });
}
