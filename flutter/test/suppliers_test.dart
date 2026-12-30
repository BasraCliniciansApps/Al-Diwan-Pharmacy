import 'package:diwan_next/core/purchases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> list(String id, String supplier, String date, num cost, {Map<String, dynamic> more = const {}}) => {
        'id': id,
        'supplier': supplier,
        'no': id,
        'date': date,
        'items': [
          {'pid': 7, 'qty': 2, 'cost': cost}
        ],
        ...more,
      };

  final d = PurData(suppliers: [
    {'id': 's1', 'name': 'Alpha', 'phone': '0770', 'closed': true}
  ], ledger: const [], purchases: [
    list('pu1', 'Alpha', '2026-01-01', 100),
    list('pu2', 'alpha ', '2026-03-01', 90, more: {'paid': 50}),
    list('pu3', 'Beta', '2026-02-01', 80),
    list('pu4', 'Beta', '2026-04-01', 10, more: {'cancelled': true}),
    list('pu5', 'Gamma', '2026-05-01', 5, more: {'bonusOnly': true}),
  ]);

  test('supplierCards: lists, total and owed, cancelled ones left out', () {
    final [a, b] = supplierCards(d, ['Alpha', 'Beta']);
    expect((a.lists, a.net, a.owed, a.phone, a.closed), (2, 380.0, 330.0, '0770', true));
    expect((b.lists, b.net, b.owed, b.closed), (1, 160.0, 160.0, false));
  });

  test('purchasePrices: the latest price of each, cheapest first; no cancelled or bonus lists', () {
    expect([for (final r in purchasePrices(d, '7')) (r.name.trim().toLowerCase(), r.cost, r.date, r.times)], [('beta', 80.0, '2026-02-01', 1), ('alpha', 90.0, '2026-03-01', 2)]);
    expect(purchasePrices(d, '8'), isEmpty);
  });
}
