// «مسدَّد للمذاخر» against the real web form (tool/gen_supplier_pay_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/supplier_pay.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:flutter_test/flutter_test.dart';

/// The fields as a person types them, the discount following as on screen.
({String net, String pct, String disc, bool manual}) typed(List<dynamic> steps) {
  var net = '', pct = '', disc = '';
  var manual = false;
  for (final s in steps) {
    final [field as String, value as String] = s as List;
    if (field == 'swPG') net = value;
    if (field == 'swPP') {
      pct = value;
      manual = false;
    }
    if (field == 'swPD') {
      disc = value;
      manual = true;
    }
    if (!manual) {
      final m = supplierPayMath(net: net, pct: pct);
      disc = m != null && m.disc > 0 ? jsStr(tidy(m.disc)) : '';
    }
  }
  return (net: net, pct: pct, disc: disc, manual: manual);
}

void main() {
  final cases = (jsonDecode(File('test/golden/supplier_pay.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final now = DateTime.parse('2026-12-26T09:00:00.000Z');

  for (final c in cases) {
    test('same record as the web: ${c['name']}', () {
      final t = typed(c['type'] as List);
      final math = supplierPayMath(net: t.net, pct: t.pct, disc: t.disc, manual: t.manual)!;
      final web = Map<String, dynamic>.of((c['doc'] as Map).cast<String, dynamic>())..remove('_su');
      final mine = buildSupplierPay(
          id: web['id'] as String, now: now, supplier: c['supplier'] as String, date: c['date'] as String, math: math, by: c['by'] as String, no: c['no'] as String, note: c['note'] as String, stmt: c['stmt'] as bool);
      expect(mine, web);
      expect(c['path'], 'pharmacy_ledger/${mine['id']}');
      expect(fmtNum(math.gross), (c['shown'] as Map)['gross']);
      expect(() => checkSupplierPay(Role.owner(ownerUid), mine), returnsNormally);
    });
  }

  test('typed digits may be Arabic; no amount, no record', () {
    expect(supplierPayMath(net: '٩٧٠٠٠', pct: '٣')!.gross, 100000);
    for (final bad in ['', '0', '-5', 'x']) {
      expect(supplierPayMath(net: bad), isNull, reason: bad);
    }
  });

  test('an id is «lg», the time and up to three digits', () {
    expect(newLedgerId(now), matches(RegExp(r'^lg' '${now.millisecondsSinceEpoch}' r'\d{1,3}$')));
  });

  test('only the manager, a new payment, these fields', () {
    final ok = buildSupplierPay(id: newLedgerId(now), now: now, supplier: 'Sample Store', date: '2026-12-26', math: supplierPayMath(net: '100')!, by: 'me');
    for (final by in [const Role(uid: 'b1', perms: {'purchases': true}), const Role(uid: 's1', owner: true)]) {
      expect(() => checkSupplierPay(by, ok), throwsArgumentError);
    }
    for (final bad in <Map<String, dynamic>>[
      {'kind': 'ret'},
      {'kind': 'close'},
      {'id': '_settings'},
      {'id': 'pu123'},
      {'id': 'lg1/../x'},
      {'del': true},
      {'supplier': ' '},
      {'date': '26/12/2026'},
      {'gross': 101},
      {'net': 0, 'gross': 0},
      {'by': 'x'},
    ]) {
      expect(() => checkSupplierPay(Role.owner(ownerUid), {...ok, ...bad}), throwsArgumentError, reason: '$bad');
    }
    expect(() => checkSupplierPay(Role.owner(ownerUid), Map.of(ok)..remove('note')), throwsArgumentError);
    expect(() => checkWritePath('pharmacy_ledger/${ok['id']}'), throwsArgumentError, reason: 'no batch or edit writes the ledger');
  });
}
