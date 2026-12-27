// The printed text equals what the real web prints (tool/gen_receipt_golden.js).
import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/print/document.dart';
import 'package:diwan_next/core/print/words.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final g = jsonDecode(File('test/golden/receipt.json').readAsStringSync()) as Map<String, dynamic>;
  final products = {for (final p in g['products'] as List) (p as Map)['id'] as int: p.cast<String, dynamic>()};
  // the golden's header line carries the row flag only for the receipt
  String plain(Block b) => b.kind == 'tr' && b.bold ? b.line.substring(0, b.line.length - '|bold'.length) : b.line;

  for (final e in (g['cases'] as Map<String, dynamic>).entries) {
    test('printed text: ${e.key}', () {
      final c = e.value as Map<String, dynamic>;
      final invoice = (c['invoice'] as Map).cast<String, dynamic>();
      final meta = InvMeta.of(c['meta']);
      expect([for (final b in thermalDoc(invoice, meta, (id) => products[id], now: DateTime.utc(2026, 12, 26, 9), local: (d) => d)) b.line], c['thermal']);
      expect([for (final b in a4Doc(invoice, meta, (id) => products[id])) b.line], c['a4']);
    });
  }

  test('statement text and file name', () {
    final s = g['statement'] as Map<String, dynamic>;
    final invoices = [for (final x in s['invoices'] as List) (x as Map).cast<String, dynamic>()];
    final group = cuGroups(invoices).values.single;
    final doc = statementDoc(group, InvMeta.of(g['meta']), today: '2026-12-26');
    expect([for (final b in doc) plain(b)], s['lines']);
    expect(s['fileName'], 'customer-statement-2026-12-26');
  });

  test('amount in words and Code 128 bars', () {
    for (final w in g['words'] as List) {
      expect(numberToArabicWords((w as List)[0] as num), w[1], reason: '${w[0]}');
    }
    for (final c in g['codes'] as List) {
      final want = (c as List)[1] as Map;
      expect(code128Bits('${c[0]}'), want['bits'], reason: '${c[0]}');
      expect(barcodeQuiet, want['quiet']);
    }
  });

  test('the default phone is the web\'s', () {
    final w = RegExp(r'PHARMACY_WHATSAPP\s*=\s*"(\d+)"').firstMatch(File('../data.js').readAsStringSync())!.group(1)!.replaceFirst(RegExp('^964'), '0');
    expect(InvMeta.defaultPhone, w.length == 11 ? '${w.substring(0, 4)} ${w.substring(4, 7)} ${w.substring(7)}' : w);
    expect(fmtNum(999.5), '999.5');
  });
}
