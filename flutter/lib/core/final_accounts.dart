// «الحسابات الختامية التفصيلية» (app only, Saad 1/1/2027): the year's income
// statement. It reads what «الملخص المالي» reads and changes none of it.
//
// - Sales are on the accrual basis: the cash received, plus what customers owe
//   at the end of the year, less what they owed at its start, plus the cash
//   purchases (paid out of the sales money before it is recorded as received,
//   Saad 1/1/2027), which are bought goods as well.
// - A return not cut from a statement leaves the cost of sales once: one cut
//   within the year is already out of the purchases.
// - The stocktakes are kept at sale prices: they are brought to cost with the
//   year's margin, and said to be estimates.
// - Expired and damaged goods leave the cost of sales and are shown as a loss.
// - Consignment with another pharmacy counts only as far as it was settled,
//   unless [consignNow].
// - A part of the year (whole months) has no cost of sales and no profit: the
//   stocktake is taken once a year.
import 'customers.dart' show invTotalOf, paymentsOf;
import 'expenses.dart' show exOwn;
import 'js.dart';
import 'ledger.dart';
import 'ledger_sum.dart';
import 'purchases.dart';

/// What customers owed when [day] (yyyy-mm-dd) ended, from the invoices.
double debtAt(Iterable<Json> invoices, String day) {
  var owed = 0.0;
  for (final b in invoices) {
    if (!truthy(b['issued']) || truthy(b['cancelled']) || _day(b['date']).compareTo(day) > 0) continue;
    // paid '' or absent: paid in full when issued
    if (b['paid'] == null || b['paid'] == '') continue;
    var paid = floatOf(b['paid']).toDouble();
    for (final p in paymentsOf(b)) {
      if (_day(truthy(p['at']) ? p['at'] : b['date']).compareTo(day) > 0) paid -= floatOf(p['amount']);
    }
    final left = invTotalOf(b) - paid;
    if (left > 0) owed += left;
  }
  return owed;
}

String _day(Object? v) {
  final t = str(v);
  return t.length > 10 ? t.substring(0, 10) : t;
}

/// Is [m] (yyyy-mm) within the months [from]..[to] of [year]?
bool _within(String m, int year, int from, int to) => m.compareTo('$year-${lgPad(from)}') >= 0 && m.compareTo('$year-${lgPad(to)}') <= 0;

/// The cash purchase lists of the months, less their returns; the statements
/// leave them out.
double cashPurchases(PurData d, int year, {int from = 1, int to = 12, DateTime? now}) {
  var out = 0.0;
  for (final r in d.purchases) {
    if (truthy(r['cancelled']) || puIsBonusOnly(r) || !truthy(r['cash']) || !_within(puMonthOf(r, now: now), year, from, to)) continue;
    final back = d.returns.where((e) => e['listId'] == r['id'] && e['mode'] == 'net').fold(puNum(r['returnAmt']), (s, e) => s + puNum(e['amount']));
    out += puTotalOf(r) - back;
  }
  return out;
}

/// What still has to leave the year's cost for returns outside the statements:
/// those made in the year and not cut within it, less those of earlier years
/// that this year's statements cut.
double uncutReturns(PurData d, int year, {int from = 1, int to = 12}) {
  var out = 0.0;
  for (final e in d.returns) {
    if (e['mode'] != 'unrec') continue;
    final made = lgMonthOfDate(e['date']), cut = str(e['deductMonth']);
    final cutHere = _within(cut, year, from, to);
    if (_within(made, year, from, to) && !cutHere) out += puNum(e['amount']);
    if (made.compareTo('$year-${lgPad(from)}') < 0 && cutHere) out -= puNum(e['amount']);
  }
  return out;
}

/// Transfers of the year, what was sent less what came: those that count, and
/// the consignment still open (out of the figures).
({double counted, double open}) transfersOf(PurData d, int year, {required bool consignNow, int from = 1, int to = 12}) {
  final credit = <String, double>{}, consign = <String, double>{}, money = <String, double>{};
  var cash = 0.0;
  for (final e in d.ledger) {
    if (truthy(e['del']) || (e['kind'] != 'xfer' && e['kind'] != 'xpay') || !_within(lgMonthOfDate(e['date']), year, from, to)) continue;
    final k = puKey(e['pharmacy']), a = puNum(e['amount']);
    if (e['kind'] == 'xpay') {
      money[k] = (money[k] ?? 0) + (e['dir'] == 'recv' ? a : -a);
      continue;
    }
    final signed = e['dir'] == 'out' ? a : -a;
    if (e['mode'] == 'consign') {
      consign[k] = (consign[k] ?? 0) + signed;
    } else if (e['mode'] == 'cash') {
      cash += signed;
    } else {
      credit[k] = (credit[k] ?? 0) + signed;
    }
  }
  var counted = cash + credit.values.fold(0.0, (s, v) => s + v), open = 0.0;
  for (final e in consign.entries) {
    // the money between the two pays the credit transfers first, then these
    final left = (money[e.key] ?? 0) - (credit[e.key] ?? 0), c = e.value;
    final settled = consignNow ? c : (c >= 0 ? left.clamp(0, c).toDouble() : left.clamp(c, 0).toDouble());
    counted += settled;
    open += c - settled;
  }
  return (counted: counted, open: open);
}

typedef FinalAccounts = ({
  double cash, double cashBuys, double debtOpen, double debtClose, double sales,
  double opening, double purchases, double unrec, double transfers, double consignOpen, double expired, double closing, double cogs,
  double gross, double discounts, Map<String, double> expenses, double expensesTotal, double net, double own,
  double bonus, double growth, double margin,
  bool openingKnown, bool closingSaved, bool noReceipts,
  int from, int to,
  // a stocktake at cost taken in place of the estimate, by its name; null: the estimate
  String? openBasis, String? closeBasis,
  // the profit share taken off each stocktake's sale value for its estimate
  double openMargin, double closeMargin,
});

/// A saved count at cost, and what it is called on the statement.
typedef CountBasis = ({double value, String label});

FinalAccounts finalAccounts(int year, PurData d, Iterable<Json> invoices, Iterable<Json> expenses, double stockNow, {required bool consignNow, int from = 1, int to = 12, DateTime? now, CountBasis? openCount, CountBasis? closeCount, double? openMargin, double? closeMargin}) {
  final fin = finOf(d);
  final data = sumData(d, year, invoices, now: now);
  final c = sumCalc(year, data, fin, stockNow);
  final by = fin['byYear'] is Map ? fin['byYear'] as Map : const {};
  final prev = by['${year - 1}'] is Map ? by['${year - 1}'] as Map : const {};
  bool set(Object? v) => v != null && v != '';

  final debtOpen = debtAt(invoices, from == 1 ? '${year - 1}-12-31' : '$year-${lgPad(from - 1)}-31'), debtClose = debtAt(invoices, '$year-${lgPad(to)}-31');
  final cashBuys = cashPurchases(d, year, from: from, to: to, now: now);
  final months = data.months.sublist(from - 1, to);
  double total(String k) => months.fold(0.0, (s, m) => s + m.of(k));
  final received = total('recv'), ordered = total('ord');

  final unrec = uncutReturns(d, year, from: from, to: to), expired = total('exp');
  final x = transfersOf(d, year, consignNow: consignNow, from: from, to: to);
  final om = openMargin ?? c.m, cm = closeMargin ?? c.m;
  final openCost = openCount?.value ?? c.openCost * (1 + c.m) / (1 + om), closeCost = closeCount?.value ?? c.closeCost * (1 + c.m) / (1 + cm);
  final cogs = openCost + ordered + cashBuys - unrec - x.counted - expired - closeCost;

  final byCat = <String, double>{};
  var own = 0.0;
  for (final e in expenses) {
    if (truthy(e['del']) || !_within(str(e['date']).length >= 7 ? str(e['date']).substring(0, 7) : '', year, from, to)) continue;
    final a = floatOf(e['amount']).toDouble();
    if (e['cat'] == exOwn) {
      own += a;
    } else {
      byCat[str(e['cat'])] = (byCat[str(e['cat'])] ?? 0) + a;
    }
  }
  final spent = byCat.values.fold(0.0, (s, v) => s + v);
  final sales = received + cashBuys + debtClose - debtOpen;
  final gross = sales - cogs;
  return (
    cash: received,
    cashBuys: cashBuys,
    debtOpen: debtOpen,
    debtClose: debtClose,
    sales: sales,
    opening: openCost,
    purchases: ordered,
    unrec: unrec,
    transfers: x.counted,
    consignOpen: x.open,
    expired: expired,
    closing: closeCost,
    cogs: cogs,
    gross: gross,
    discounts: total('disc'),
    expenses: byCat,
    expensesTotal: spent,
    net: gross + total('disc') - expired - spent,
    own: own,
    bonus: total('bonus'),
    growth: closeCost - openCost,
    margin: c.m,
    openingKnown: openCount != null || set(c.y['opening']) || set(prev['closing']),
    closingSaved: closeCount != null || set(c.y['closing']),
    openBasis: openCount?.label,
    closeBasis: closeCount?.label,
    openMargin: om,
    closeMargin: cm,
    noReceipts: received == 0,
    from: from,
    to: to,
  );
}

/// One line of the statement. [tone]: above 0 a profit, below 0 a loss.
typedef FinalLine = ({String name, String value, bool total, int tone, String? badge, String? note});
typedef FinalSection = ({String key, String title, List<FinalLine> rows});

String _money(double v) {
  final n = jsRound(v);
  // a minus stays at the left of its number inside Arabic
  return '${n < 0 ? '\u200E' : ''}${fmtNum(n)}';
}

String _percent(double part, double of) => of > 0 ? '${part < 0 ? '\u200E' : ''}${(part / of * 100).toStringAsFixed(1)}%' : '—';

FinalLine _line(String name, String value, {bool total = false, int tone = 0, String? badge, String? note}) => (name: name, value: value, total: total, tone: tone, badge: badge, note: note);

/// The statement as it is shown and printed.
List<FinalSection> finalSections(int year, FinalAccounts f, {required bool invoicesComplete}) {
  String by(double m) => 'تقديري ÷ ${(1 + m).toStringAsFixed(2)}';
  final estOpen = by(f.openMargin), estClose = by(f.closeMargin);
  final growthBadge = f.openBasis != null && f.closeBasis != null ? null : (estOpen == estClose ? estOpen : 'تقديري');
  final incomplete = invoicesComplete ? null : 'الفواتير لم يكتمل تحميلها';
  int sign(double v) => v < 0 ? -1 : (v > 0 ? 1 : 0);
  final whole = f.from == 1 && f.to == 12;
  final end = whole ? 'في نهاية $year' : 'في نهاية شهر ${f.to}';
  final start = f.from == 1 ? 'من سنة ${year - 1}' : 'من قبل شهر ${f.from}';
  final all = <FinalSection>[
    (key: 'fa-sales', title: 'الإيرادات (بالدينار)', rows: [
      _line('المقبوض من الحسابات', _money(f.cash), note: '(تأكد أن هذا المبلغ المسجل لن تحدث عليه أي تغييرات)'),
      _line('+ قوائم الشراء النقدي (دُفعت من فلوس البيع)', _money(f.cashBuys)),
      _line('+ ذمم الزبائن غير المحصّلة $end', _money(f.debtClose), badge: incomplete),
      _line('− ذمم الزبائن المرحّلة $start', _money(f.debtOpen), badge: incomplete),
      _line('صافي مبيعات الصيدلية', _money(f.sales), total: true),
    ]),
    (key: 'fa-cogs', title: 'كلفة البضاعة المباعة', rows: [
      _line('جرد ${year - 1} بالكلفة (أول المدة)', _money(f.opening), badge: f.openBasis ?? (f.openingKnown ? estOpen : 'غير محفوظ: محسوب صفراً')),
      _line('+ الطلبيات الصافية', _money(f.purchases)),
      _line('+ قوائم الشراء النقدي', _money(f.cashBuys)),
      _line('− المردود الذي لم يُقتطع من الكشوف', _money(f.unrec)),
      _line('− المناقلة الصافية إلى الصيدليات', _money(f.transfers)),
      _line('− المنتهي والتالف (يُحسب خسارة في الأسفل)', _money(f.expired)),
      _line('− جرد $year بالكلفة (آخر المدة)', _money(f.closing), badge: f.closeBasis ?? (f.closingSaved ? estClose : '$estClose • قيمة المخزن الحالية'),
          note: (f.openBasis == null) != (f.closeBasis == null) ? 'أحد الجردين فعلي والآخر تقديري، فالربح يتأثر بالفرق بين الطريقتين' : null),
      _line('كلفة البضاعة المباعة', _money(f.cogs), total: true),
      if (f.consignOpen != 0) _line('على التصريف ولم يُحاسَب عليه (غير محتسب)', _money(f.consignOpen)),
    ]),
    (key: 'fa-profit', title: 'الربح والخسارة', rows: [
      _line('مجمل الربح (صافي المبيعات − الكلفة)', _money(f.gross), total: true, tone: sign(f.gross)),
      _line('نسبة مجمل الربح من صافي المبيعات', _percent(f.gross, f.sales)),
      _line('+ إيرادات أخرى: خصم المذاخر عند الدفع', _money(f.discounts)),
      _line('− خسارة المنتهي والتالف', _money(f.expired)),
      for (final e in f.expenses.entries) _line('− ${e.key}', _money(e.value)),
      _line('− مجموع مصاريف التشغيل', _money(f.expensesTotal), total: true),
      _line('صافي الربح', _money(f.net), total: true, tone: sign(f.net)),
      _line('نسبة صافي الربح من صافي المبيعات', _percent(f.net, f.sales)),
    ]),
    (key: 'fa-own', title: 'السحوبات الشخصية', rows: [
      _line('سحوبات المالك (ليست مصروفاً)', _money(f.own)),
      _line('المتبقي من صافي الربح بعد السحوبات', _money(f.net - f.own), total: true, tone: sign(f.net - f.own)),
    ]),
    (key: 'fa-kpi', title: 'مؤشرات', rows: [
      _line('قيمة البونص المجاني (بسعر البيع)', _money(f.bonus)),
      _line('نمو المخزون بالكلفة', _money(f.growth), badge: growthBadge),
      _line('نسبة نمو المخزون', _percent(f.growth, f.opening), badge: growthBadge),
    ]),
  ];
  if (whole) return all;
  return [
    all.first,
    (key: 'fa-buys', title: 'مشتريات الفترة', rows: [
      _line('الطلبيات الصافية', _money(f.purchases)),
      _line('+ قوائم الشراء النقدي', _money(f.cashBuys)),
      _line('− المردود الذي لم يُقتطع من الكشوف', _money(f.unrec)),
      _line('− المناقلة الصافية إلى الصيدليات', _money(f.transfers)),
      _line('صافي مشتريات الفترة', _money(f.purchases + f.cashBuys - f.unrec - f.transfers), total: true),
    ]),
    (key: 'fa-spent', title: 'مصاريف وإيرادات أخرى', rows: [
      for (final e in f.expenses.entries) _line(e.key, _money(e.value)),
      _line('مجموع مصاريف التشغيل', _money(f.expensesTotal), total: true),
      _line('سحوبات المالك', _money(f.own)),
      _line('خسارة المنتهي والتالف', _money(f.expired)),
      _line('خصم المذاخر عند الدفع', _money(f.discounts)),
      _line('قيمة البونص المجاني (بسعر البيع)', _money(f.bonus)),
    ]),
  ];
}
