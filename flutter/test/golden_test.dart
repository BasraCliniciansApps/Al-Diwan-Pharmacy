// Parity with the web: every case was produced by the real web functions
// (tool/gen_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/alternatives.dart';
import 'package:diwan_next/core/barcode.dart';
import 'package:diwan_next/core/discount.dart';
import 'package:diwan_next/core/display.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/pricing.dart';
import 'package:diwan_next/core/search.dart';
import 'package:diwan_next/core/sort.dart';
import 'package:diwan_next/core/stock.dart';
import 'package:diwan_next/data/image_store.dart';
import 'package:diwan_next/ui/screens/calc.dart' show syndBookText;
import 'package:flutter_test/flutter_test.dart';

final today = DateTime.utc(2026, 12, 26);

List<Map> load(String name) => (jsonDecode(File('test/golden/$name.json').readAsStringSync()) as List).cast<Map>();

Json obj(Object? m) => (jsonDecode(jsonEncode(m)) as Map).cast<String, dynamic>();

/// null and a missing key are the same (JSON drops `undefined`).
bool same(Object? a, Object? b) {
  if (a is num && b is num) return (a - b).abs() < 1e-9 || (a.isNaN && b.isNaN);
  if (a is num && a.isNaN) return b == null;
  if (a is Map && b is Map) return {...a.keys, ...b.keys}.every((k) => same(a[k], b[k]));
  if (a is List && b is List) return a.length == b.length && [for (var i = 0; i < a.length; i++) i].every((i) => same(a[i], b[i]));
  return a == b;
}

void check(String file, Object? Function(String fn, List a) run, {Set<String> skip = const {}}) {
  final cases = load(file).where((c) => !skip.contains(c['fn'])).toList();
  final failures = <String>[];
  for (final c in cases) {
    Object? got;
    try {
      got = run(c['fn'] as String, c['in'] as List);
    } catch (e, st) {
      got = 'threw $e ${st.toString().split('\n').take(3).join(' | ')}';
    }
    if (!same(got, c['out'])) failures.add('${c['fn']} ${jsonEncode(c['in'])}\n   web: ${jsonEncode(c['out'])}\n  dart: $got');
  }
  expect(failures.length, 0, reason: '${failures.length}/${cases.length} differ:\n${failures.take(12).join('\n')}');
}

void main() {
  test('at least 300 golden cases', () {
    final n = ['price', 'stock', 'display', 'search', 'barcode', 'discount', 'merge'].fold<int>(0, (s, f) => s + load(f).length);
    expect(n, greaterThanOrEqualTo(300));
  });

  test('price parity', () {
    check('price', (fn, a) => switch (fn) {
          'normPricingCfg' => normPricingCfg(a[0]),
          'syndBookText' => syndBookText(normPricingCfg(a[0])),
          'syndCalc' => syndCalc(a[0], normPricingCfg(a[1])),
          'markupCalc' => markupCalc(a[0], a[1], normPricingCfg(a[2])),
          'subPriceCalc' => subPriceCalc(a[0], a[1]),
          'subManualState' => subManualState(obj(a[0])),
          'subPriceOf' => subPriceOf(obj(a[0])),
          'btPartPrice' => btPartPrice(obj(a[0]), a[1]),
          _ => 'unknown',
        });
  });

  test('stock, batch and expiry parity', () {
    final products = (jsonDecode(File('test/golden/stock.json').readAsStringSync()) as List)
        .cast<Map>()
        .where((c) => c['fn'] == 'stockInfo')
        .map((c) => obj((c['in'] as List)[0]))
        .toList();
    check('stock', (fn, a) {
      switch (fn) {
        case 'normalizeStockFields':
          return normalizeStockFields(obj(a[0]));
        case 'stockInfo':
          final p = obj(a[0]);
          return {
            'in': isInStock(p),
            'low': isLowStock(p, 2),
            'min': getMinQty(p, 2),
            'label': stockLabel(p),
            'sc': subCountOf(p),
            'retail': hasRetail(p),
            'dates': getProductExpiryDates(p),
            'short': qtyShort(p),
          };
        case 'getBatches':
          return getBatches(obj(a[0]));
        case 'btDateOnly':
          return btDateOnly(obj(a[0]));
        case 'alertKinds':
          return alertKinds(obj(a[0]), const [1, 3, 6], 2, today);
        case 'btFmt':
          final p = obj(a[0]);
          // the app says «عبوة» where the web says «علبة» (the owner's choice)
          return [for (final b in getBatches(p)) btFmt(b, p).replaceAll('عبوة', 'علبة')];
        case 'getExpiryStatus':
          return getExpiryStatus(a[0], today);
        case 'expiryDaysOf':
          return expiryDaysOf(a[0], today);
        case 'btKey':
          return btKey(a[0], a[1]);
        case 'btKeyParts':
          return {'date': btDate(a[0] as String), 'pr': btPr(a[0] as String, {'pr': 250.4})};
        case 'getExpiringProducts':
          return [for (final x in getExpiringProducts(products.take(a[0] as int), today)) [x.product['id'], x.date, x.status['days']]];
      }
      return 'unknown';
    });
  });

  test('display parity', () {
    check('display', (fn, a) {
      switch (fn) {
        case 'fixMetaOrder':
          return fixMetaOrder(a[0]);
        case 'fmtNum':
          return fmtNum(a[0]);
        case 'display':
          final p = obj(a[0]);
          final f = Forms(a[1]);
          final b = f.badge(p);
          return {
            'badge': b.txt,
            'cls': b.cls,
            'form': f.dispForm(p),
            'pack': f.packLine(p),
            'name': f.dispName(p),
            'part': f.dispName(p, part: true),
            'size': subSizeOf(p),
            'type': subTypeOf(p),
          };
      }
      return 'unknown';
    });
  });

  test('search parity', () {
    final db = DrugDb(jsonDecode(File('assets/drugdb.json').readAsStringSync()) as Map);
    final products = [for (final p in load('search').first['out'] as List) obj(p)];
    final index = [for (final p in products) SearchIndex(p, db)];
    check('search', skip: {'products'}, (fn, a) {
      switch (fn) {
        case 'normSearch':
          return normSearch(a[0]);
        case 'editDistanceWithin':
          return editDistanceWithin(a[0] as String, a[1] as String, a[2] as int);
        case 'dhBaseKey':
          return dhBaseKey(a[0]);
        case 'indexAll':
          return SearchIndex(obj(a[0]), db).all;
        case 'search':
          final q = normSearch(a[0]);
          final tokens = q.isEmpty ? <String>[] : q.split(' ');
          final scored = <(Object?, int)>[];
          for (var i = 0; i < products.length; i++) {
            if (truthy(products[i]['arch'])) continue;
            final s = searchScore(index[i], q, tokens);
            if (s > 0) scored.add((products[i]['id'], s));
          }
          final ordered = tokens.isEmpty ? scored : stableSorted(scored, (x, y) => y.$2 - x.$2);
          return [for (final x in ordered) [x.$1, x.$2]];
      }
      return 'unknown';
    });
  });

  test('barcode parity', () {
    final products = [for (final p in load('barcode').first['out'] as List) obj(p)];
    final index = BarcodeIndex(products);
    check('barcode', skip: {'products'}, (fn, a) => switch (fn) {
          'cleanBarcode' => cleanBarcode(a[0]),
          'gtinOk' => gtinOk(a[0] as String),
          'parseGS1' => parseGS1(a[0]),
          'barcodeKeys' => barcodeKeys(a[0]).toList(),
          'findByBarcode' => index.find(a[0])?['id'],
          'gs1Exp' => gs1Exp(a[0]),
          'barcodesOf' => barcodesOf(obj(a[0])),
          _ => 'unknown',
        });
  });

  test('discount parity', () {
    check('discount', (fn, a) {
      if (fn == 'scLimit') {
        final p = obj(a[0]);
        return {'exact': scExact(p), 'limit': scLimitFor(p, scanCfg(a[1]))};
      }
      final r = scCalc(obj(a[0]), fromPct: a[1] == 'd', value: a[2] as String, owner: a[3] as bool, cfg: scanCfg(a[4]));
      return r == null ? null : {'cls': r.cls, 'msg': r.msg, 'line': r.line, 'det': r.details.join()};
    });
  });

  test('merge and sort parity', () {
    check('merge', (fn, a) {
      if (fn == 'sort') {
        final list = [for (final p in a[1] as List) obj(p)];
        return [for (final p in stableSorted(list, sorts[a[0] as String]!.cmp)) p['id']];
      }
      Map<String, Json> byId(Object? m) => {for (final e in (m as Map).entries) e.key as String: obj(e.value)};
      final pub = {for (final p in a[0] as List) '${(p as Map)['id']}': obj(p)};
      final out = mergeProducts(pub, byId(a[1]), byId(a[2]));
      return out;
    });
  });

  test('alternatives parity', () {
    final cases = load('alts');
    final products = [for (final p in cases.firstWhere((c) => c['fn'] == 'products')['out'] as List) obj(p)];
    check('alts', skip: {'products'}, (fn, a) {
      if (fn == 'ingredientKey') return ingredientKey(a[0]);
      final p = products.firstWhere((x) => x['id'] == a[0]);
      return [for (final x in getAlternatives(p, products)) x['id']];
    });
  });

  test('images come from the Pages address with the exact letter case', () {
    final repo = RegExp(r'GITHUB_REPO = "([^"]+)"').firstMatch(File('../data.js').readAsStringSync())![1];
    expect(webBase, endsWith('.github.io/$repo/'));
  });

  test('search stays fast on 3000 items', () {
    final db = DrugDb(jsonDecode(File('assets/drugdb.json').readAsStringSync()) as Map);
    final base = [for (final p in load('search').first['out'] as List) obj(p)];
    final index = [for (var i = 0; i < 3000; i++) SearchIndex(base[i % base.length], db)];
    final watch = Stopwatch()..start();
    const queries = ['p', 'pan', 'panadol', 'augmantin', 'واقي الشمس', 'moisturiser', 'zzzzzzzz'];
    for (final query in queries) {
      final q = normSearch(query);
      for (final x in index) {
        searchScore(x, q, q.split(' '));
      }
    }
    final perKey = watch.elapsedMilliseconds / queries.length;
    // ignore: avoid_print
    print('search: ${perKey.toStringAsFixed(1)} ms per keystroke on 3000 items (CI, unoptimised)');
    expect(perKey, lessThan(400));
  });
}
