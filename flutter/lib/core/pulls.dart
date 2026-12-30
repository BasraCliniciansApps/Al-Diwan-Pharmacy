// «حركات المواد» (the web's «مسحوبات المواد», pullrep.js): for an item, every
// supplier, date, list and quantity it was bought in. Read only. Gift and
// cancelled lists are left out, and bonus quantities are not counted.
import 'js.dart';
import 'ledger.dart' show arCompare;
// stableSorted: rows that tie keep the lists' order, as the web's sort does
import 'purchases.dart';

typedef PullRow = ({int pid, String name, String sup, String date, String no, int qty});

/// The lists the report reads.
List<Map<String, dynamic>> pullRecs(PurData d) => [for (final r in d.purchases) if (!truthy(r['cancelled']) && !truthy(r['gift']) && r['items'] is List) r];

List<String> pullYears(PurData d) {
  final years = <String>{for (final r in pullRecs(d)) if (RegExp(r'^\d{4}').hasMatch(str(r['date']))) str(r['date']).substring(0, 4)};
  return years.toList()..sort((a, b) => b.compareTo(a));
}

String _brand(Map<String, dynamic>? p) => p == null ? '' : str(p['brand']).trim();

List<String> pullBrands(PurData d, Map<int, Map<String, dynamic>> byId) {
  final brands = <String>{for (final r in pullRecs(d)) for (final l in puLines(r)) _brand(byId[intOf(l['pid'])])}..remove('');
  return brands.toList()..sort(arCompare);
}

/// The items of [brand] the lists ever brought, by name.
List<({int pid, String name})> pullItems(PurData d, Map<int, Map<String, dynamic>> byId, String brand, String Function(Map<String, dynamic>) nameOf) {
  if (brand.isEmpty) return const [];
  final out = <int, String>{};
  for (final r in pullRecs(d)) {
    for (final l in puLines(r)) {
      final pid = intOf(l['pid']), p = byId[pid];
      if (p != null && _brand(p) == brand) out.putIfAbsent(pid, () => nameOf(p));
    }
  }
  return [for (final e in out.entries) (pid: e.key, name: e.value)]..sort((a, b) => arCompare(a.name, b.name));
}

/// pullRows: the chosen items' lines of [year] ('' for all).
List<PullRow> pullRows(PurData d, Map<int, Map<String, dynamic>> byId, Set<int> sel, String year, String Function(Map<String, dynamic>) nameOf) {
  final out = <PullRow>[];
  for (final r in pullRecs(d)) {
    if (year.isNotEmpty && !str(r['date']).startsWith(year)) continue;
    for (final l in puLines(r)) {
      final pid = intOf(l['pid']), q = intOf(l['qty']);
      if (q <= 0 || !sel.contains(pid)) continue;
      final p = byId[pid];
      out.add((pid: pid, name: p == null ? str(l['name']) : nameOf(p), sup: str(r['supplier']), date: str(r['date']), no: str(r['no']), qty: q));
    }
  }
  int cmp(PullRow a, PullRow b) {
    var c = arCompare(a.name, b.name);
    if (c == 0) c = arCompare(a.sup, b.sup);
    return c != 0 ? c : a.date.compareTo(b.date);
  }

  return stableSorted(out, cmp);
}

/// «ملخص بحسب المذخر»: lists and quantity of each, the most first.
List<({String sup, int lists, int qty})> pullBySupplier(List<PullRow> rows) {
  final by = <String, (Set<String>, int)>{};
  for (final r in rows) {
    final k = r.sup.isEmpty ? '—' : r.sup, was = by[k] ?? (<String>{}, 0);
    by[k] = (was.$1..add('${r.date}|${r.no}'), was.$2 + r.qty);
  }
  return stableSorted([for (final e in by.entries) (sup: e.key, lists: e.value.$1.length, qty: e.value.$2)], (a, b) => b.qty.compareTo(a.qty));
}
