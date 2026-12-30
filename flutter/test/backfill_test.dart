import 'package:diwan_next/core/backfill.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const owner = Role(uid: ownerUid, owner: true);
  Map<String, dynamic> list(String id, String date, num cost, String expiry, {bool cancelled = false}) => {
        'id': id,
        'supplier': 'S$id',
        'no': id,
        'date': date,
        'cancelled': cancelled,
        'items': [
          {'pid': 7, 'qty': 2, 'cost': cost, 'expiry': expiry}
        ],
      };
  final d = PurData(suppliers: const [], ledger: const [], purchases: [
    list('pu1', '2026-03-01', 100, '2027-05'),
    list('pu2', '2026-06-01', 120, '2028-01'),
    list('pu3', '2026-07-01', 999, '2029-01', cancelled: true),
    list('pu4', '2024-01-01', 50, '2030-01'),
  ]);
  final today = DateTime(2026, 12, 30);
  Map<String, Map<String, dynamic>?> docs() => {
        'pharmacy_products/7': {'id': 7, 'name': 'A', 'price': 250, 'inStock': true},
        'pharmacy_stock/7': {'id': 7, 'qty': 9, 'costPrice': 100, 'expiryDates': ['2027-05'], 'expiryDate': '2027-05'},
        'pharmacy_cost/7': null,
      };
  List<Backfill> plan() => backfillPlan(d, [{'id': 7, 'name': 'A', 'costPrice': 100, 'expiryDates': ['2027-05']}], today: today);

  test('the newest live list wins; only its recent, unexpired dates are added', () {
    final b = plan().single;
    expect((b.cost, b.last['no']), (120.0, 'pu2'));
    expect(b.expiries, ['2027-05', '2028-01']);
    expect(b.changes, ['آخر مذخر', 'سعر الشراء', 'تاريخ النفاذ']);
  });

  test('written: cost, last purchase and dates; never a quantity; the guard takes it', () {
    final w = planBackfill(plan(), mt: 1, mtSet: true)(docs());
    checkBackfillChange(owner, w, docs());
    final stock = w.singleWhere((Map<String, dynamic> x) => x['path'] == 'pharmacy_stock/7')['data'] as Map;
    expect((stock['costPrice'], stock.containsKey('qty'), stock.containsKey('loose')), (120, false, false));
    expect(stock['expiryDates'], ['2027-05', '2028-01']);
  });

  test('refused: a quantity, a price, a delete, a new document, another account', () {
    void no(Map<String, dynamic> w, [Role by = owner]) => expect(() => checkBackfillChange(by, [w], docs()), throwsArgumentError);
    Map<String, dynamic> w(String path, Map<String, dynamic> data, [String m = 'setMerge']) => {'m': m, 'path': path, 'data': data};
    no(w('pharmacy_stock/7', {'id': 7, 'qty': 1}));
    no(w('pharmacy_products/7', {'price': 1}, 'update'));
    no(w('pharmacy_stock/7', {'id': 7}, 'delete'));
    no(w('pharmacy_stock/8', {'id': 8, 'costPrice': 1}));
    no(w('pharmacy_cost/7', {'id': 7, 'costPrice': 1}));
    no(w('pharmacy_stock/7', {'id': 7, 'costPrice': 0}));
    no(w('pharmacy_purchases/pu1', {'supplier': 'x'}, 'update'));
    no(w('pharmacy_stock/7', {'id': 7, 'costPrice': 1}), const Role(uid: 'x', owner: true));
  });
}
