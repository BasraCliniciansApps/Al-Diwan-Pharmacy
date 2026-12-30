/// Read-only port of the web's supplier numbers: purchase.js (totals,
/// puRemaining, puSupplierNames, renderPuDebt), ledger.js lgLinkedRet and
/// ledger2.js lgBalances. The two supplier numbers are kept apart, as there.
library;

import 'js.dart';

/// `parseFloat(v) || 0`.
double puNum(Object? v) {
  final x = parseFloatJs(v);
  return x.isNaN ? 0 : x;
}

String puKey(Object? s) => str(s).trim().toLowerCase();

List<Json> _maps(Object? v) => [if (v is List) for (final x in v) if (x is Map) x.cast<String, dynamic>()];

/// Lines of one list.
List<Json> puLines(Json r) => _maps(r['items']);
List<Json> puExtraBatches(Json line) => _maps(line['xb']);
List<Json> puPayments(Json r) => _maps(r['payments']);

double puTotalOf(Json r) => puLines(r).fold(0.0, (s, it) => s + puNum(it['qty']) * puNum(it['cost']));

bool puIsBonusOnly(Json r) {
  if (truthy(r['bonusOnly']) || str(r['no']).startsWith('BONUS-')) return true;
  final lines = puLines(r);
  return !truthy(r['gift']) &&
      !truthy(r['stmt']) &&
      !(puNum(r['returnAmt']) > 0) &&
      lines.isNotEmpty &&
      lines.every((l) => intOf(l['qty']) == 0 && intOf(l['bonus']) > 0 && !(puNum(l['ret']) > 0));
}

/// «شهر القائمة»: its date, or the day it was entered when so chosen.
String puMonthOf(Json r, {DateTime? now}) {
  if (truthy(r['useEntry'])) {
    final ts = r['createdTs'];
    final DateTime? d = !truthy(ts) ? (now ?? DateTime.now()) : (ts is num ? DateTime.fromMillisecondsSinceEpoch(ts.toInt()) : DateTime.tryParse(jsStr(ts))?.toLocal());
    return d == null ? 'NaN-NaN' : '${d.year}-${'${d.month}'.padLeft(2, '0')}';
  }
  final date = str(r['date']);
  return date.length > 7 ? date.substring(0, 7) : date;
}

class SupplierBalance {
  SupplierBalance({required this.name, required this.buy, required this.ret, required this.paid, required this.disc, required this.bal});
  final String name;
  final double buy, ret, paid, disc, bal;
}

/// One line of «المذاخر».
class SupplierRow {
  SupplierRow({required this.key, required this.name, required this.owed, required this.estimate, this.phone = '', this.closed = false});
  final String key, name, phone;

  /// «المستحق على القوائم» and «الرصيد التقديري».
  final double owed, estimate;
  final bool closed;
}

class PurData {
  /// [purchases], [suppliers] and [ledger] in document-id order.
  PurData({required List<Json> purchases, required this.suppliers, required this.ledger})
      : purchases = _sorted(purchases),
        returns = [for (final e in ledger) if (e['kind'] == 'ret' && !truthy(e['del'])) e],
        pays = [for (final e in ledger) if (e['kind'] == 'pay' && !truthy(e['del'])) e],
        closed = {for (final e in ledger) if (e['kind'] == 'close' && !truthy(e['del'])) jsStr(e['month'])};

  /// Newest first, as the web keeps them.
  final List<Json> purchases;
  final List<Json> suppliers, returns, pays;

  /// Every ledger event (returns, payments, closed months, bonus imports...).
  final List<Json> ledger;

  /// Months already sent to the accounts.
  final Set<String> closed;

  static List<Json> _sorted(List<Json> list) {
    final at = List.generate(list.length, (i) => i);
    at.sort((a, b) {
      var c = tpl(list[b], 'date').compareTo(tpl(list[a], 'date'));
      if (c == 0) c = tpl(list[b], 'createdTs').compareTo(tpl(list[a], 'createdTs'));
      return c != 0 ? c : a.compareTo(b);
    });
    return [for (final i in at) list[i]];
  }

  Json? list(String id) {
    for (final r in purchases) {
      if (jsStr(r['id']) == id) return r;
    }
    return null;
  }

  late final Map<Object?, List<Json>> _linked = () {
    final m = <Object?, List<Json>>{};
    for (final e in returns) {
      m.putIfAbsent(e['listId'], () => []).add(e);
    }
    return m;
  }();

  List<Json> linkedReturns(Json r) => _linked[r['id']] ?? const [];
  double linked(Json r) => linkedReturns(r).fold(0.0, (s, e) => s + puNum(e['amount']));

  /// The list's own return amount and the returns linked to it.
  double returnsOf(Json r) => puNum(r['returnAmt']) + linked(r);
  double netOf(Json r) {
    final n = puTotalOf(r) - puNum(r['returnAmt']) - linked(r);
    return n > 0 ? n : 0;
  }

  double remaining(Json r) {
    if (truthy(r['cancelled'])) return 0;
    final n = netOf(r) - puNum(r['paid']);
    return n > 0 ? n : 0;
  }

  /// Every supplier: the records first, then names only lists have.
  late final Map<String, String> names = () {
    final m = <String, String>{};
    for (final s in suppliers) {
      m[puKey(s['name'])] = str(s['name']);
    }
    for (final r in purchases) {
      if (truthy(r['supplier'])) m.putIfAbsent(puKey(r['supplier']), () => str(r['supplier']));
    }
    return m;
  }();

  /// renderPuDebt: what is left on the lists, by supplier.
  late final Map<String, ({String name, double owed})> debt = () {
    final m = <String, ({String name, double owed})>{};
    for (final r in purchases) {
      final rem = remaining(r);
      if (!(rem > 0)) continue;
      final k = puKey(r['supplier']);
      final old = m[k];
      m[k] = (name: old?.name ?? str(r['supplier']), owed: (old?.owed ?? 0) + rem);
    }
    return m;
  }();

  late final double owedTotal = debt.values.fold(0.0, (s, g) => s + g.owed);

  /// lgBalances: purchases less returns and everything paid, never clamped.
  late final Map<String, SupplierBalance> balances = () {
    final m = <String, SupplierBalance>{};
    for (final n in names.entries) {
      final k = n.key;
      final invs = [for (final r in purchases) if (!truthy(r['cancelled']) && puKey(r['supplier']) == k) r];
      final buy = invs.fold(0.0, (s, r) => s + puTotalOf(r));
      final ret = invs.fold(0.0, (s, r) => s + puNum(r['returnAmt']) + linked(r)) +
          returns.where((e) => !truthy(e['listId']) && puKey(e['supplier']) == k).fold(0.0, (s, e) => s + puNum(e['amount']));
      final paidInv = invs.fold(0.0, (s, r) => s + puNum(r['paid']));
      final own = [for (final e in pays) if (puKey(e['supplier']) == k) e];
      final gross = own.fold(0.0, (s, e) => s + puNum(e['gross']));
      final disc = own.fold(0.0, (s, e) => s + puNum(e['disc']));
      if (buy == 0 && gross == 0 && ret == 0) continue;
      m[k] = SupplierBalance(name: n.value, buy: buy, ret: ret, paid: paidInv + gross, disc: disc, bal: buy - ret - paidInv - gross);
    }
    return m;
  }();

  late final double estimateTotal = balances.values.fold(0.0, (s, b) => s + b.bal);

  /// Highest owed first.
  late final List<SupplierRow> supplierRows = () {
    final rows = <SupplierRow>[];
    for (final k in {...names.keys, ...debt.keys}) {
      final rec = suppliers.where((s) => puKey(s['name']) == k).firstOrNull;
      final owed = debt[k]?.owed ?? 0;
      final estimate = balances[k]?.bal ?? 0;
      var name = names[k] ?? debt[k]?.name ?? '';
      if (name.trim().isEmpty) {
        if (owed == 0 && estimate == 0) continue;
        name = 'بلا مذخر';
      }
      rows.add(SupplierRow(key: k, name: name, owed: owed, estimate: estimate, phone: str(rec?['phone']).trim(), closed: truthy(rec?['closed'])));
    }
    rows.sort((a, b) {
      var c = b.owed.compareTo(a.owed);
      if (c == 0) c = b.estimate.compareTo(a.estimate);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
    return rows;
  }();

  /// Lists as «القوائم» shows them: bonus-only ones are left out.
  List<Json> search({String month = '', String? supplier, String query = ''}) {
    final q = puKey(query);
    return [
      for (final r in purchases)
        if (!puIsBonusOnly(r) &&
            (month.isEmpty || puMonthOf(r) == month) &&
            (supplier == null || puKey(r['supplier']) == supplier) &&
            (q.isEmpty || puKey(r['supplier']).contains(q) || puKey(r['no']).contains(q) || puLines(r).any((l) => puKey(l['name']).contains(q))))
          r
    ];
  }

  /// Newest first.
  List<String> months() {
    final m = {for (final r in purchases) if (!puIsBonusOnly(r)) puMonthOf(r)}..remove('');
    return m.toList()..sort((a, b) => b.compareTo(a));
  }
}

/// renderPuSuppliers: one card of «المذاخر». [names] are every supplier's
/// (PurData.names), in the order to be shown.
List<({String name, String phone, bool closed, int lists, double net, double owed})> supplierCards(PurData d, Iterable<String> names) => [
      for (final n in names)
        () {
          final k = puKey(n);
          final list = [for (final r in d.purchases) if (!truthy(r['cancelled']) && puKey(r['supplier']) == k) r];
          final rec = d.suppliers.where((s) => puKey(s['name']) == k).firstOrNull;
          return (
            name: n,
            phone: str(rec?['phone']),
            closed: truthy(rec?['closed']),
            lists: list.length,
            net: list.fold(0.0, (s, r) => s + d.netOf(r)),
            owed: list.fold(0.0, (s, r) => s + d.remaining(r)),
          );
        }()
    ];

/// puCmpShow: what each supplier asked for the item [pid], the cheapest of the
/// latest prices first. Cancelled and bonus-only lists are not purchases.
List<({String name, double cost, String date, int times})> purchasePrices(PurData d, String pid) {
  final by = <String, ({String name, double cost, String date, int times})>{};
  for (final r in d.purchases) {
    if (truthy(r['cancelled']) || puIsBonusOnly(r)) continue;
    for (final l in puLines(r)) {
      if (jsStr(l['pid']) != pid || !(puNum(l['cost']) > 0)) continue;
      final k = puKey(r['supplier']), old = by[k], date = jsStr(r['date']);
      final later = old == null || date.compareTo(old.date) >= 0;
      by[k] = (name: old?.name ?? str(r['supplier']), cost: later ? puNum(l['cost']) : old.cost, date: later ? date : old.date, times: (old?.times ?? 0) + 1);
    }
  }
  final out = by.values.toList();
  final at = List.generate(out.length, (i) => i)
    ..sort((a, b) {
      final c = out[a].cost.compareTo(out[b].cost);
      return c != 0 ? c : a - b;
    });
  return [for (final i in at) out[i]];
}
