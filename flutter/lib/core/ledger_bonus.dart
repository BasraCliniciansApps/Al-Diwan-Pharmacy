// «البونص» of «السجلات»: the free items of the lists, the gifts of the
// representatives and the offers (kind breq), and the imported bonus not
// linked to a list (kind bimp), as ledger3.js lgBonusRows, lgRenderBonus,
// lgBonusLine and ledger5.js lgBreqAdd, lgBreqDel, lgBreqDelImported.
// The stock goes with a gift in core/list_stock.dart planBreqSave.
import 'js.dart';
import 'ledger.dart';
import 'ledger_pay.dart' show PayRange;
import 'purchases.dart';

/// One card of the register.
class BonusRow {
  BonusRow({required this.date, required this.sup, required this.no, required this.name, required this.qty, required this.cost, required this.vCost, required this.vSale, this.createdTs = '', this.rid = '', this.li = -1, this.bo = false, this.xid = '', this.rep = '', this.bi = false});
  final String date, sup, no, name, createdTs;
  final double qty, cost, vCost, vSale;

  /// The list and its line (a line of a list), or [xid] (a gift or an import).
  final String rid, xid, rep;
  final int li;

  /// [bo]: a list of bonus only, imported (its line can be deleted); [bi]: an import not linked.
  final bool bo, bi;
}

/// lgReturnedBonus: the bonus of [pid] in list [rid] given back already.
double returnedBonus(PurData d, String rid, int pid) {
  var n = 0.0;
  for (final e in d.returns) {
    if (str(e['listId']) != rid) continue;
    for (final l in e['items'] is List ? e['items'] as List : const []) {
      if (l is Map && intOf(l['pid']) == pid) n += puNum(l['bq']);
    }
  }
  return n;
}

/// lgBonusLine's «وارد بونص مستورد»: a list of bonus only, not a gift list.
bool bonusOnlyImported(Json r) => (truthy(r['bonusOnly']) || str(r['no']).startsWith('BONUS-')) && !truthy(r['gift']) && !truthy(r['autoBonus']);

/// lgBonusRows: [price] the item's sale price, by its id or its name.
List<BonusRow> bonusRows(PurData d, PayRange rg, {required bool all, String sup = '', required double Function(int pid, String name) price, DateTime? now}) {
  bool inR(Object? date) {
    final m = lgMonthOfDate(date);
    return m.compareTo(rg.from) >= 0 && m.compareTo(rg.to) <= 0;
  }

  bool okSup(Object? s) => sup.isEmpty || puKey(s) == puKey(sup);
  final rows = <BonusRow>[];
  final pool = <String, double>{};
  // puAll's order: the lists as kept, the newest first
  for (final r in d.purchases) {
    if (truthy(r['cancelled']) || !inR(truthy(r['useEntry']) ? '${puMonthOf(r, now: now)}-01' : r['date']) || !okSup(r['supplier'])) continue;
    final lines = puLines(r);
    for (var li = 0; li < lines.length; li++) {
      final l = lines[li];
      final q0 = intOf(l['bonus']);
      if (!(q0 > 0) || truthy(l['bc'])) continue;
      final cost = puNum(l['cost']);
      final bk = '${jsStr(r['id'])}|${jsStr(l['pid'])}';
      pool.putIfAbsent(bk, () => returnedBonus(d, jsStr(r['id']), intOf(l['pid'])));
      final take = pool[bk]! < q0 ? pool[bk]! : q0.toDouble();
      pool[bk] = pool[bk]! - take;
      final q = q0 - take;
      if (q <= 0) continue;
      final sale = puNum(l['bonusSale']);
      rows.add(BonusRow(
        date: str(r['date']),
        sup: str(r['supplier']),
        no: str(r['no']),
        name: str(l['name']),
        qty: q,
        cost: cost,
        vCost: q * cost,
        rid: jsStr(r['id']),
        li: li,
        bo: bonusOnlyImported(r),
        vSale: sale != 0 ? sale * q / q0 : q * price(intOf(l['pid']), str(l['name'])),
        createdTs: jsStr(r['createdTs']),
      ));
    }
  }
  for (final e in d.ledger) {
    if (e['kind'] != 'breq' || truthy(e['del']) || !okSup(e['supplier']) || !(truthy(e['date']) ? inR(e['date']) : all)) continue;
    final rep = str(e['rep']);
    rows.add(BonusRow(
        date: str(e['date']),
        sup: str(e['supplier']).isNotEmpty ? str(e['supplier']) : (rep.isNotEmpty ? 'مندوب $rep' : 'بدون مذخر'),
        no: str(e['listNo']),
        name: str(e['name']),
        qty: puNum(e['qty']),
        cost: 0,
        vCost: 0,
        vSale: puNum(e['sale']),
        createdTs: jsStr(e['createdTs']),
        xid: jsStr(e['id']),
        rep: rep));
  }
  for (final e in d.ledger) {
    if (e['kind'] != 'bimp' || truthy(e['del']) || !okSup(e['supplier']) || !(truthy(e['date']) ? inR(e['date']) : all)) continue;
    final rep = str(e['rep']);
    rows.add(BonusRow(
        date: str(e['date']),
        sup: rep.isNotEmpty ? 'مندوب $rep' : (str(e['supplier']).isNotEmpty ? str(e['supplier']) : 'بدون مذخر'),
        no: str(e['linkNo']),
        name: str(e['name']),
        qty: puNum(e['qty']),
        cost: 0,
        vCost: 0,
        vSale: puNum(e['sale']),
        createdTs: jsStr(e['createdTs']),
        xid: jsStr(e['id']),
        bi: true));
  }
  // lgSortD: by date, then the entry
  return stableSorted(rows, (a, b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.createdTs.compareTo(b.createdTs);
  });
}

/// lgBonusLine: the line's sale value set ([sale] 0 for none), or the line
/// taken out (the list deleted when it was its last); null when not there.
({List<Json> items, bool empty})? bonusLineChange(Json r, int li, {double? sale}) {
  final items = [for (final l in puLines(r)) Json.of(l)];
  if (li < 0 || li >= items.length) return null;
  if (sale != null) {
    items[li]['bonusSale'] = tidy(sale);
  } else {
    items.removeAt(li);
  }
  return (items: items, empty: items.isEmpty);
}

/// lgBreqAdd's preConfirm: why not, or the fields as the web keeps them.
/// [sale] typed, else the quantity at the item's [price].
(String?, Json?) breqFields({required String name, required String company, required String qty, required String sale, required String expiry, required String supplier, required String listNo, required String date, required String rep, required bool stockAdd, required double price}) {
  final n = name.trim();
  if (n.isEmpty) return ('اكتب اسم المادة', null);
  final q = intOf(qty.trim());
  final typed = parseFloatJs(sale.trim());
  return (
    null,
    {
      'name': n,
      'company': company.trim(),
      'qty': q,
      'expiry': expiry.trim(),
      'supplier': supplier.trim(),
      'listNo': listNo.trim(),
      'date': date.trim(),
      'rep': rep.trim(),
      'received': '',
      'sale': typed >= 0 && sale.trim().isNotEmpty ? tidy(typed) : jsRound(q * price),
      'stockAdd': stockAdd,
    }
  );
}

/// lgbSaleAuto: the quantity at the item's price, whole dinars.
int breqSaleAuto(String qty, double price) => jsRound(intOf(qty.trim()) * price);
