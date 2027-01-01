// «الملخص المالي» (ledger4.js lgFin, lgFinSaveField, lgStockSaleValue,
// lgSalesByMonth, lgSumData, lgSumCalc, LG_SUMV): the year by month, the
// profit by the stocktake method and from the sale invoices.
import 'customers.dart' show invTotalOf;
import 'js.dart';
import 'ledger.dart';
import 'ledger_bonus.dart' show returnedBonus;
import 'purchases.dart';
import 'stock.dart' show subCountOf;

/// lgFin: the settings kept in the ledger (finset), or their defaults.
Json finOf(PurData d) => d.ledger.where((e) => jsStr(e['id']) == 'finset' && !truthy(e['del'])).firstOrNull ?? {'id': 'finset', 'kind': 'finset', 'margin': 30, 'byYear': <String, dynamic>{}};

/// lgFinSaveField: [k] saved for [year] alone (the margin too, since v1280).
Json finWith(Json fin, int year, String k, Object? v) {
  final f = (jsonCopy(fin) as Map).cast<String, dynamic>();
  final by = f['byYear'] is Map ? (f['byYear'] as Map).cast<String, dynamic>() : <String, dynamic>{};
  f['byYear'] = by;
  final y = by['$year'] is Map ? (by['$year'] as Map).cast<String, dynamic>() : <String, dynamic>{};
  y[k] = v;
  by['$year'] = y;
  return f;
}

/// lgMarginOf: the year's margin (%) and the year it comes from: its own, else
/// the nearest earlier year's (30 back), else the old one for all years
/// (finset.margin) or 30, from 0.
({double v, int from}) marginOf(Json fin, int year) {
  final by = fin['byYear'] is Map ? fin['byYear'] as Map : const {};
  for (var yr = year; yr >= year - 30; yr--) {
    final e = by['$yr'];
    // `v !== undefined && v !== ''`: a null kept there is Number(null), 0
    if (e is Map && e.containsKey('margin') && e['margin'] != '' && numberOf(e['margin']) >= 0) return (v: numberOf(e['margin']), from: yr);
  }
  // `f.margin >= 0`: undefined is false, null counts as 0
  final g = numberAt(fin, 'margin');
  return (v: g >= 0 ? g : 30, from: 0);
}

Object? jsonCopy(Object? v) => v is Map ? {for (final e in v.entries) '${e.key}': jsonCopy(e.value)} : v is List ? [for (final x in v) jsonCopy(x)] : v;

/// lgStockSaleValue: the stock at its sale price, packs and the loose parts
/// (the part's price, else the pack's over its parts).
double stockSaleValue(Iterable<Json> products) => products.fold(0.0, (s, p) {
      final q = intOf(p['qty']), pr = floatOf(p['price']), sc = subCountOf(p);
      final lp = sc > 1 ? (floatOf(p['subPrice']) != 0 ? floatOf(p['subPrice']) : pr / sc) : 0.0;
      final l = intOf(p['loose']);
      return s + (q > 0 ? q : 0) * pr + (sc > 1 ? (l > 0 ? l : 0) * lp : 0);
    });

/// LG_SUMV: what the table and the print show (kept on this phone).
const sumViews = [('unrec', 'عمود غير مقطوع'), ('xfer', 'عمود مرسل'), ('exp', 'عمود تالف'), ('bonus', 'عمود بونص'), ('res', 'جدول نتائج السنة والحكم'), ('act', 'جدول الربح الفعلي من الفواتير')];
const sumHeads = {'unrec': 'غير مقطوع', 'xfer': 'مرسل', 'exp': 'تالف', 'bonus': 'بونص'};

class SumMonth {
  SumMonth(this.m);
  final String m;
  double ord = 0, recv = 0, unrec = 0, xfer = 0, exp = 0, bonus = 0, disc = 0, paid = 0, profitB = 0;
  double of(String k) => switch (k) { 'ord' => ord, 'recv' => recv, 'unrec' => unrec, 'xfer' => xfer, 'exp' => exp, 'bonus' => bonus, 'disc' => disc, 'paid' => paid, _ => profitB };
}

/// lgSalesByMonth: the issued sale invoices of [year], by month (their cost
/// saved when issued); lines with no cost counted apart.
typedef SalesYear = ({Map<String, ({double rev, double cost, double costRev})> by, int miss, int cnt});

SalesYear salesByMonth(Iterable<Json> invoices, int year) {
  final by = <String, ({double rev, double cost, double costRev})>{};
  var miss = 0, cnt = 0;
  for (final b in invoices) {
    if (!truthy(b['issued']) || truthy(b['cancelled']) || (str(b['date']).length < 4 || str(b['date']).substring(0, 4) != '$year')) continue;
    cnt++;
    final items = [for (final it in (b['items'] is List ? b['items'] as List : const [])) if (it is Map) it];
    final sub = items.fold(0.0, (s, it) => s + floatOf(it['qty']) * floatOf(it['price']));
    final t = invTotalOf(b), m = str(b['date']).length >= 7 ? str(b['date']).substring(0, 7) : str(b['date']);
    var e = by[m] ?? (rev: 0.0, cost: 0.0, costRev: 0.0);
    e = (rev: e.rev + t, cost: e.cost, costRev: e.costRev);
    for (final it in items) {
      final c = floatOf(it['cost']);
      if (c > 0) {
        final q = floatOf(it['qty']);
        e = (rev: e.rev, cost: e.cost + c * q, costRev: e.costRev + q * floatOf(it['price']) * (sub > 0 ? t / sub : 1));
      } else {
        miss++;
      }
    }
    by[m] = e;
  }
  return (by: by, miss: miss, cnt: cnt);
}

/// lgBonusSaleNet: a line's bonus at its sale price, less what was given back.
double bonusSaleNet(PurData d, Json r, Json l, Map<String, double> pool) {
  final q0 = intOf(l['bonus']);
  if (truthy(l['bc'])) return 0;
  if (q0 <= 0) return puNum(l['bonusSale']);
  final k = '${r['id']}|${l['pid']}';
  pool.putIfAbsent(k, () => returnedBonus(d, jsStr(r['id']), intOf(l['pid'])));
  final take = pool[k]! < q0 ? pool[k]! : q0.toDouble();
  pool[k] = pool[k]! - take;
  return puNum(l['bonusSale']) * (q0 - take) / q0;
}

/// lgSumData.
typedef SumData = ({List<SumMonth> months, SalesYear sales, List<SentTo> sent});

/// What the year sent to one pharmacy, less what came from it.
typedef SentTo = ({String name, double amount});

/// [xfers] of the year by pharmacy, under the name first written; by name.
List<SentTo> sentByPharmacy(Iterable<Json> xfers) {
  final by = <String, SentTo>{};
  for (final e in xfers) {
    final name = str(e['pharmacy']).trim(), k = puKey(name);
    final was = by[k] ?? (name: name.isEmpty ? 'صيدلية غير محددة' : name, amount: 0.0);
    by[k] = (name: was.name, amount: was.amount + (e['dir'] == 'out' ? 1 : -1) * puNum(e['amount']));
  }
  return by.values.toList()..sort((a, b) => arCompare(a.name, b.name));
}

SumData sumData(PurData d, int year, Iterable<Json> invoices, {DateTime? now}) {
  final rows = stmtRows(d, from: '$year-01', to: '$year-12', now: now);
  final sales = salesByMonth(invoices, year);
  List<Json> live(String kind) => [for (final e in d.ledger) if (e['kind'] == kind && !truthy(e['del'])) e];
  final recvs = live('recv'), rets = live('ret'), xfers = live('xfer'), exps = live('exp'), pays = live('pay');
  final months = <SumMonth>[];
  for (var k = 1; k <= 12; k++) {
    final m = '$year-${lgPad(k)}';
    bool inM(Json e) => lgMonthOfDate(e['date']) == m;
    final x = SumMonth(m)
      ..ord = stmtSum(rows.where((r) => r.m == m)).net
      ..recv = recvs.where(inM).fold(0.0, (s, e) => s + puNum(e['amount']))
      ..unrec = rets.where((e) => e['mode'] == 'unrec' && inM(e)).fold(0.0, (s, e) => s + puNum(e['amount']))
      ..xfer = xfers.where(inM).fold(0.0, (s, e) => s + (e['dir'] == 'out' ? 1 : -1) * puNum(e['amount']))
      ..exp = exps.where(inM).fold(0.0, (s, e) => s + puNum(e['amount']))
      ..disc = pays.where(inM).fold(0.0, (s, e) => s + puNum(e['disc']))
      ..paid = pays.where(inM).fold(0.0, (s, e) => s + puNum(e['gross']));
    final pool = <String, double>{};
    var bonus = 0.0;
    for (final r in d.purchases) {
      if (truthy(r['cancelled']) || puMonthOf(r, now: now) != m) continue;
      for (final l in puLines(r)) {
        bonus += bonusSaleNet(d, r, l, pool);
      }
    }
    for (final e in d.ledger) {
      if ((e['kind'] == 'bimp' || e['kind'] == 'breq') && !truthy(e['del']) && (str(e['date']).length >= 7 ? str(e['date']).substring(0, 7) : str(e['date'])) == m) bonus += puNum(e['sale']);
    }
    x.bonus = bonus;
    final sm = sales.by[m];
    x.profitB = sm == null ? 0 : sm.costRev - sm.cost;
    months.add(x);
  }
  final inYear = {for (final x in months) x.m};
  return (months: months, sales: sales, sent: sentByPharmacy(xfers.where((e) => inYear.contains(lgMonthOfDate(e['date'])))));
}

double sumTotal(SumData d, String k) => d.months.fold(0.0, (s, x) => s + x.of(k));

/// lgSumCalc: the stocktake method (the Excel formula).
typedef SumCalc = ({Json y, double m, double opening, double closing, double autoClosing, double p, double r, double openCost, double closeCost, double cogs, double profit, double pct, double growth, double growthPct, double disc});

SumCalc sumCalc(int year, SumData d, Json fin, double autoClosing) {
  final by = fin['byYear'] is Map ? fin['byYear'] as Map : const {};
  final y = by['$year'] is Map ? (by['$year'] as Map).cast<String, dynamic>() : <String, dynamic>{};
  final prev = by['${year - 1}'] is Map ? by['${year - 1}'] as Map : const {};
  final mg = marginOf(fin, year).v / 100;
  bool set(Object? v) => v != null && v != '';
  final opening = set(y['opening']) ? floatOf(y['opening']).toDouble() : (set(prev['closing']) ? floatOf(prev['closing']).toDouble() : 0.0);
  final closing = set(y['closing']) ? floatOf(y['closing']).toDouble() : autoClosing;
  final p = sumTotal(d, 'ord'), r = sumTotal(d, 'recv'), openCost = opening / (1 + mg), closeCost = closing / (1 + mg);
  var cogs = openCost + p - closeCost;
  if (truthy(y['incUnrec'])) cogs -= sumTotal(d, 'unrec');
  if (truthy(y['incXfer'])) cogs -= sumTotal(d, 'xfer');
  final disc = sumTotal(d, 'disc');
  var profit = r - cogs;
  if (truthy(y['incDisc'])) profit += disc;
  return (
    y: y,
    m: mg,
    opening: opening,
    closing: closing,
    autoClosing: autoClosing,
    p: p,
    r: r,
    openCost: openCost,
    closeCost: closeCost,
    cogs: cogs,
    profit: profit,
    pct: r > 0 ? profit / r : 0,
    growth: closeCost - openCost,
    growthPct: openCost > 0 ? (closeCost - openCost) / openCost : 0,
    disc: disc,
  );
}

/// lgFinSaveField: one setting changed on the settings as the server has
/// them (so another phone's change to another field stays), written whole.
List<Map<String, dynamic>> Function(Map<String, Json?>) planFinField(int year, String k, Object? v, {required String now}) => (docs) {
      final old = docs[ledgerPath('finset')];
      final base = old == null || truthy(old['del']) ? <String, dynamic>{'id': 'finset', 'kind': 'finset', 'margin': 30, 'byYear': <String, dynamic>{}} : old;
      final f = finWith(base, year, k, v);
      return [
        {
          'm': 'set',
          'path': ledgerPath('finset'),
          // the old margin for all years kept as it is: a year without its own still goes by it
          'data': {'id': 'finset', 'kind': 'finset', if (f.containsKey('margin')) 'margin': f['margin'], 'byYear': f['byYear'], 'upd': now, '_u': now},
        },
      ];
    };

/// The five tables under the year's summary (app only, Saad 1/1/2027). Their
/// switches sit with the other «ما يظهر في الجدول والطباعة» ones and show or
/// hide each on the screen and on paper; they touch no figure.
const sumBoxViews = [
  ('p_open', 'جدول جرد السنة السابقة'),
  ('p_close', 'جدول المخزون الختامي'),
  ('p_unrec', 'جدول المردود غير المقطوع'),
  ('p_xfer', 'جدول المرسل للصيدليات الأخرى'),
  ('p_disc', 'جدول خصم المذاخر'),
];

/// [rows] are the lines above the value: a name and its amount.
typedef SumBox = ({String key, String title, String value, List<(String, String)> rows});

List<SumBox> sumBoxes(int year, SumData d, SumCalc c, Json fin) {
  final by = fin['byYear'] is Map ? fin['byYear'] as Map : const {};
  final prev = by['${year - 1}'] is Map ? by['${year - 1}'] as Map : const {};
  bool set(Object? v) => v != null && v != '';
  String money(double v) {
    final n = jsRound(v);
    // a minus stays at the left of its number inside Arabic
    return '${n < 0 ? '\u200E' : ''}${fmtNum(n)} د.ع';
  }
  return [
    (key: 'p_open', title: 'جرد السنة السابقة (جرد ${year - 1})', value: set(c.y['opening']) || set(prev['closing']) ? money(c.opening) : 'غير محفوظ', rows: const []),
    (key: 'p_close', title: 'المخزون الختامي (جرد $year)', value: money(c.closing), rows: const []),
    (key: 'p_unrec', title: 'المردود غير المقطوع', value: money(sumTotal(d, 'unrec')), rows: const []),
    (key: 'p_xfer', title: 'المواد المرسلة للصيدليات الأخرى (الصافي)', value: money(sumTotal(d, 'xfer')), rows: [for (final s in d.sent) (s.name, money(s.amount))]),
    (key: 'p_disc', title: 'خصم المذاخر عند الدفع', value: money(c.disc), rows: const []),
  ];
}

/// «نتائج السنة — طريقة الجرد»: the nine lines, on the screen and on paper.
List<(String, String)> sumResultLines(SumCalc c) {
  final y = c.y, m = (c.m * 100).toStringAsFixed(0);
  return [
    ('الرصيد السابق (بسعر البيع) ÷ (1 + $m%) = بالكلفة', fmtNum(jsRound(c.openCost))),
    ('+ الطلبيات الصافية (المشتريات)', fmtNum(c.p)),
    ('− مبلغ الجرد الأخير ÷ (1 + $m%) = بالكلفة', fmtNum(jsRound(c.closeCost))),
    ('كلفة البضاعة المباعة${truthy(y['incUnrec']) || truthy(y['incXfer']) ? ' (بعد التعديلات)' : ''}', fmtNum(jsRound(c.cogs))),
    ('المقبوض من الحسابات (الإيراد)${truthy(y['incDisc']) ? ' + خصومات التسديد ${fmtNum(c.disc)}' : ''}', fmtNum(c.r + (truthy(y['incDisc']) ? c.disc : 0))),
    ('الربح', fmtNum(jsRound(c.profit))),
    ('نسبة الربح', '${(c.pct * 100).toStringAsFixed(2)}%'),
    ('مقدار النمو في المخزون (بالكلفة)', fmtNum(jsRound(c.growth))),
    ('نسبة النمو', '${(c.growthPct * 100).toStringAsFixed(1)}%'),
  ];
}
