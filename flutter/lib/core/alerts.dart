// The alerts screen's rules: admin.js renderAlerts and deadstock.js.
import 'js.dart';
import 'purchases.dart';

/// monthsTxt: «شهر», «شهرين», «3 أشهر».
String monthsTxt(int n) => n == 1 ? 'شهر' : (n == 2 ? 'شهرين' : (n <= 10 ? '$n أشهر' : '$n شهراً'));

/// deadDays, the web's default.
const deadDaysDefault = 90;

int _ago(String iso, DateTime today) {
  final d = DateTime.tryParse(iso.length >= 10 ? iso.substring(0, 10) : iso);
  if (d == null) return 0;
  final n = DateTime(today.year, today.month, today.day).difference(d).inHours / 24;
  return n < 0 ? 0 : n.round();
}

/// deadScan: each item's last day sold.
Map<int, String> lastSold(Iterable<Json> invoices) {
  final m = <int, String>{};
  for (final b in invoices) {
    if (!truthy(b['issued']) || truthy(b['cancelled']) || b['items'] is! List) continue;
    for (final it in b['items'] as List) {
      if (it is! Map) continue;
      final id = intOf(it['pid']), d = str(b['date']);
      if (id > 0 && (m[id] == null || d.compareTo(m[id]!) > 0)) m[id] = d;
    }
  }
  return m;
}

/// deadOf: null when it is not idle stock, else the days since the last sale
/// (99999: none in the period).
int? deadOf(Map p, Map<int, String> sold, DateTime today, {int days = deadDaysDefault}) {
  if (truthy(p['arch']) || !(intOf(p['qty']) > 0 || intOf(p['loose']) > 0)) return null;
  final last = sold[intOf(p['id'])];
  if (last != null && _ago(last, today) < days) return null;
  // newly arrived
  final lp = p['lastPurchase'] is Map ? str((p['lastPurchase'] as Map)['date']) : '';
  if (lp.isNotEmpty && _ago(lp, today) < days) return null;
  return last != null ? _ago(last, today) : 99999;
}

/// batchCostOf: what the batch was bought at, by the newest record that has it.
double? batchCostOf(Iterable<Json> purchases, int pid, String e) {
  for (final r in purchases) {
    if (truthy(r['cancelled']) || puIsBonusOnly(r)) continue;
    for (final l in puLines(r)) {
      if (intOf(l['pid']) != pid || l['applied'] == false) continue;
      final c = puNum(l['ecost']) > 0 ? puNum(l['ecost']) : puNum(l['cost']);
      if (!(c > 0)) continue;
      if (str(l['expiry']) == e || (l['xb'] is List && (l['xb'] as List).any((x) => x is Map && str(x['expiry']) == e))) return c.toDouble();
    }
  }
  return null;
}
