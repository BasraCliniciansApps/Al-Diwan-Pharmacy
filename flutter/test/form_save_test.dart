// What one save of «تعديل الصنف» writes.
import 'package:diwan_next/core/pricing.dart' show defaultPricing, normPricingCfg;
import 'package:diwan_next/core/sale/writes.dart' show Chunk;
import 'package:diwan_next/core/stock_edit.dart';
import 'package:diwan_next/data/cloud_writer.dart' show checkCostWrite;
import 'package:flutter_test/flutter_test.dart';

final pub = {'id': 5, 'name': 'Drug', 'price': 1000, 'pricing': 'manual', 'inStock': true, 'barcodes': <String>[]};
final stock = {'id': 5, 'qty': 4, 'loose': 0, 'counted': true, 'bt': {'2027-05': {'q': 4, 'l': 0}}, 'expiryDates': ['2027-05'], 'expiryDate': '2027-05'};

Chunk build(Map<String, dynamic> edit, {bool split = true, bool owner = true, Map<String, dynamic>? s}) => buildStockChunk(pub: pub, stock: s ?? stock, intent: {
      'type': 'form', 'pid': 5, 'key': 'cabc', 'ts': '2027-01-01T00:00:00.000Z', 'mt': 1, 'by': 'x', 'uid': 'u', 'email': 'a@b.c',
      'edit': edit,
      'ctx': {'owner': owner, 'split': split, 'cost': split ? {'id': 5, 'costPrice': 600} : null, 'scan': <String, dynamic>{}, 'pricing': normPricingCfg(defaultPricing())},
    });

Map? data(Chunk c, String prefix) {
  for (final w in c.writes) {
    if ((w['path'] as String).startsWith(prefix)) return w['data'] as Map;
  }
  return null;
}

void main() {
  test('words alone: no stock, no cost, no move', () {
    final c = build({'fields': {'name': 'New'}});
    expect(data(c, 'pharmacy_products/')!['name'], 'New');
    expect((data(c, 'pharmacy_stock/'), data(c, 'pharmacy_cost/'), data(c, 'pharmacy_moves/')), (null, null, null));
  });

  test('a batch count goes up as a difference, with its move', () {
    final c = build({'rows': [{'e': '2027-05', 'q': 6, 'l': 0}]});
    expect('${data(c, 'pharmacy_stock/')!['qty']}', contains('2'));
    expect(data(c, 'pharmacy_moves/'), isNotNull);
    expect(data(c, 'pharmacy_cost/'), isNull);
  });

  test('all batches set to nothing leave none', () {
    final c = build({'rows': [{'e': '2027-05', 'q': 0, 'l': 0}]});
    expect('${data(c, 'pharmacy_stock/')!['qty']}', contains('-4'));
  });

  test('a typed count against numbered batches is refused', () {
    expect(() => build({'qty': 9, 'rows': [{'e': '2027-05', 'q': 4, 'l': 0}]}), throwsA(isA<StockBlocked>()));
  });

  test('a percentage price: worked out, cost in its own document', () {
    final c = build({'mode': 'percent', 'markup': 100});
    expect(data(c, 'pharmacy_products/')!['price'], greaterThanOrEqualTo(1200));
    final cost = c.writes.firstWhere((w) => (w['path'] as String).startsWith('pharmacy_cost/'));
    checkCostWrite(cost);
    expect((cost['data'] as Map)['markupPct'], 100);
    expect(data(c, 'pharmacy_stock/'), isNull);
  });

  test('the cost is the manager’s, and nothing else may be written to its document', () {
    expect(() => build({'cost': 5}, owner: false), throwsA(isA<StockBlocked>()));
    expect(() => checkCostWrite({'m': 'set', 'path': 'pharmacy_cost/5', 'data': {'id': 5}}), throwsArgumentError);
    expect(() => checkCostWrite({'m': 'setMerge', 'path': 'pharmacy_cost/_meta', 'data': {'id': 5}}), throwsArgumentError);
    expect(() => checkCostWrite({'m': 'setMerge', 'path': 'pharmacy_cost/5', 'data': {'on': false}}), throwsArgumentError);
  });
}
