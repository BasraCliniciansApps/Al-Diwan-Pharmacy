// Selling must write exactly what the web writes (test/golden/sale.json is
// recorded from the real web functions by tool/gen_sale_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/display.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/merge.dart';
import 'package:diwan_next/core/sale/apply.dart';
import 'package:diwan_next/core/sale/bill.dart';
import 'package:diwan_next/core/sale/cart.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:flutter_test/flutter_test.dart';

Object? _canon(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((k) => '$k').toList()..sort();
    return {for (final k in keys) k: _canon(v[k])};
  }
  if (v is List) return [for (final x in v) _canon(x)];
  return v;
}

/// Text form: also catches 5.0 written where the web writes 5.
String canon(Object? v) => jsonEncode(_canon(v));

final _time = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z$');
Object? scrub(Object? v) {
  if (v is String) return _time.hasMatch(v) ? '<t>' : v;
  if (v is List) return [for (final x in v) scrub(x)];
  if (v is Map) return <String, dynamic>{for (final e in v.entries) '${e.key}': scrub(e.value)};
  return v;
}

void main() {
  final file = jsonDecode(File('test/golden/sale.json').readAsStringSync()) as Map;
  final now = DateTime.parse(file['now'] as String);
  final forms = Forms();
  final seed = (file['products'] as List).cast<Map>();

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    test('sale: ${c['name']}', () {
      final who = c['who'] as Map;
      final owner = who['role'] == 'owner';
      final perms = {for (final k in (who['perms'] as Map).keys) '$k'};
      final stocks = <int, Json>{for (final p in seed) (p['pub']['id'] as num).toInt(): Map<String, dynamic>.from(p['stock'] as Map)};
      Json? product(int id) {
        final p = seed.where((p) => p['pub']['id'] == id).firstOrNull;
        if (p == null) return null;
        return mergeProduct(Map<String, dynamic>.from(p['pub'] as Map), stocks[id], owner && p['cost'] != null ? Map<String, dynamic>.from(p['cost'] as Map) : null);
      }

      final bill = Bill();
      final env = SaleEnv(product: product, today: now, dispName: (p, part) => forms.dispName(p, part: part), owner: owner, perms: perms, setupMode: c['setupMode'] == true);
      final cart = Cart(bill, env);
      for (final List op in (c['ops'] as List).cast<List>()) {
        switch (op[0] as String) {
          case 'add':
            cart.add(op[1] as int, op[2] as String, op[3] as num);
          case 'setQty':
            cart.setQty(op[1] as int, op[2] as String, op[3]);
          case 'step':
            cart.step(op[1] as int, op[2] as String, op[3] as int);
          case 'setUnit':
            cart.setUnit(op[1] as int, op[2] as String, op[3] as String);
          case 'batchStep':
            cart.batchStep(op[1] as int, op[2] as String, op[3] as int, op[4] as int);
          case 'discount':
            cart.setDiscount(op[1] as num);
          case 'round':
            cart.roundToggle();
        }
      }
      final expectedCart = c['cart'] as Map;
      expect(canon([for (final it in bill.items) it.toJson()]), canon(expectedCart['items']), reason: 'cart lines');
      expect(bill.discount, expectedCart['discount'], reason: 'discount');
      if (c['empty'] == true || c['refused'] == true) return;

      final fields = c['fields'] as Map;
      bill
        ..customer = str(fields['customer'])
        ..doctor = str(fields['doctor'])
        ..notes = str(fields['notes'])
        ..paid = str(fields['paid']);
      final actor = Actor(uid: who['uid'] as String, owner: owner, name: who['name'] as String, email: '${who['key']}@demo.invalid', perms: perms);
      final no = c['sale']['no'] as String;
      final sale = buildSale(bill: bill, env: env, actor: actor, rawStock: (id) => stocks[id], invId: '<inv>', no: no, now: now);
      void compare(SaleDocs docs, List expected, String what) {
        final got = <Map>[];
        final hasMove = expected.any((w) => (w['path'] as String).startsWith('pharmacy_moves/'));
        for (final chunk in docs.chunks) {
          expect(chunk.writes.last['path'], chunk.move, reason: 'the move guards its chunk');
          expect((chunk.writes.where((w) => (w['path'] as String).startsWith('pharmacy_products/')).length), lessThanOrEqualTo(15));
          for (final w in chunk.writes) {
            final path = w['path'] as String;
            final data = Map<String, dynamic>.from(w['data'] as Map);
            // server stamp on every product, stock and invoice write, nowhere else
            final stamped = path.startsWith('pharmacy_products/') || path.startsWith('pharmacy_stock/') || path.startsWith('pharmacy_invoices/');
            expect(data.remove('_su'), stamped ? serverTs : null, reason: path);
            if (!hasMove && path.startsWith('pharmacy_moves/')) {
              // nothing deducted: the web writes no move, we keep one as the resend guard
              expect(data['lines'], isEmpty);
              continue;
            }
            if (path.startsWith('pharmacy_stock/') && data.isEmpty) continue;
            got.add({'m': w['m'], 'path': path, 'data': scrub(data)});
          }
        }
        List<String> sorted(Iterable l) => [for (final w in l) canon(w)]..sort();
        expect(sorted(got), sorted(expected), reason: what);
      }

      compare(sale, c['sale']['writes'] as List, 'sale writes');

      // apply the sale to the stock documents, then cancel it
      void applyStock(SaleDocs docs) {
        for (final chunk in docs.chunks) {
          for (final w in chunk.writes) {
            final path = w['path'] as String;
            if (!path.startsWith('pharmacy_stock/')) continue;
            final id = int.parse(path.split('/')[1]);
            stocks[id] = applyWrite(stocks[id], w);
          }
        }
      }

      applyStock(sale);
      expect(canon({for (final e in stocks.entries) '${e.key}': e.value}), canon(c['stockAfter']), reason: 'stock after the sale');
      final cancel = buildCancel(invoice: sale.invoice, product: product, actor: actor, rawStock: (id) => stocks[id], now: now);
      compare(cancel, c['cancel']['writes'] as List, 'cancel writes');
      applyStock(cancel);
      expect(canon({for (final e in stocks.entries) '${e.key}': e.value}), canon(c['stockFinal']), reason: 'stock after the cancel');
    });
  }

  test('doctor name', () {
    for (final (v, out) in [('', ''), ('د', ''), ('سامي', 'د. سامي'), ('دكتور  علي', 'د. علي'), ('الدكتور علي', 'د. علي'), ('Dr. Ali', 'د. Ali'), ('د.منى', 'د. منى')]) {
      expect(fmtDoctor(v), out, reason: v);
    }
  });
}
