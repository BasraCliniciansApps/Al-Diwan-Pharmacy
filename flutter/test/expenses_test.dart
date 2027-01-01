// «المصروفات»: what a period adds up to, and the screen reads and never writes.
import 'package:diwan_next/core/expenses.dart';
import 'package:flutter_test/flutter_test.dart';

const all = [
  {'id': 'a', 'date': '2026-12-01', 'cat': 'إيجار', 'amount': 750000},
  {'id': 'b', 'date': '2026-12-08', 'cat': 'كهرباء وماء', 'amount': 85000},
  {'id': 'c', 'date': '2026-12-15', 'cat': 'سحوبات المالك', 'amount': 200000},
  {'id': 'd', 'date': '2026-11-05', 'cat': 'مولدة', 'amount': 40000},
  {'id': 'e', 'date': '2026-12-09', 'cat': 'أخرى', 'amount': 5000, 'del': true},
];

void main() {
  test('a category\'s year: oldest first, the deleted out', () {
    expect([for (final e in exYear(all, 'إيجار', 2026).list) e['id']], ['a']);
    expect(exYear(all, 'أخرى', 2026).list, isEmpty);
    expect(exYear(all, 'إيجار', 2025).total, 0);
  });

  test('a year: the owner\'s withdrawals apart', () {
    expect(exYearTotals(all, 2026), (total: 875000.0, own: 200000.0));
  });

  test('a category of the records joins the defaults once', () {
    expect(exCats(all), exDefaultCats);
    expect(exCats([...all, {'id': 'f', 'cat': 'ضيافة'}]).last, 'ضيافة');
  });
}
