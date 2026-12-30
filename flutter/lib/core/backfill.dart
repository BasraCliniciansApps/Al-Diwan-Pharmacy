// «تحديث المواد من سجل الوارد» (purchase.js puBackfill): each item's last
// purchase, its cost and the live expiry dates its lists brought. Quantities
// never change.
import 'dart:convert';

import 'discount.dart';
import 'js.dart';
import 'sale/writes.dart';
import 'merge.dart';
import 'purchase_entry.dart' show puProductWrites;
import 'purchases.dart';
import 'stock.dart';

/// What one item should get from the lists.
typedef Backfill = ({int pid, String name, Map<String, dynamic> last, double cost, List<String> expiries, List<String> changes});

String _canon(Object? v) => jsonEncode(v is Map ? {for (final k in v.keys.map((k) => '$k').toList()..sort()) k: v[k] is num ? tidy((v[k] as num).toDouble()) : v[k]} : v);

/// Gives [p] what [b] holds; the web's names of what changed.
List<String> applyBackfill(Map<String, dynamic> p, Backfill b) {
  final changes = <String>[];
  if (_canon(p['lastPurchase']) != _canon(b.last)) {
    p['lastPurchase'] = {...b.last};
    changes.add('آخر مذخر');
  }
  if (b.cost > 0 && puNum(p['costPrice']) != b.cost) {
    p['costPrice'] = tidy(b.cost);
    changes.add('سعر الشراء');
  }
  final dates = [...getProductExpiryDates(p)];
  final added = [for (final e in b.expiries) if (!dates.contains(e)) e];
  if (added.isNotEmpty) {
    dates
      ..addAll(added)
      ..sort();
    p['expiryDates'] = dates;
    p['expiryDate'] = dates.first;
    changes.add('تاريخ النفاذ');
  }
  return changes;
}

/// The items that differ from their lists, in the order the lists name them.
/// [months]: how far back a list's expiry dates still count (puWindowMonths).
List<Backfill> backfillPlan(PurData d, Iterable<Map<String, dynamic>> products, {required DateTime today, int months = 12}) {
  final month = today.toIso8601String().substring(0, 7);
  final from = today.toUtc().subtract(Duration(milliseconds: (months * 30.4375 * 864e5).round())).toIso8601String().substring(0, 10);
  final best = <int, (Map<String, dynamic>, Map<String, dynamic>)>{};
  final exps = <int, Set<String>>{};
  for (final r in d.purchases) {
    if (truthy(r['cancelled']) || puIsBonusOnly(r)) continue;
    for (final l in puLines(r)) {
      final k = intOf(l['pid']), cur = best[k];
      final later = cur == null ? 1 : str(r['date']).compareTo(str(cur.$1['date']));
      if (later > 0 || (later == 0 && str(r['createdTs']).compareTo(str(cur!.$1['createdTs'])) > 0)) best[k] = (r, l);
      final e = str(l['expiry']);
      if (e.isNotEmpty && e.compareTo(month) >= 0 && str(r['date']).compareTo(from) >= 0) (exps[k] ??= {}).add(e);
    }
  }
  final byId = {for (final p in products) intOf(p['id']): p};
  final out = <Backfill>[];
  for (final MapEntry(key: pid, value: (r, l)) in best.entries) {
    final p = byId[pid];
    if (p == null) continue;
    final b = (
      pid: pid,
      name: str(p['name']),
      last: <String, dynamic>{'supplier': r['supplier'], 'no': r['no'], 'date': r['date'], 'qty': l['qty'], 'cost': l['cost'], 'batch': str(l['batch']), 'expiry': str(l['expiry'])},
      cost: puNum(l['cost']),
      expiries: (exps[pid] ?? const <String>{}).toList()..sort(),
      changes: <String>[],
    );
    b.changes.addAll(applyBackfill({...p}, b));
    if (b.changes.isNotEmpty) out.add(b);
  }
  return out;
}

List<String> backfillReads(Iterable<Backfill> part) => [
      'pharmacy_cost/_meta',
      'pharmacy/metadata',
      for (final b in part) ...['pharmacy_products/${b.pid}', 'pharmacy_stock/${b.pid}', 'pharmacy_cost/${b.pid}'],
    ];

/// The writes of one part, from the server's copies: an item already up to
/// date writes nothing. [mtSet]: the whole run is small (data.js mt).
List<Write> Function(Map<String, Json?>) planBackfill(List<Backfill> part, {required int mt, required bool mtSet}) => (docs) {
      final split = docs['pharmacy_cost/_meta']?['on'] == true;
      final scan = scanCfg((docs['pharmacy/metadata'] ?? const <String, dynamic>{})['scan']);
      final writes = <Write>[];
      for (final b in part) {
        final pub = docs['pharmacy_products/${b.pid}'], stock = docs['pharmacy_stock/${b.pid}'];
        if (pub == null || stock == null) continue;
        final old = mergeProduct(pub, stock, split ? docs['pharmacy_cost/${b.pid}'] : null);
        final p = {...old};
        if (applyBackfill(p, b).isEmpty) continue;
        for (final w in puProductWrites(pid: b.pid, old: old, p: p, pub: pub, stock: stock, split: split, scan: scan, mt: mt, mtSet: mtSet).writes) {
          // no quantity is ever written from here
          if ('${w['path']}'.startsWith('pharmacy_stock/')) (w['data'] as Map)..remove('qty')..remove('loose');
          writes.add(w);
        }
      }
      return writes;
    };
