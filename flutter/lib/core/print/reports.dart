// The printed registers, as the web's print sheets (ledger.js renderPuMonth and
// lgRenderRet, ledger2.js lgPayRender and lgRenderBalances, ledger3.js
// lgRenderXfer): the letterhead, the tables, the total and its words.
import '../js.dart';
import '../ledger.dart';
import '../ledger_pay.dart';
import '../ledger_xfer.dart';
import '../purchases.dart';
import 'document.dart';
import 'words.dart';

/// A cell taken by the one before it (colspan).
const spanned = '\u0000';

String _date(Object? iso) {
  final p = str(iso).split('-');
  return p.length == 3 ? '${p[2]}/${p[1]}/${p[0]}' : str(iso);
}

String _num(Object? v) => puNum(v) != 0 ? fmtNum(v) : '';

List<Block> _head(InvMeta m, String title, String under) => [
      const Block('shop', ['صيدلية الديوان']),
      if (m.addr.isNotEmpty) Block('line', [m.addr]),
      if (m.phone.isNotEmpty) Block('line', ['هاتف: ${ltr(m.phone)}']),
      Block('title', [title]),
      Block('date', [under]),
    ];

/// «سجل الطلبيات» of a month or a year; [detail] adds each list's returns,
/// [group] a line over every supplier's lists.
List<Block> monthLogDoc(InvMeta m, List<StmtRow> rows, {required bool year, required String label, required String sup, required bool group, required bool detail, required Set<String> closed}) {
  final sum = stmtSum(rows);
  final out = _head(m, year ? 'سجل الطلبيات السنوي' : 'سجل الطلبيات الشهري', '$label${sup.isNotEmpty ? ' — $sup' : ''}');
  if (year) {
    out.add(const Block('thead', ['الشهر', 'عدد القوائم', 'المبلغ', 'المردود', 'الصافي', 'الحالة']));
    for (var k = 1; k <= 12; k++) {
      final month = '$label-${lgPad(k)}';
      final t = stmtSum(rows.where((x) => x.m == month));
      out.add(Block('tr', [lgMonthLabel(month), '${t.n}', fmtNum(t.total), _num(t.ret), fmtNum(t.net), closed.contains(month) ? 'مُغلق' : '']));
    }
    out.add(Block('tfoot', ['المجموع السنوي', '${sum.n}', fmtNum(sum.total), fmtNum(sum.ret), fmtNum(sum.net), '']));
    if (sup.isEmpty) {
      out.add(const Block('h', ['حسب المذخر']));
      out.add(const Block('thead', ['المذخر', 'عدد القوائم', 'المبلغ', 'المردود', 'الصافي']));
      for (final g in stmtBySupplier(rows)) {
        out.add(Block('tr', [g.name, '${g.sum.n}', fmtNum(g.sum.total), _num(g.sum.ret), fmtNum(g.sum.net)]));
      }
    }
  }
  if (!year || detail) {
    if (year) out.add(const Block('h', ['تفصيل القوائم']));
    out.add(const Block('thead', ['#', '✓', 'المذخر', 'القائمة', 'التاريخ', 'المبلغ', 'المردود', 'الصافي']));
    String? last;
    for (final (i, x) in rows.indexed) {
      if (group && last != puKey(x.sup)) {
        last = puKey(x.sup);
        final t = stmtSum(rows.where((y) => puKey(y.sup) == last));
        out.add(Block('grp', [x.sup, spanned, spanned, spanned, spanned, fmtNum(t.total), _num(t.ret), fmtNum(t.net)]));
      }
      final ck = truthy(x.rec['stmt']) ? '✓' : '';
      if (x.t == 'inv') {
        final r = x.r!;
        out.add(Block('tr', ['${i + 1}', ck, x.sup, ltr(x.no), '${_date(x.date)}${truthy(r['useEntry']) ? ' *' : ''}', fmtNum(x.total), _num(x.ret), fmtNum(x.net)]));
        if (detail) {
          for (final e in x.subs) {
            final t = 'مردود: ${str(e['reason'])}${truthy(e['cnNo']) ? ' — فاتورة مردود ${jsStr(e['cnNo'])}' : ''}';
            out.add(Block('sub', ['', '', t, spanned, spanned, '', fmtNum(e['amount']), '']));
          }
        }
      } else {
        final text = '${stmtRowLabel(x)}${x.no.isNotEmpty ? ' — ${x.no}' : ''}';
        out.add(Block('adj', ['${i + 1}', ck, x.sup, text, spanned, '', fmtNum(x.ret), fmtNum(x.net)]));
      }
    }
    if (rows.isEmpty) {
      out.add(const Block('tr', ['لا توجد قوائم في هذه الفترة.', spanned, spanned, spanned, spanned, spanned, spanned, spanned]));
    } else {
      out.add(Block('tfoot', ['المجموع', spanned, spanned, spanned, spanned, fmtNum(sum.total), fmtNum(sum.ret), fmtNum(sum.net)]));
    }
  }
  out.add(Block('grand', [year ? 'المجموع السنوي' : 'المجموع الشهري', '${fmtNum(sum.net)} د.ع']));
  if (sum.net > 0) out.add(Block('words', ['المبلغ كتابةً: ${numberToArabicWords(sum.net)} دينار عراقي فقط لا غير']));
  return out;
}

/// «المردود غير المقطوع» ([unrec]) or «سجل المردود إلى المذاخر».
List<Block> returnsDoc(InvMeta m, List<Json> arr, {required bool unrec, required String sup}) {
  final total = arr.fold(0.0, (t, e) => t + puNum(e['amount']));
  return [
    ..._head(m, unrec ? 'المردود غير المقطوع' : 'سجل المردود إلى المذاخر', sup.isEmpty ? 'كل المذاخر' : sup),
    const Block('thead', ['#', 'الكشف', 'التاريخ', 'المذخر', 'قائمة الشراء', 'السبب', 'فاتورة المردود', 'المبلغ']),
    for (final (i, e) in arr.indexed)
      Block('tr', [
        '${i + 1}',
        truthy(e['stmt']) ? '✓' : '',
        _date(e['date']),
        str(e['supplier']),
        ltr(str(e['listNo']).isEmpty ? 'عام' : str(e['listNo'])),
        str(e['reason']),
        truthy(e['cnNo']) ? ltr('${jsStr(e['cnNo'])}${str(e['cnDate']).isNotEmpty ? ' / ${_date(e['cnDate'])}' : ''}') : '—',
        fmtNum(e['amount']),
      ]),
    if (arr.isNotEmpty) Block('tfoot', ['المجموع', spanned, spanned, spanned, spanned, spanned, spanned, fmtNum(total)]),
  ];
}

/// «وصولات التسديد المقبوضة من الحسابات»; [months] adds a month table.
List<Block> receiptsDoc(InvMeta m, List<Json> arr, {required String label, required bool months}) {
  final total = arr.fold(0.0, (t, e) => t + puNum(e['amount']));
  final out = _head(m, 'وصولات التسديد المقبوضة من الحسابات', label);
  if (months) {
    out.add(const Block('thead', ['الشهر', 'المقبوض']));
    for (final month in _months(arr)) {
      out.add(Block('tr', [lgMonthLabel(month), fmtNum(_of(arr, month, 'amount'))]));
    }
  }
  out.add(const Block('thead', ['#', 'رقم الوصل', 'التاريخ', 'المبلغ', 'ملاحظات']));
  String? last;
  void flush() {
    if (last != null) out.add(Block('grp', ['مجموع شهر ${lgMonthLabel(last)}', spanned, spanned, fmtNum(_of(arr, last, 'amount')), '']));
  }

  for (final (i, e) in arr.indexed) {
    final month = lgMonthOfDate(e['date']);
    if (month != last) {
      flush();
      last = month;
    }
    out.add(Block('tr', ['${i + 1}', ltr(str(e['no'])), _date(e['date']), fmtNum(e['amount']), str(e['note'])]));
  }
  flush();
  if (arr.isEmpty) {
    out.add(const Block('tr', ['لا توجد وصولات.', spanned, spanned, spanned, spanned]));
  } else {
    out.add(Block('tfoot', ['المجموع', spanned, spanned, fmtNum(total), '']));
  }
  return out;
}

/// «التسديد للمذاخر والخصومات»; [months] adds a month table.
List<Block> paymentsDoc(InvMeta m, List<Json> arr, {required String label, required String sup, required bool months}) {
  final gross = arr.fold(0.0, (t, e) => t + puNum(e['gross'])), disc = arr.fold(0.0, (t, e) => t + puNum(e['disc']));
  final out = _head(m, 'التسديد للمذاخر والخصومات', '$label${sup.isNotEmpty ? ' — $sup' : ''}');
  if (months) {
    out.add(const Block('thead', ['الشهر', 'المسدَّد', 'الخصم']));
    for (final month in _months(arr)) {
      out.add(Block('tr', [lgMonthLabel(month), fmtNum(_of(arr, month, 'gross')), fmtNum(_of(arr, month, 'disc'))]));
    }
  }
  out.add(const Block('thead', ['#', '✓', 'التاريخ', 'المذخر', 'من سدّد', 'الوصل/القيد', 'المبلغ', '%', 'الخصم']));
  for (final (i, e) in arr.indexed) {
    out.add(Block('tr', ['${i + 1}', truthy(e['stmt']) ? '✓' : '', _date(e['date']), str(e['supplier']), lgBy[e['by']] ?? '', ltr(str(e['no'])), fmtNum(e['gross']), _num(e['pct']), _num(e['disc'])]));
  }
  if (arr.isEmpty) {
    out.add(const Block('tr', ['لا توجد تسديدات.', spanned, spanned, spanned, spanned, spanned, spanned, spanned, spanned]));
  } else {
    out.add(Block('tfoot', ['المجموع', spanned, spanned, spanned, spanned, spanned, fmtNum(gross), '', fmtNum(disc)]));
  }
  return out;
}

Iterable<String> _months(List<Json> arr) => ({for (final e in arr) lgMonthOfDate(e['date'])}.toList()..sort());
double _of(List<Json> arr, String month, String key) => arr.where((e) => lgMonthOfDate(e['date']) == month).fold(0.0, (t, e) => t + puNum(e[key]));

/// «أرصدة المذاخر (تقديرية)» on [today].
List<Block> balancesDoc(InvMeta m, List<Balance> arr, {required String today}) {
  double t(double Function(Balance) f) => arr.fold(0.0, (a, x) => a + f(x));
  return [
    ..._head(m, 'أرصدة المذاخر (تقديرية)', _date(today)),
    const Block('thead', ['المذخر', 'المشتريات', 'المردود', 'المسدَّد', 'الخصم', 'المتبقي']),
    for (final x in arr) Block('tr', [x.name, fmtNum(x.buy), fmtNum(x.ret), fmtNum(x.paid), _num(x.disc), fmtNum(x.bal)]),
    Block('tfoot', ['المجموع', fmtNum(t((x) => x.buy)), fmtNum(t((x) => x.ret)), fmtNum(t((x) => x.paid)), fmtNum(t((x) => x.disc)), fmtNum(t((x) => x.bal))]),
  ];
}

/// «كشف المناقلة بين الصيدليات»; [ph] empty: every pharmacy.
List<Block> transfersDoc(InvMeta m, XferData d, {required String ph, required String label}) {
  final one = ph.isNotEmpty;
  // the pharmacy's column is left out when the sheet is one pharmacy's
  List<String> row(List<String> cells) => one ? [cells[0], cells[1], ...cells.sublist(3)] : cells;
  String items(Json e) => e['items'] is List && (e['items'] as List).isNotEmpty ? ltr((e['items'] as List).map((l) => '${jsStr((l as Map)['name'])} ×${jsStr(l['qty'])}').join('، ')) : str(e['note']);
  final sums = 'مُرسل ${fmtNum(d.out)} − مُستلَم ${fmtNum(d.inn)} − دفعات مستلمة ${fmtNum(d.recv)} + دفعات مدفوعة ${fmtNum(d.paid)}';
  return [
    ..._head(m, 'كشف المناقلة بين الصيدليات', '${one ? ph : 'كل الصيدليات'} — $label'),
    Block('thead', row(const ['#', 'التاريخ', 'الصيدلية', 'النوع', 'المواد', 'المبلغ'])),
    for (final (i, e) in d.all.indexed) Block('tr', row(['${i + 1}', _date(e['date']), str(e['pharmacy']), xferLabel(e), items(e), fmtNum(e['amount'])])),
    if (d.all.isEmpty) Block('tr', ['لا توجد حركات في هذه الفترة.', for (var i = 1; i < (one ? 5 : 6); i++) spanned]),
    Block('tfoot', [sums, for (var i = 1; i < (one ? 4 : 5); i++) spanned, fmtNum(d.bal)]),
    Block('grand', ['الصافي ${d.bal >= 0 ? 'المستحق لنا' : 'المستحق علينا'}', '${fmtNum(d.bal.abs())} د.ع']),
  ];
}
