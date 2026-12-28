// invoice.js renderReport: the numbers of «التقارير».
import 'customers.dart';
import 'js.dart';

enum ReportRange { today, week, month, all }

class Report {
  int count = 0, noCost = 0;
  double net = 0, discounts = 0, owed = 0, cost = 0, costRevenue = 0;
  double get profit => costRevenue - cost;

  /// Newest 14 days.
  List<(String, double)> days = const [];

  /// The ten items that brought most: name, quantity, value.
  List<(String, double, double)> top = const [];
}

String _iso(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

List<Map> _lines(Map b) => [for (final x in (b['items'] is List ? b['items'] as List : const [])) if (x is Map) x];
double _subtotal(Map b) => _lines(b).fold(0.0, (s, it) => s + num0(it['qty']) * num0(it['price']));

/// [label] is invoice.js billPartLbl of a part line ('' when it has none).
Report report(List<Json> invoices, ReportRange range, DateTime now, {required String Function(Map line) label}) {
  final today = _iso(now);
  final week = _iso(now.subtract(const Duration(days: 6)));
  final r = Report();
  final days = <String, double>{};
  final items = <String, (double, double)>{};
  for (final b in invoices) {
    if (b['issued'] != true || b['cancelled'] == true) continue;
    final date = str(b['date']);
    final within = switch (range) {
      ReportRange.all => true,
      ReportRange.today => date == today,
      ReportRange.week => date.compareTo(week) >= 0,
      ReportRange.month => date.startsWith(today.substring(0, 7)),
    };
    if (!within) continue;
    r.count++;
    final sub = _subtotal(b), total = invTotalOf(b);
    r.discounts += sub - total;
    r.net += total;
    r.owed += invRemaining(b);
    days[date] = (days[date] ?? 0) + total;
    for (final it in _lines(b)) {
      final q = num0(it['qty']).toDouble(), value = q * num0(it['price']);
      if (num0(it['cost']) > 0) {
        r.cost += num0(it['cost']) * q;
        r.costRevenue += value * (sub > 0 ? total / sub : 1);
      } else {
        r.noCost++;
      }
      final part = it['unit'] == 'part' ? label(it) : '';
      final name = str(it['name']).isEmpty ? '—' : str(it['name']);
      final key = part.isEmpty ? name : '$name ($part)';
      final was = items[key] ?? (0.0, 0.0);
      items[key] = (was.$1 + q, was.$2 + value);
    }
  }
  r.days = ([for (final e in days.entries) (e.key, e.value)]..sort((a, b) => b.$1.compareTo(a.$1))).take(14).toList();
  r.top = ([for (final e in items.entries) (e.key, e.value.$1, e.value.$2)]..sort((a, b) => b.$3.compareTo(a.$3))).take(10).toList();
  return r;
}
