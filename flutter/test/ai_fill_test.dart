import 'dart:convert';
import 'dart:io';

import 'package:diwan_next/core/ai_fill.dart';
import 'package:diwan_next/data/openai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an invoice read by the model comes out as the phone reader gives it', () {
    final res = invoiceRead({
      'lines': [
        {'name': 'Panadol 500mg 24 tab', 'qty': 10, 'bonus': 1, 'price': '2,000', 'total': 20000, 'expiry': '2028-03'},
        {'name': 'Wrong sum', 'qty': 2, 'price': 1000, 'total': 5000, 'expiry': 'soon'},
        {'name': '', 'qty': 3, 'price': 100},
      ],
      'invoice_total': 25000,
    });
    final rows = (res['rows'] as List).cast<Map>();
    expect(rows.length, 2);
    expect([rows[0]['qty'], rows[0]['price'], rows[0]['bonus'], rows[0]['expiry'], rows[0]['uncertain']], [10, 2000, 1, '2028-03', false]);
    expect([rows[1]['expiry'], rows[1]['uncertain']], ['', true]);
    expect((res['totals'] as Map)['nums'], [25000]);
  });

  test('the phone alone: a date only beside EXP, and no name from a strength', () {
    final products = [<String, dynamic>{'brand': 'ISISPHARMA'}];
    final r = fromPackText('ISISPHARMA Teen Derm 0.5% 150 ml MFG 01/2026 EXP 05/11/2028', products: products, why: 'x');
    expect([r.brand, r.strength, r.meta, r.expiry, r.name], ['ISISPHARMA', '0.5%', '150 ml', '2028-11', '']);
    expect(fromPackText('MFG 01/2026', products: products, why: 'x').expiry, '');
  });

  test('the model picks a form, and a category brings its department', () {
    final r = normalizeAi({'suggested': {'form_id': 'gel', 'department': 'nowhere', 'category': 'Acne'}},
        departments: {'Skin': ['Acne']}, forms: [('gel', 'جل')], products: const []);
    expect([r.form, r.department, r.category], ['gel', 'Skin', 'Acne']);
  });

  test('no credit is told apart from no network, and the key is not in the body', () async {
    final real = openAiSend;
    addTearDown(() => openAiSend = real);
    openAiSend = (key, body) async {
      expect(body.contains(key), false);
      return (status: 429, body: jsonEncode({'error': {'code': 'insufficient_quota'}}));
    };
    await expectLater(askOpenAi(key: 'sk-test-only', prompt: 'p'), throwsA(isA<AiError>().having((e) => e.status, 'status', 429)));
    openAiSend = (key, body) async => throw const SocketException('off');
    await expectLater(askOpenAi(key: 'sk-test-only', prompt: 'p'), throwsA(isA<AiError>().having((e) => e.status, 'status', -1)));
  });
}
