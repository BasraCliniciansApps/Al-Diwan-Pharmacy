import 'package:diwan_next/core/count_cost.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final items = {
    1: {'price': 1300, 'costPrice': 900, 'subCount': 3, 'subPrice': 500, 'qty': 2, 'loose': 1},
    2: {'price': 2600, 'qty': 4},
  };

  test('a list: boxes and parts at cost, the item with no cost estimated', () {
    final c = listCost([
      {'pid': 1, 'unit': 'pack', 'cnt': '2'},
      {'pid': 1, 'unit': 'part', 'cnt': '1'},
      {'pid': 2, 'unit': 'pack', 'cnt': '1'},
      {'pid': 2, 'unit': 'pack', 'cnt': ''},
    ], (id) => items[id], 0.30);
    expect([c.value.round(), c.guessed.round(), c.noCost], [1800 + 300 + 2000, 2000, 1]);
  });

  test('the stock now, and a snapshot', () {
    final now = stockCost(items.values, 0.30);
    expect([now.value.round(), now.noCost], [2100 + 8000, 1]);
    final snap = snapCost({'cost': 2100, 'saleAll': 5000, 'saleCosted': 2400, 'noCost': 1}, 0.30);
    expect([snap.value.round(), snap.guessed.round()], [4100, 2000]);
  });

  test('the count nearest the year end: a snapshot before a list', () {
    final lists = [{'id': 'l', 'date': '2026-12-31'}];
    expect(yearEndCount(2026, const [], lists), 'list:l');
    expect(yearEndCount(2026, [{'id': 's', 'date': '2027-01-01'}], lists), 'snap:s');
    expect(yearEndCount(2025, const [], lists), isNull);
  });
}
