import 'package:diwan_next/core/final_accounts.dart';
import 'package:diwan_next/core/print/final.dart';
import 'package:diwan_next/core/purchases.dart' show PurData;
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> inv(String date, int total, {Object? paid = '', List<Map<String, dynamic>> payments = const []}) => {'issued': true, 'date': date, 'items': [{'qty': 1, 'price': total}], 'paid': paid, 'payments': payments};

void main() {
  test('debts at a day: a later payment had not been made yet', () {
    final invoices = [
      inv('2025-12-20', 10000, paid: 10000, payments: [{'amount': 10000, 'at': '2026-01-05T10:00:00Z'}]),
      inv('2026-06-01', 5000, paid: 2000),
      inv('2026-07-01', 7000),
      {...inv('2026-08-01', 900, paid: 0), 'cancelled': true},
    ];
    expect(debtAt(invoices, '2025-12-31'), 10000);
    expect(debtAt(invoices, '2026-12-31'), 3000);
  });

  Map<String, dynamic> xf(String dir, String mode, int a) => {'kind': 'xfer', 'date': '2026-03-01', 'pharmacy': 'النور', 'dir': dir, 'mode': mode, 'amount': a};
  PurData data(List<Map<String, dynamic>> ledger) => PurData(suppliers: const [], purchases: const [], ledger: ledger);

  test('consignment counts as far as it was settled', () {
    final d = data([xf('out', 'credit', 100), xf('out', 'consign', 500), {'kind': 'xpay', 'date': '2026-04-01', 'pharmacy': 'النور', 'dir': 'recv', 'amount': 300}]);
    expect(transfersOf(d, 2026, consignNow: false), (counted: 300.0, open: 300.0));
    expect(transfersOf(d, 2026, consignNow: true), (counted: 600.0, open: 0.0));
    expect(transfersOf(d, 2025, consignNow: true), (counted: 0.0, open: 0.0));
  });

  test('a return cut within the year is not taken off twice', () {
    Map<String, dynamic> r(String date, String cut, int a) => {'kind': 'ret', 'mode': 'unrec', 'date': date, 'deductMonth': cut, 'amount': a};
    final d = data([r('2026-02-01', '', 100), r('2026-03-01', '2026-05', 200), r('2026-12-01', '2027-01', 400), r('2025-12-01', '2026-01', 800)]);
    expect(uncutReturns(d, 2026), 100 + 400 - 800);
  });

  test('cash purchases join the sales and the purchases: the profit stays', () {
    PurData d(bool cash) => PurData(suppliers: const [], purchases: [
          if (cash) {'id': 'p', 'cash': true, 'date': '2026-04-01', 'items': [{'qty': 1, 'cost': 500}]},
        ], ledger: const []);
    FinalAccounts f(bool cash) => finalAccounts(2026, d(cash), const [], const [], 0, consignNow: false);
    expect((f(true).cashBuys, f(true).sales, f(true).cogs), (500.0, 500.0, 500.0));
    expect(f(true).net, f(false).net);
  });

  test('a part of the year: its months only, the debts at its ends, no profit', () {
    final d = data([
      {'kind': 'recv', 'date': '2026-02-10', 'amount': 100},
      {'kind': 'recv', 'date': '2026-05-10', 'amount': 700},
    ]);
    final f = finalAccounts(2026, d, [
      {'issued': true, 'date': '2026-03-31', 'paid': 0, 'total': 40, 'items': [{'qty': 1, 'price': 40}]},
    ], [
      {'date': '2026-03', 'cat': 'إيجار', 'amount': 5},
      {'date': '2026-06', 'cat': 'إيجار', 'amount': 9},
    ], 0, consignNow: false, from: 4, to: 5);
    expect((f.cash, f.debtOpen, f.debtClose, f.expensesTotal), (700.0, 40.0, 40.0, 0.0));
    final parts = finalSections(2026, f, invoicesComplete: true);
    expect([for (final p in parts) p.key], ['fa-sales', 'fa-buys', 'fa-spent']);
    final csv = finalCsv(parts, title: 'حسابات الفترة', missing: const []);
    expect(csv, startsWith('\uFEFF"حسابات الفترة"'));
    expect(csv, contains('"المقبوض من الحسابات","700"'));
  });

  test('the statement: accrual sales, losses apart, withdrawals under the profit', () {
    final d = data([
      {'id': 'finset', 'kind': 'finset', 'byYear': {'2026': {'margin': 25, 'opening': 1250, 'closing': 2500}}},
      {'kind': 'recv', 'date': '2026-05-01', 'amount': 9000},
      {'kind': 'exp', 'date': '2026-05-02', 'amount': 200},
      {'kind': 'pay', 'date': '2026-05-03', 'gross': 1000, 'disc': 50},
    ]);
    final f = finalAccounts(2026, d, [inv('2026-06-01', 1000, paid: 0)], [
      {'date': '2026-01-01', 'cat': 'إيجار', 'amount': 700},
      {'date': '2026-02-01', 'cat': 'سحوبات المالك', 'amount': 400},
      {'date': '2026-02-01', 'cat': 'إيجار', 'amount': 5, 'del': true},
    ], 0, consignNow: false);
    expect((f.cash, f.sales), (9000.0, 10000.0));
    expect((f.opening, f.closing, f.cogs), (1000.0, 2000.0, -1200.0));
    expect(f.gross, 11200.0);
    expect((f.expensesTotal, f.own, f.discounts, f.expired), (700.0, 400.0, 50.0, 200.0));
    expect(f.net, 11200 + 50 - 200 - 700);
  });
}
