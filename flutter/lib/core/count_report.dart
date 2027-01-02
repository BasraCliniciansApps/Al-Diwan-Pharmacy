// The value of the stock on a day, and how a count list differs from it (web
// count.js cnSnapCalc, cnDiffCalc, cnVarCalc).
import 'count_list.dart';
import 'js.dart';
import 'stock.dart';

num _float(Object? v) => num.tryParse(str(v)) ?? 0;

/// What one part sells for; 0 when the item is not sold by the part.
num _partPrice(Map p) {
  final n = subCountOf(p);
  if (n <= 1) return 0;
  final sub = _float(p['subPrice']);
  return sub != 0 ? sub : _float(p['price']) / n;
}

/// cnSnapCalc over the items in stock and not archived.
Json snapCalc(Iterable<Map> products) {
  var n = 0, counted = 0, noCost = 0;
  num cost = 0, saleCosted = 0, saleAll = 0;
  for (final p in products) {
    final q = intOf(p['qty']), loose = intOf(p['loose']);
    if (p['arch'] == true || (q <= 0 && loose <= 0)) continue;
    n++;
    if (p['counted'] == true) counted++;
    final price = _float(p['price']), buy = _float(p['costPrice']), parts = subCountOf(p);
    final sale = q * price + loose * _partPrice(p);
    saleAll += sale;
    final paid = q * buy + (parts > 1 ? loose * buy / parts : 0);
    if (price > 0 && buy > 0 && sale > 0 && paid > 0) {
      cost += paid;
      saleCosted += sale;
    } else {
      noCost++;
    }
  }
  return {'n': n, 'counted': counted, 'noCost': noCost, 'cost': cost.round(), 'saleCosted': saleCosted.round(), 'saleAll': saleAll.round()};
}

class DiffRow {
  DiffRow(this.p, this.unit, this.listCount, this.stockCount, this.listPrice, this.stockPrice, this.diff, this.why);
  final Map? p;
  final String unit, why;
  final num listCount, stockCount, listPrice, stockPrice, diff;
}

/// cnDiffCalc: the list against the stock as it is now, the largest first.
({num list, num stock, List<DiffRow> rows}) diffCalc(Json l, Map<int, Map> items) {
  int inStock(Map p, String u) => u == 'part' ? intOf(p['loose']) : intOf(p['qty']);
  num priceOf(Map p, String u) => u == 'part' ? _partPrice(p) : _float(p['price']);
  final out = <DiffRow>[], seen = <String>{};
  num tl = 0, ts = 0;
  for (final r in countRows(l)) {
    final pid = intOf(r['pid']), p = items[pid], u = r['unit'] == 'part' ? 'part' : 'pack';
    final empty = str(r['cnt']).isEmpty, count = countNum(r['cnt']), price = countNum(r['price']);
    seen.add('$pid|$u');
    final live = p != null && p['arch'] != true;
    final sys = live ? inStock(p, u) : 0;
    final now = p == null ? 0 : priceOf(p, u);
    final lv = count * price, sv = sys * now;
    tl += lv;
    ts += sv;
    final why = <String>[
      if (p == null) 'المادة غير موجودة' else if (!live) 'مادة مؤرشفة' else if (empty) 'في القائمة بلا عدد (لم يُجرد)' else ...[
        if (count != sys) 'العدد يختلف',
        if ((price - now).abs() > 0.5) 'السعر يختلف',
      ],
    ];
    if ((lv - sv).abs() >= 1) out.add(DiffRow(p, u, count, sys, price, now, lv - sv, why.isEmpty ? 'فرق تقريب' : why.join(' + ')));
  }
  for (final e in items.entries) {
    final p = e.value;
    if (p['arch'] == true) continue;
    for (final u in ['pack', 'part']) {
      final sys = inStock(p, u);
      final now = priceOf(p, u);
      if (sys <= 0 || now <= 0 || seen.contains('${e.key}|$u')) continue;
      ts += sys * now;
      out.add(DiffRow(p, u, 0, sys, 0, now, -sys * now, 'غير مضافة بالقائمة'));
    }
  }
  out.sort((a, b) => b.diff.abs().compareTo(a.diff.abs()));
  return (list: tl.round(), stock: ts.round(), rows: out);
}

const countReasons = ['غير معروف', 'منتهية الصلاحية', 'تالفة', 'خطأ إدخال', 'بيع غير مسجّل'];

class VarRow {
  VarRow(this.row, this.p, this.base, this.count, this.value);
  final Json row;
  final Map? p;
  final num base, count, value;
}

/// cnVarCalc: what was counted against what the system had when the list was
/// frozen (or before the count was typed).
({List<VarRow> rows, int noBase, int same, List<VarRow> short, List<VarRow> over}) varCalc(Json l, Map<int, Map> items) {
  final out = <VarRow>[];
  var noBase = 0, same = 0;
  for (final r in countRows(l)) {
    if (str(r['cnt']).isEmpty) continue;
    final base = str(r['fz']).isNotEmpty ? r['fz'] : r['sys'];
    if (str(base).isEmpty) {
      noBase++;
      continue;
    }
    final d = countNum(r['cnt']) - countNum(base);
    if (d == 0) {
      same++;
      continue;
    }
    out.add(VarRow(r, items[intOf(r['pid'])], countNum(base), countNum(r['cnt']), (d * countNum(r['price'])).round()));
  }
  out.sort((a, b) => b.value.abs().compareTo(a.value.abs()));
  return (rows: out, noBase: noBase, same: same, short: [for (final x in out) if (x.value < 0) x], over: [for (final x in out) if (x.value > 0) x]);
}
