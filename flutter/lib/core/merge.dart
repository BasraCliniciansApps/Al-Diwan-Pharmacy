// data.js rebuildProducts + the owner-only cost rule.
import 'display.dart';
import 'js.dart';
import 'stock.dart';

/// Removes cost data. Applied before anything of a non-owner reaches the disk.
Json stripCost(Map doc) => {
      for (final e in doc.entries)
        if (!costFields.contains(e.key)) '${e.key}': e.value,
    };

Json mergeProduct(Json pub, Json? stock, Json? cost) {
  final o = <String, dynamic>{...pub, ...?stock, ...?cost};
  o.remove('_su');
  o['meta'] = fixMetaOrder(o['meta']);
  if (!truthy(o['department'])) o['department'] = 'قسم الجلدية';
  return normalizeStockFields(o);
}

List<Json> mergeProducts(Map<String, Json> pub, Map<String, Json> stock, Map<String, Json> cost) {
  final out = [for (final e in pub.entries) mergeProduct(e.value, stock[e.key], cost[e.key])];
  return stableSorted(out, (a, b) => num0(b['id']).compareTo(num0(a['id'])));
}
