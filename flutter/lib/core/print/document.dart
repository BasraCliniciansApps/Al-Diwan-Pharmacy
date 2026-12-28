// What is printed, as ordered blocks of text: receipt.js rcHtml, the captured
// #billSheet and cuPrint. Pure: lib/ui/print paints it, the golden test
// compares it with the real web.
import '../customers.dart';
import '../js.dart';
import 'words.dart';

/// Keeps a number or a code left-to-right inside Arabic text.
String ltr(Object? s) => '\u2066$s\u2069';

class Block {
  const Block(this.kind, [this.cells = const [], this.bold = false]);
  final String kind;
  final List<String> cells;
  final bool bold;

  String cell(int i) => i < cells.length ? cells[i] : '';

  static final _isolates = RegExp('[\u2066-\u2069]');
  static final _space = RegExp(r'\s+');

  /// The visible text, comparable with what the web shows.
  String get line => [kind, for (final c in cells) c.replaceAll(_isolates, '').replaceAll(_space, ' ').trim(), if (bold) 'bold'].join('|');
}

/// pharmacy/metadata.invMeta over the web's defaultInvMeta().
class InvMeta {
  const InvMeta({this.addr = '', this.phone = defaultPhone, this.lic = '', this.showExpiry = true, this.clear = false, this.ret = 'الأدوية المباعة لا تُرد ولا تُستبدل بعد الاستلام', this.foot = 'شكراً لثقتكم بصيدلية الديوان'});

  /// data.js PHARMACY_WHATSAPP, written as the web writes it.
  static const defaultPhone = '0780 526 1843';

  final String addr, phone, lic, ret, foot;
  final bool showExpiry, clear;

  factory InvMeta.of(Object? stored) {
    const d = InvMeta();
    if (stored is! Map) return d;
    String s(String k, String fallback) => stored.containsKey(k) ? str(stored[k]) : fallback;
    var lic = s('lic', '');
    if (lic.isEmpty) lic = str(stored['reg']);
    return InvMeta(
        addr: s('addr', d.addr), phone: s('phone', d.phone), lic: lic, ret: s('ret', d.ret), foot: s('foot', d.foot),
        showExpiry: stored['exp'] != '0', clear: stored['cl'] == '1');
  }
}

typedef ProductOf = Json? Function(int pid);

String dateDMY(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? '' : '${m[3]}/${m[2]}/${m[1]}';
}

List<Map> _items(Json b) => [for (final x in (b['items'] is List ? b['items'] as List : const [])) if (x is Map) x];

/// invoice.js billPartLbl.
String billPartLabel(Map it, ProductOf product) {
  final pid = intOf(it['pid']);
  final p = pid == 0 ? null : product(pid);
  if (p != null) {
    final size = str(p['subType']);
    if (RegExp(r'^\d+(\.\d+)?$').hasMatch((size.isEmpty ? 'جزء' : size).trim())) return '';
  }
  final type = str(it['partType']);
  return type == 'جزء' && p == null ? '' : type;
}

String _qty(Map it, ProductOf product) {
  final q = fmtNum(floatOf(it['qty']));
  final label = it['unit'] == 'part' ? billPartLabel(it, product) : '';
  return label.isEmpty ? q : '$q $label';
}

/// invoice.js billTotals.
({double sub, double disc, double total, double? paid, double? rem}) billTotals(Json b) {
  final sub = _items(b).fold<double>(0, (s, it) => s + floatOf(it['qty']) * floatOf(it['price']));
  final d = floatOf(b['discount']);
  final disc = d < 0 ? 0.0 : (d > sub ? sub : d);
  final total = sub - disc;
  final paid = b['paid'] == null || b['paid'] == '' ? null : floatOf(b['paid']);
  return (sub: sub, disc: disc, total: total, paid: paid, rem: paid == null ? null : (total - paid > 0 ? total - paid : 0));
}

/// The thermal receipt (rcHtml).
List<Block> thermalDoc(Json b, InvMeta m, ProductOf product, {required DateTime now, DateTime Function(DateTime)? local}) {
  final t = billTotals(b);
  final ts = DateTime.tryParse(str(b['issuedTs']));
  final at = ts == null ? now : (local ?? (d) => d.toLocal())(ts);
  String two(int n) => n.toString().padLeft(2, '0');
  final no = str(b['no']);
  final items = _items(b);
  final pieces = items.fold<double>(0, (s, it) => s + floatOf(it['qty']));
  final words = numberToArabicWords(t.total);
  return [
    const Block('logo'),
    const Block('shop', ['صيدلية الديوان']),
    if (m.addr.isNotEmpty) Block('addr', [m.addr]),
    if (m.phone.isNotEmpty) Block('contact', ['هاتف: ${ltr(m.phone)}']),
    if (m.lic.isNotEmpty) Block('contact', ['رقم التسجيل: ${ltr(m.lic)}']),
    const Block('line'),
    const Block('title', ['فاتورة بيع']),
    if (truthy(b['cancelled'])) const Block('cancelled', ['ملغاة']),
    const Block('line'),
    Block('row', ['رقم الفاتورة', ltr(no.isEmpty ? '—' : no)]),
    Block('row', ['التاريخ', ltr(dateDMY(b['date']))]),
    Block('row', ['الوقت', ltr('${two(at.hour)}:${two(at.minute)}')]),
    if (truthy(b['to'])) Block('row', ['إلى شركة', str(b['to'])]),
    if (truthy(b['customer'])) Block('row', ['الزبون', str(b['customer'])]),
    if (truthy(b['doctor'])) Block('row', ['الطبيب', str(b['doctor'])]),
    const Block('line'),
    for (final (i, it) in items.indexed) ...[
      Block('item', ['${i + 1}', str(it['name'])]),
      if (truthy(it['exp']) && m.showExpiry) Block('exp', ['الصلاحية: ${ltr(str(it['exp']))}']),
      Block('qp', [ltr('${_qty(it, product)} × ${fmtNum(floatOf(it['price']))}'), fmtNum(floatOf(it['qty']) * floatOf(it['price']))]),
    ],
    const Block('line'),
    Block('row', ['عدد المواد', '${fmtNum(items.length)} (${fmtNum(pieces)} قطعة)']),
    Block('row', ['مجموع المواد', fmtNum(t.sub)]),
    if (t.disc != 0) Block('row', ['الخصم', '- ${fmtNum(t.disc)}']),
    Block('total', ['المبلغ الكلي', '${fmtNum(t.total)} د.ع']),
    if (t.paid != null) ...[Block('row', ['المدفوع', fmtNum(t.paid)]), Block('row', ['المتبقي (آجل)', fmtNum(t.rem ?? 0)], true)],
    if (t.total > 0 && words.isNotEmpty) Block('words', ['$words دينار عراقي فقط لا غير']),
    if (truthy(b['notes'])) ...[const Block('line'), Block('notes', ['ملاحظات: ${str(b['notes'])}'])],
    const Block('line'),
    if (m.ret.isNotEmpty) Block('ret', ['سياسة الإرجاع: ${m.ret}']),
    if (m.foot.isNotEmpty) Block('thanks', [m.foot]),
    if (no.isNotEmpty) Block('barcode', [no]),
  ];
}

/// «طباعة تجريبية»: enough to judge the connection, the width, Arabic, the
/// margins, the barcode and the cutter on real paper.
List<Block> testDoc(InvMeta m, {required int width, required DateTime now}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final mm = width == 576 ? 80 : 58;
  return [
    const Block('logo'),
    const Block('shop', ['صيدلية الديوان']),
    if (m.phone.isNotEmpty) Block('contact', ['هاتف: ${ltr(m.phone)}']),
    const Block('line'),
    const Block('title', ['طباعة تجريبية']),
    const Block('line'),
    Block('row', ['عرض الورق', '${ltr(mm)} ملم']),
    Block('row', ['التاريخ', ltr(dateDMY('${now.year}-${two(now.month)}-${two(now.day)}'))]),
    Block('row', ['الوقت', ltr('${two(now.hour)}:${two(now.minute)}')]),
    const Block('line'),
    const Block('item', ['1', 'باراسيتامول شراب للأطفال Paracetamol 120mg/5ml']),
    Block('qp', [ltr('2 × 1,500'), '3,000']),
    const Block('line'),
    const Block('total', ['المبلغ الكلي', '3,000 د.ع']),
    const Block('words', ['إذا قُرئ هذا السطر كاملاً من الطرفين فالعرض صحيح']),
    const Block('barcode', ['TEST-1234']),
  ];
}

/// The A4 sheet (#billSheet as captured).
List<Block> a4Doc(Json b, InvMeta m, ProductOf product) {
  final t = billTotals(b);
  final words = numberToArabicWords(t.total);
  return [
    const Block('logo'),
    const Block('shop', ['صيدلية الديوان']),
    if (m.addr.isNotEmpty) Block('addr', [m.addr]),
    if (m.phone.isNotEmpty || m.lic.isNotEmpty) Block('contact', [[if (m.phone.isNotEmpty) 'هاتف: ${ltr(m.phone)}', if (m.lic.isNotEmpty) 'رقم التسجيل: ${ltr(m.lic)}'].join('  |  ')]),
    const Block('title', ['فاتورة بيع']),
    Block('no', ['رقم: ${ltr(str(b['no']))}']),
    Block('field', ['إلى شركة:', str(b['to'])]),
    Block('field', ['التاريخ:', ltr(dateDMY(b['date']))]),
    Block('field', ['اسم الزبون:', str(b['customer'])]),
    Block('field', ['اسم الطبيب المعالج:', str(b['doctor'])]),
    const Block('head', ['#', 'اسم المادة', 'العدد', 'السعر', 'المجموع']),
    for (final (i, it) in _items(b).indexed)
      Block('row', [
        '${i + 1}',
        str(it['name']),
        m.showExpiry && truthy(it['exp']) ? str(it['exp']) : '',
        _qty(it, product),
        it['price'] == '' || it['price'] == null ? '' : fmtNum(it['price']),
        fmtNum(floatOf(it['qty']) * floatOf(it['price'])),
      ]),
    Block('trow', ['مجموع المواد', '${fmtNum(t.sub)} د.ع']),
    if (t.disc != 0) Block('trow', ['الخصم', '${fmtNum(t.disc)} د.ع']),
    Block('trow', ['المبلغ الكلي', '${fmtNum(t.total)} د.ع'], false),
    if (t.paid != null) ...[Block('trow', ['المبلغ المدفوع', '${fmtNum(t.paid)} د.ع']), Block('trow', ['المتبقي (آجل)', '${fmtNum(t.rem ?? 0)} د.ع'])],
    if (t.total > 0 && words.isNotEmpty) Block('words', ['المبلغ كتابةً: $words دينار عراقي فقط لا غير']),
    Block('field', ['ملاحظات:', str(b['notes'])]),
    const Block('sign', ['توقيع الصيدلاني']),
    const Block('sign', ['ختم الصيدلية']),
    if (m.ret.isNotEmpty) Block('ret', ['سياسة الإرجاع: ${m.ret}']),
    if (m.foot.isNotEmpty) Block('foot', [m.foot]),
    if (truthy(b['cancelled'])) const Block('cancelled', ['ملغاة']),
  ];
}

/// The customer statement (cuPrint). Balances come from cuStmt alone.
List<Block> statementDoc(CustomerGroup g, InvMeta m, {required String today}) {
  final rows = cuStmt(g);
  final debit = rows.fold<double>(0, (s, x) => s + x.debit), credit = rows.fold<double>(0, (s, x) => s + x.credit);
  return [
    const Block('logo'),
    const Block('shop', ['صيدلية الديوان']),
    if (m.addr.isNotEmpty) Block('line', [m.addr]),
    if (m.phone.isNotEmpty) Block('line', ['هاتف: ${ltr(m.phone)}']),
    const Block('title', ['كشف حساب زبون']),
    Block('date', [ltr(dateDMY(today))]),
    Block('name', ['الزبون: ${g.name}']),
    const Block('tr', ['التاريخ', 'البيان', 'مدين (فاتورة)', 'دائن (مسدَّد)', 'الرصيد']),
    for (final x in rows)
      Block('tr', [ltr(dateDMY(x.date)), '${x.kind == 'inv' ? 'فاتورة' : 'دفعة'} ${ltr(x.no)}', x.debit != 0 ? fmtNum(x.debit) : '', x.credit != 0 ? fmtNum(x.credit) : '', fmtNum(x.bal)]),
    Block('tr', ['المجموع', fmtNum(debit), fmtNum(credit), fmtNum(g.owed)], true),
    Block('due', ['المتبقي على الزبون: ${fmtNum(g.owed)} د.ع']),
  ];
}
