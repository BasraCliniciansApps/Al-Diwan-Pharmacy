import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/pulls.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> list(String no, String supplier, String date, List<(int, int)> items, [Map<String, dynamic> more = const {}]) => {
        'id': 'pu$no',
        'supplier': supplier,
        'no': no,
        'date': date,
        'items': [for (final (pid, qty) in items) {'pid': pid, 'qty': qty, 'bonus': 9}],
        ...more,
      };
  final d = PurData(suppliers: const [], ledger: const [], purchases: [
    list('1', 'Beta', '2026-02-01', [(1, 4), (2, 1)]),
    list('2', 'Alpha', '2025-05-01', [(1, 10)]),
    list('3', 'Alpha', '2026-03-01', [(1, 2), (3, 0)]),
    list('4', 'Alpha', '2026-04-01', [(1, 50)], {'cancelled': true}),
    list('5', 'Alpha', '2026-04-02', [(1, 50)], {'gift': true}),
  ]);
  final byId = <int, Map<String, dynamic>>{
    1: {'id': 1, 'name': 'Zed', 'brand': 'Acme'},
    2: {'id': 2, 'name': 'Ace', 'brand': 'Acme '},
    3: {'id': 3, 'name': 'Other', 'brand': ''},
  };
  String name(Map<String, dynamic> p) => str(p['name']);

  test('years, companies and a company\'s items', () {
    expect(pullYears(d), ['2026', '2025']);
    expect(pullBrands(d, byId), ['Acme']);
    expect(pullItems(d, byId, 'Acme', name).map((x) => x.name), ['Ace', 'Zed']);
  });

  test('many rows that tie keep the lists\' order', () {
    final many = PurData(suppliers: const [], ledger: const [], purchases: [for (var i = 0; i < 40; i++) list('$i', 'Alpha', '2026-01-01', [(1, 1)])]);
    expect([for (final r in pullRows(many, byId, {1}, '', name)) r.no], [for (var i = 0; i < 40; i++) '$i']);
  });

  test('rows: bought quantity only, no cancelled or gift lists, by year', () {
    final rows = pullRows(d, byId, {1}, '2026', name);
    expect([for (final r in rows) (r.sup, r.no, r.qty)], [('Alpha', '3', 2), ('Beta', '1', 4)]);
    expect(pullRows(d, byId, {1}, '', name).fold<int>(0, (t, r) => t + r.qty), 16);
    expect([for (final x in pullBySupplier(pullRows(d, byId, {1}, '', name))) (x.sup, x.lists, x.qty)], [('Alpha', 2, 12), ('Beta', 1, 4)]);
  });
}
