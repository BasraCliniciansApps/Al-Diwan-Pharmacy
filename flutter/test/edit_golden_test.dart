// Editing an issued invoice must write what the web writes
// (test/golden/edit.json is recorded from the real web functions by
// tool/gen_edit_golden.js).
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

String canon(Object? v) => jsonEncode(_canon(v));

final _time = RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?Z$');
Object? scrub(Object? v) {
  if (v is String) return _time.hasMatch(v) ? '<t>' : v;
  if (v is List) return [for (final x in v) scrub(x)];
  if (v is Map) return <String, dynamic>{for (final e in v.entries) '${e.key}': scrub(e.value)};
  return v;
}

void main() {
  final file = jsonDecode(File('test/golden/edit.json').readAsStringSync()) as Map;
  final now = DateTime.parse(file['now'] as String);
  final forms = Forms();
  final seed = (file['products'] as List).cast<Map>();

  for (final Map c in (file['cases'] as List).cast<Map>()) {
    test('edit: ${c['name']}', () {
      final who = c['who'] as Map;
      final owner = who['role'] == 'owner';
      final perms = {for (final k in (who['perms'] as Map).keys) '$k'};
      final stocks = <int, Json>{for (final e in (c['stockBefore'] as Map).entries) intOf(e.key): Map<String, dynamic>.from(e.value as Map)};
      Json? product(int id) {
        final p = seed.where((p) => p['pub']['id'] == id).firstOrNull;
        if (p == null) return null;
        final changed = (c['newCosts'] as Map)['$id'];
        final cost = changed != null ? <String, dynamic>{'id': id, 'costPrice': changed} : (p['cost'] == null ? null : Map<String, dynamic>.from(p['cost'] as Map));
        return mergeProduct(Map<String, dynamic>.from(p['pub'] as Map), stocks[id], owner ? cost : null);
      }

      final invoice = Map<String, dynamic>.from(c['invoice'] as Map);
      final record = c['record'] as Map;
      final env = SaleEnv(product: product, today: now, dispName: (p, part) => forms.dispName(p, part: part), owner: owner, perms: perms, setupMode: c['setupMode'] == true);

      /// Every field the web changed is in [change], with the web's value.
      void sameRecord(Json change) {
        const stamps = ['editedAt', '_u', 'editing'];
        for (final k in {...invoice.keys, ...record.keys.map((k) => '$k')}) {
          if (stamps.contains(k) || canon(invoice[k]) == canon(record[k])) continue;
          expect(change.containsKey(k), isTrue, reason: 'the web changed $k');
        }
        for (final e in change.entries) {
          if (!stamps.contains(e.key)) expect(canon(scrub(e.value)), canon(record[e.key]), reason: e.key);
        }
        expect(change['editedAt'], isNotNull);
      }

      if (c['form'] != null) {
        final f = (c['form'] as Map).cast<String, String>();
        final form = DataForm.of(invoice);
        form
          ..to = f['qeTo'] ?? form.to
          ..customer = f['qeCu'] ?? form.customer
          ..doctor = f['qeDo'] ?? form.doctor
          ..notes = f['qeNo'] ?? form.notes
          ..date = f['qeDt'] ?? form.date
          ..discount = f['qeDi'] ?? form.discount
          ..paid = f['qePa'] ?? form.paid;
        sameRecord(buildDataEdit(invoice: invoice, form: form, env: env, now: now));
        expect(c['writes'], isEmpty, reason: 'a data edit touches no stock');
        return;
      }

      final bill = billOfInvoice(invoice);
      final cart = Cart(bill, env.copyWith(restore: deductedOf(invoice)));
      for (final List op in (c['ops'] as List).cast<List>()) {
        switch (op[0] as String) {
          case 'add':
            cart.add(op[1] as int, op[2] as String, op[3] as num);
          case 'setQty':
            cart.setQty(op[1] as int, op[2] as String, op[3]);
          case 'setUnit':
            cart.setUnit(op[1] as int, op[2] as String, op[3] as String);
          case 'batchStep':
            cart.batchStep(op[1] as int, op[2] as String, op[3] as int, op[4] as int);
          case 'del':
            bill.items.removeWhere((it) => it.pid == op[1]);
          case 'discount':
            cart.setDiscount(op[1] as num);
        }
      }
      final fields = c['fields'] as Map;
      if (fields['doctor'] != null) bill.doctor = str(fields['doctor']);
      if (fields['notes'] != null) bill.notes = str(fields['notes']);

      final actor = Actor(uid: who['uid'] as String, owner: owner, name: who['name'] as String, email: '${who['key']}@demo.invalid', perms: perms);
      final edit = buildItemEdit(invoice: {...invoice, 'id': '<inv>'}, bill: bill, env: env, actor: actor, rawStock: (id) => stocks[id], now: now);
      sameRecord(edit.change);

      // The web shares the batch map between the product and its copy of the
      // server's stock, so it also deletes keys that are only in the restore
      // hints and not on the server: a delete of nothing. We leave those out.
      final expected = [
        for (final w in (c['writes'] as List).cast<Map>())
          if ((w['path'] as String).startsWith('pharmacy_stock/') && (w['data'] as Map)['bt'] is Map)
            {
              ...w,
              'data': {
                ...w['data'] as Map,
                'bt': {
                  for (final b in ((w['data'] as Map)['bt'] as Map).entries)
                    if (!(b.value is Map && (b.value as Map).containsKey(r'$del')) || (stocks[intOf((w['path'] as String).split('/')[1])]!['bt'] as Map?)?.containsKey(b.key) == true) b.key: b.value
                }
              }
            }
          else
            w
      ];
      final hasMove = expected.any((w) => (w['path'] as String).startsWith('pharmacy_moves/'));
      final got = <Map>[];
      expect(edit.writes.first['path'], 'pharmacy_invoices/<inv>');
      expect(edit.writes.first['m'], 'update');
      for (final chunk in edit.chunks) {
        expect(chunk.writes.last['path'], chunk.move);
        for (final w in chunk.writes) {
          final path = w['path'] as String;
          final data = Map<String, dynamic>.from(w['data'] as Map);
          final stamped = path.startsWith('pharmacy_products/') || path.startsWith('pharmacy_stock/') || path.startsWith('pharmacy_invoices/');
          expect(data.remove('_su'), stamped ? serverTs : null, reason: path);
          if (path.startsWith('pharmacy_invoices/')) continue;
          if (!hasMove && path.startsWith('pharmacy_moves/')) {
            expect(data['lines'], isEmpty);
            continue;
          }
          if (path.startsWith('pharmacy_stock/') && data.isEmpty) continue;
          got.add({'m': w['m'], 'path': path, 'data': scrub(data)});
        }
      }
      List<String> sorted(Iterable l) => [for (final w in l) canon(w)]..sort();
      expect(sorted(got), sorted(expected), reason: 'writes');
      expect(edit.chunks.first.move, startsWith('pharmacy_moves/${editKey('<inv>', now)}'));

      for (final w in edit.writes) {
        final path = w['path'] as String;
        if (!path.startsWith('pharmacy_stock/')) continue;
        final id = int.parse(path.split('/')[1]);
        stocks[id] = applyWrite(stocks[id], w);
      }
      expect(canon({for (final e in stocks.entries) '${e.key}': e.value}), canon(c['stockAfter']), reason: 'stock after the edit');
    });
  }
}
