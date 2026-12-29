// «التسديد والحسابات» of «السجلات»: the receipts from the accounts (kind
// recv), the payments to the suppliers with their discount (kind pay) and the
// suppliers' balances, as ledger2.js lgPayRange, lgPayFilter, lgPayRender,
// lgBalances, lgPayForm, lgPayToggle and lgPayDel.
import 'js.dart';
import 'ledger.dart';
import 'purchases.dart';

/// LG_BY: who paid.
const lgBy = {'accounts': 'الحسابات', 'me': 'أنا'};

/// The three parts of the page (#lgpSeg).
const paySegs = [('recv', 'المقبوض'), ('sup', 'المسدَّد'), ('bal', 'الأرصدة')];

/// The «الفترة» choices.
const payTypes = [('month', 'شهر'), ('year', 'سنة'), ('all', 'الكل')];

typedef PayRange = ({String from, String to, String label, bool year});

/// lgPayRange: [month] 'YYYY-MM' and [year] as typed; empty ones fall to [now].
PayRange payRange(String type, {required String month, required String year, required DateTime now}) {
  if (type == 'all') return (from: '0000-01', to: '9999-12', label: 'كل الفترات', year: false);
  if (type == 'year') {
    final y = year.isNotEmpty ? year : '${now.year}';
    return (from: '$y-01', to: '$y-12', label: y, year: true);
  }
  final m = month.isNotEmpty ? month : '${now.year}-${lgPad(now.month)}';
  return (from: m, to: m, label: lgMonthLabel(m), year: false);
}

List<Json> _kind(PurData d, String kind) => [for (final e in d.ledger) if (e['kind'] == kind && !truthy(e['del'])) e];

/// lgPayFilter: the receipts ('recv') or the payments ('sup') of the range,
/// the payments of [sup] only; by their place, then date and entry.
List<Json> payFiltered(PurData d, String seg, PayRange rg, {String sup = ''}) {
  bool inR(Json e) {
    final m = lgMonthOfDate(e['date']);
    return m.compareTo(rg.from) >= 0 && m.compareTo(rg.to) <= 0;
  }

  final recv = seg == 'recv';
  final arr = [
    for (final e in _kind(d, recv ? 'recv' : 'pay'))
      if (inR(e) && (recv || sup.isEmpty || puKey(e['supplier']) == puKey(sup))) e
  ];
  return stableSorted(arr, (a, b) {
    final o = lgOrdCmp(recv ? 'recv' : 'pay', a, b);
    if (o != 0) return o;
    final c = str(a['date']).compareTo(str(b['date']));
    return c != 0 ? c : str(a['createdTs']).compareTo(str(b['createdTs']));
  });
}

typedef Balance = ({String name, double buy, double ret, double paid, double disc, double bal});

/// lgBalances: by supplier, what was bought less the returns and what was paid
/// (on the lists and in the payments); the largest left first.
List<Balance> payBalances(PurData d) {
  final out = <Balance>[];
  final pays = _kind(d, 'pay');
  for (final n in supplierNames(d)) {
    final k = puKey(n);
    final invs = [for (final r in d.purchases) if (!truthy(r['cancelled']) && puKey(r['supplier']) == k) r];
    final buy = invs.fold(0.0, (s, r) => s + puTotalOf(r));
    final ret = invs.fold(0.0, (s, r) => s + puNum(r['returnAmt']) + d.linked(r)) +
        d.returns.where((e) => !truthy(e['listId']) && puKey(e['supplier']) == k).fold(0.0, (s, e) => s + puNum(e['amount']));
    final paidInv = invs.fold(0.0, (s, r) => s + puNum(r['paid']));
    final mine = pays.where((e) => puKey(e['supplier']) == k);
    final gross = mine.fold(0.0, (s, e) => s + puNum(e['gross'])), disc = mine.fold(0.0, (s, e) => s + puNum(e['disc']));
    if (buy == 0 && gross == 0 && ret == 0) continue;
    out.add((name: n, buy: buy, ret: ret, paid: paidInv + gross, disc: disc, bal: buy - ret - paidInv - gross));
  }
  return stableSorted(out, (a, b) => (b.bal - a.bal).sign.toInt());
}

/// lgPayCalc: the discount from the net paid and the percent, whole dinars
/// down; '' when there is none.
String payDiscOf(String net, String pct) {
  final n = double.tryParse(net.trim()) ?? 0, p = double.tryParse(pct.trim()) ?? double.nan;
  if (!(p > 0 && p < 100 && n > 0)) return '';
  return jsStr((n * p / (100 - p) + 1e-6).floor());
}

/// lgPayForm's preConfirm for a payment: null and why, or the fields.
/// [manual]: the discount was typed, so its own percent is kept.
(String?, Json?) payFields({required String supplier, required String date, required String net, required String pct, required String disc, required bool manual, required String by, required String no, required String note, required bool stmt}) {
  final s = supplier.trim(), n = double.tryParse(net.trim()) ?? double.nan;
  if (s.isEmpty) return ('اكتب اسم المذخر', null);
  if (!(n > 0)) return ('أدخل المبلغ المسدَّد', null);
  final dv = double.tryParse(disc.trim()) ?? 0, d = dv > 0 ? dv : 0.0, gross = n + d;
  final pIn = double.tryParse(pct.trim()) ?? double.nan;
  final p = manual && d > 0 ? (d / gross * 10000).round() / 100 : pIn;
  return (null, {
    'supplier': s, 'date': date, 'gross': tidy(gross), 'pct': p >= 0 ? tidy(p) : '', 'disc': tidy(d), 'by': by, 'no': no.trim(), 'note': note.trim(), 'stmt': stmt,
  });
}

/// lgPayForm's preConfirm for a receipt.
(String?, Json?) recvFields({required String date, required String no, required String amount, required String note}) {
  final a = double.tryParse(amount.trim()) ?? double.nan;
  if (!(a > 0)) return ('أدخل مبلغ الوصل', null);
  return (null, {'date': date, 'no': no.trim(), 'amount': tidy(a), 'note': note.trim()});
}

typedef LedgerPlan = List<Map<String, dynamic>> Function(Map<String, Json?>);

Json _live(Map<String, Json?> docs, String path) {
  final e = docs[path];
  if (e == null || truthy(e['del'])) throw StateError('gone');
  return e;
}

/// A new receipt or payment (lgPayForm without ev): the record whole where
/// nothing is, and a payment's supplier added when new (puUpsertSupplier).
LedgerPlan planPayNew(String kind, String id, Json fields, {required String now, required String today, String? supplierId}) => (docs) {
      if (docs[ledgerPath(id)] != null) throw StateError('there');
      final rec = <String, dynamic>{'id': id, 'kind': kind, 'createdTs': now, ...fields};
      if (str(rec['date']).isEmpty) rec['date'] = today;
      if (kind == 'pay') rec['net'] = tidy(puNum(rec['gross']) - puNum(rec['disc']));
      return [
        {'m': 'set', 'path': ledgerPath(id), 'data': {...rec, 'upd': now, '_u': now}},
        if (kind == 'pay' && supplierId != null) {'m': 'set', 'path': 'pharmacy_suppliers/$supplierId', 'data': {'id': supplierId, 'name': str(rec['supplier']), 'phone': ''}},
      ];
    };

/// lgPayForm(kind, ev): the form's fields over the record.
LedgerPlan planPayEdit(String id, Json fields, {required String now, required String today, String? supplierId}) => (docs) {
      final e = _live(docs, ledgerPath(id));
      final kind = e['kind'];
      if (kind != 'pay' && kind != 'recv') throw StateError('not a payment');
      final f = <String, dynamic>{...fields};
      if (str(f['date']).isEmpty) f['date'] = today;
      if (kind == 'pay') f['net'] = tidy(puNum(f['gross']) - puNum(f['disc']));
      return [
        {'m': 'setMerge', 'path': ledgerPath(id), 'data': {...f, 'upd': now, '_u': now}},
        if (kind == 'pay' && supplierId != null) {'m': 'set', 'path': 'pharmacy_suppliers/$supplierId', 'data': {'id': supplierId, 'name': str(f['supplier']), 'phone': ''}},
      ];
    };

/// lgPayDel: marked deleted, with when and by whom.
LedgerPlan planPayDelete(String id, {required String now, required String by}) => (docs) {
      final e = _live(docs, ledgerPath(id));
      if (e['kind'] != 'pay' && e['kind'] != 'recv') throw StateError('not a payment');
      return [
        {'m': 'setMerge', 'path': ledgerPath(id), 'data': {'del': true, 'delAt': now, 'delBy': by, 'upd': now, '_u': now}}
      ];
    };
