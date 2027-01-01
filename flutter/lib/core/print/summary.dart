// The printed «الملخص المالي»: the months, the five tables whose switch is on,
// the year's results and the profit from the invoices.
import '../js.dart';
import '../ledger.dart';
import '../ledger_sum.dart';
import 'document.dart';

const _heads = {'unrec': 'غير مقطوع', 'xfer': 'مرسل', 'exp': 'تالف', 'bonus': 'بونص'};

List<Block> summaryDoc(int year, SumData d, SumCalc c, InvMeta m, {required List<String> columns, required List<SumBox> boxes, required bool results, required bool actual}) {
  final sales = d.sales;
  return [
    const Block('shop', ['صيدلية الديوان']),
    if (m.addr.isNotEmpty) Block('line', [m.addr]),
    if (m.phone.isNotEmpty) Block('line', ['هاتف: ${ltr(m.phone)}']),
    const Block('title', ['جداول الملخص المالي']),
    Block('date', ['السنوي $year']),
    Block('head', ['الشهر', 'الطلبيات الصافية', 'المقبوض', for (final k in columns) _heads[k]!]),
    for (final x in d.months) Block('month', [lgMonthLabel(x.m), fmtNum(x.ord), fmtNum(x.recv), for (final k in columns) x.of(k) != 0 ? fmtNum(x.of(k)) : '']),
    Block('foot', ['المجموع', fmtNum(sumTotal(d, 'ord')), fmtNum(sumTotal(d, 'recv')), for (final k in columns) fmtNum(sumTotal(d, k))], true),
    // the tables with names take the whole width, so they follow the small ones
    for (final b in boxes)
      if (b.rows.isEmpty) Block('box', [b.title, b.value]),
    for (final b in boxes)
      if (b.rows.isNotEmpty) Block('box', [b.title, b.value, for (final (n, a) in b.rows) ...[n, a]]),
    if (results) ...[
      const Block('cap', ['نتائج السنة']),
      for (final (label, value) in sumResultLines(c)) Block('pair', [label, value]),
    ],
    if (results && !(c.r <= 0 && c.p == 0))
      Block('verdict', ['${c.profit > 0 ? 'الصيدلية رابحة' : c.profit < 0 ? 'الصيدلية خاسرة' : 'متعادلة'} — ${fmtNum(jsRound(c.profit).abs())} د.ع (${(c.pct * 100).toStringAsFixed(1)}% من المقبوض)']),
    if (actual) ...[
      const Block('cap', ['الربح الفعلي من فواتير البيع المسجّلة في التطبيق']),
      if (sales.cnt > 0) ...[
        Block('pair', ['عدد الفواتير', '${sales.cnt}']),
        Block('pair', ['صافي المبيعات', fmtNum(sales.by.values.fold<double>(0, (a, e) => a + e.rev))]),
        Block('pair', ['الربح (سعر البيع − سعر الشراء وقت الإصدار)', fmtNum(jsRound(sumTotal(d, 'profitB')))]),
        if (sales.miss > 0) Block('pair', ['${sales.miss} سطر بلا سعر شراء لم يدخل في الربح.', '']),
      ] else
        const Block('pair', ['لا توجد فواتير بيع صادرة في هذه السنة.', '']),
    ],
  ];
}
