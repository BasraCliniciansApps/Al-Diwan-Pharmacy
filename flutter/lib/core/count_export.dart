// A count list on paper and in Excel (web count.js cnValRow, cnView,
// cnSections, cnPrint, cnExcelBuild).
import 'dart:convert';
import 'dart:typed_data';

import 'count_list.dart';
import 'js.dart';
import 'pricing.dart';
import 'print/document.dart';
import 'stock.dart';

/// cur: as counted; parts: every pack as its parts; prio: only those sold by
/// the part first.
const countModes = [
  ('cur', 'كما هو (عبوة بسعر العبوة وجزء بسعر الجزء)'),
  ('parts', 'كل شيء بالأجزاء (تحويل العبوات إلى أجزاء)'),
  ('prio', 'حسب أولوية العبوة أو الجزء لكل مادة'),
];

class CountValue {
  CountValue(this.unit, this.cnt, this.price, this.total, [this.converted = false]);
  final String unit;
  num cnt, price, total;
  final bool converted;
}

/// cnValRow: null when the line was not counted (with [blank], the unit and
/// price by the method with no count).
CountValue? countValue(Json r, Map? p, String mode, [bool blank = false]) {
  if (!blank && str(r['cnt']).isEmpty) return null;
  final n = countNum(r['cnt']);
  if (p != null && r['unit'] == 'pack' && hasRetail(p)) {
    final m = str(p['sellPri']);
    if (mode == 'parts' || (mode == 'prio' && (m == 'part' || m == 'partOnly'))) {
      final q = n * subCountOf(p), price = countNum(subPriceOf(p));
      return CountValue('part', q, price, q * price, true);
    }
  }
  final price = countNum(r['price']);
  return CountValue('${r['unit']}', n, price, n * price);
}

/// cnView: a converted pack joins its product's line of parts.
List<({Json r, CountValue? v})> countView(List<Json> rows, Map<int, Json> items, String mode, [bool blank = false]) {
  final converted = {for (final r in rows) if (countValue(r, items[intOf(r['pid'])], mode, blank)?.converted == true) intOf(r['pid'])};
  final out = <({Json r, CountValue? v})>[], parts = <int, CountValue>{};
  for (final r in rows) {
    final pid = intOf(r['pid']), v = countValue(r, items[pid], mode, blank);
    if (v != null && v.unit == 'part' && converted.contains(pid)) {
      final e = parts[pid];
      if (e != null) {
        e.cnt += v.cnt;
        e.total += v.total;
        if (e.cnt != 0) e.price = (e.total / e.cnt).round();
        continue;
      }
      parts[pid] = v;
    }
    out.add((r: r, v: v));
  }
  return out;
}

num countValueSum(List<Json> rows, Map<int, Json> items, String mode) => rows.fold<num>(0, (a, r) => a + (countValue(r, items[intOf(r['pid'])], mode)?.total ?? 0));

class CountOptions {
  const CountOptions({this.group = 'all', this.mode = 'cur', this.hideZero = false, this.blank = false, this.pages = false});

  /// 'all', a group's id, or '' for the lines with none.
  final String group, mode;
  final bool hideZero, blank, pages;
}

/// cnSections.
List<({String name, List<Json> rows})> countSections(Json l, Map<int, Json> items, CountOptions o) {
  bool keep(Json r) => items.containsKey(intOf(r['pid'])) && !(o.hideZero && str(r['cnt']).isNotEmpty && countNum(r['cnt']) == 0);
  final groups = [for (final g in countGroups(l)) (str(g['id']), str(g['name'])), ('', 'بدون مجموعة')];
  return [
    for (final g in groups)
      if (o.group == 'all' || o.group == g.$1)
        (name: g.$2, rows: [for (final r in countRows(l)) if (str(r['gid']) == g.$1 && keep(r)) r]),
  ].where((s) => s.rows.isNotEmpty).toList();
}

List<int> _order(List<Json> rows) => <int>{for (final r in rows) intOf(r['pid'])}.toList();

String _unit(Map p, String unit) => unit == 'part' ? subTypeOf(p) : 'قطعة';

/// cnPrint. Empty: there is nothing to print.
List<Block> countDoc(Json l, Map<int, Json> items, CountOptions o, String Function(Map p, bool part) name, {required String addr, required String phone}) {
  final sections = countSections(l, items, o);
  if (sections.isEmpty) return const [];
  final date = str(l['date']).split('-').reversed.join('/');
  final out = <Block>[
    const Block('shop', ['صيدلية الديوان']),
    if (addr.isNotEmpty) Block('line', [addr]),
    if (phone.isNotEmpty) Block('line', ['هاتف: ${ltr(phone)}']),
    Block('title', [str(l['name'])]),
    Block('date', [date]),
  ];
  num grand = 0;
  for (final (i, s) in sections.indexed) {
    if (o.pages && i > 0) out.add(const Block('page'));
    out.add(Block('h', [s.name]));
    out.add(const Block('thead', ['ت', 'اسم المادة', 'الوحدة', 'العدد', 'السعر', 'المجموع']));
    final order = _order(s.rows);
    for (final x in countView(s.rows, items, o.mode, o.blank)) {
      final pid = intOf(x.r['pid']), p = items[pid]!, unit = x.v?.unit ?? '${x.r['unit']}', price = x.v?.price ?? countNum(x.r['price']);
      final shown = x.v != null && !o.blank;
      if (shown) grand += x.v!.total;
      out.add(Block('tr', ['${order.indexOf(pid) + 1}', ltr(name(p, unit == 'part')), _unit(p, unit), shown ? fmtNum(x.v!.cnt) : '', price != 0 ? fmtNum(price) : '', shown ? fmtNum(x.v!.total) : '']));
    }
    if (!o.blank) out.add(Block('tfoot', ['مجموع ${s.name}', '\u0000', '\u0000', '\u0000', '\u0000', fmtNum(countValueSum(s.rows, items, o.mode))]));
  }
  if (!o.blank && sections.length > 1) {
    out.add(Block('grand', ['المجموع الكلي للقائمة', fmtNum(grand)]));
  }
  return out;
}

// ---------- Excel ----------
/// cnExcelBuild: a right-to-left sheet with the head kept in view, the totals
/// as formulas.
Uint8List countXlsx(Json l, Map<int, Json> items, CountOptions o, String Function(Map p, bool part) name) {
  const head = ['ت', 'اسم المادة', 'الوحدة', 'العدد', 'السعر', 'المجموع', 'المجموعة'];
  const widths = [5, 64, 14, 12, 16, 18, 22];
  String esc(String v) => const HtmlEscape(HtmlEscapeMode.element).convert(v.replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\u2066\u2069]'), ''));
  String ref(int c, int r) => '${String.fromCharCode(65 + c)}$r';
  // styles: 0 plain, 1 head, 2 centred, 3 left, 4 whole number, 5 money
  String text(int c, int r, String v, int s) => '<c r="${ref(c, r)}" s="$s" t="inlineStr"><is><t xml:space="preserve">${esc(v)}</t></is></c>';
  String number(int c, int r, num? v, int s) => v == null ? '<c r="${ref(c, r)}" s="$s"/>' : '<c r="${ref(c, r)}" s="$s"><v>$v</v></c>';
  final rows = <String>['<row r="1">${[for (final (c, h) in head.indexed) text(c, 1, h, 1)].join()}</row>'];
  var r = 1;
  for (final s in countSections(l, items, o)) {
    final order = _order(s.rows);
    for (final x in countView(s.rows, items, o.mode, o.blank)) {
      final pid = intOf(x.r['pid']), p = items[pid]!, unit = x.v?.unit ?? '${x.r['unit']}';
      final shown = x.v != null && !o.blank;
      r++;
      rows.add('<row r="$r">${number(0, r, order.indexOf(pid) + 1, 2)}${text(1, r, name(p, unit == 'part'), 3)}${text(2, r, _unit(p, unit), 2)}'
          '${number(3, r, shown ? x.v!.cnt : null, 4)}${number(4, r, x.v?.price ?? countNum(x.r['price']), 5)}'
          '<c r="F$r" s="5"><f>IF(D$r="","",D$r*E$r)</f>${shown ? '<v>${x.v!.total}</v>' : ''}</c>${text(6, r, s.name, 2)}</row>');
    }
  }
  const x = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  const main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  const pack = 'http://schemas.openxmlformats.org/package/2006';
  const type = 'application/vnd.openxmlformats-officedocument.spreadsheetml';
  String cell(int font, int fill, int format, String align) =>
      '<xf numFmtId="$format" fontId="$font" fillId="$fill" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1" applyAlignment="1"><alignment horizontal="$align" vertical="center"/></xf>';
  return zipStored({
    '[Content_Types].xml': '$x<Types xmlns="$pack/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="$type.sheet.main+xml"/><Override PartName="/xl/worksheets/sheet1.xml" ContentType="$type.worksheet+xml"/><Override PartName="/xl/styles.xml" ContentType="$type.styles+xml"/></Types>',
    '_rels/.rels': '$x<Relationships xmlns="$pack/relationships"><Relationship Id="rId1" Type="$rel/officeDocument" Target="xl/workbook.xml"/></Relationships>',
    'xl/workbook.xml': '$x<workbook xmlns="$main" xmlns:r="$rel"><sheets><sheet name="قائمة الجرد" sheetId="1" r:id="rId1"/></sheets><calcPr calcId="191029" fullCalcOnLoad="1"/></workbook>',
    'xl/_rels/workbook.xml.rels': '$x<Relationships xmlns="$pack/relationships"><Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/><Relationship Id="rId2" Type="$rel/styles" Target="styles.xml"/></Relationships>',
    'xl/styles.xml': '$x<styleSheet xmlns="$main"><fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFDDEBF7"/><bgColor indexed="64"/></patternFill></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="6">${cell(0, 0, 0, 'center')}${cell(1, 2, 0, 'center')}${cell(0, 0, 0, 'center')}${cell(0, 0, 0, 'left')}${cell(0, 0, 1, 'center')}${cell(0, 0, 3, 'center')}</cellXfs></styleSheet>',
    'xl/worksheets/sheet1.xml': '$x<worksheet xmlns="$main"><sheetPr><tabColor rgb="FF00B0F0"/></sheetPr>'
        '<sheetViews><sheetView rightToLeft="1" workbookViewId="0" zoomScale="85"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>'
        '<sheetFormatPr defaultRowHeight="16"/><cols>${[for (final (i, w) in widths.indexed) '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>'].join()}</cols>'
        '<sheetData>${rows.join()}</sheetData><autoFilter ref="A1:G$r"/></worksheet>',
  });
}

/// A zip with its files stored as they are (no compression).
Uint8List zipStored(Map<String, String> files) {
  final table = List<int>.generate(256, (n) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    return c;
  });
  int crc(List<int> data) {
    var c = 0xFFFFFFFF;
    for (final b in data) {
      c = table[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return c ^ 0xFFFFFFFF;
  }

  final out = BytesBuilder(), index = BytesBuilder();
  List<int> le(List<(int, int)> fields) => [for (final (v, size) in fields) for (var i = 0; i < size; i++) (v >> (8 * i)) & 0xFF];
  for (final e in files.entries) {
    final name = utf8.encode(e.key), data = utf8.encode(e.value), sum = crc(data), at = out.length;
    // flag 0x800: the names are UTF-8; date 1980-01-01
    final common = [(20, 2), (0x800, 2), (0, 2), (0, 2), (0x21, 2), (sum, 4), (data.length, 4), (data.length, 4), (name.length, 2), (0, 2)];
    out
      ..add(le([(0x04034b50, 4), ...common]))
      ..add(name)
      ..add(data);
    index
      ..add(le([(0x02014b50, 4), (20, 2), ...common, (0, 2), (0, 2), (0, 2), (0, 4), (at, 4)]))
      ..add(name);
  }
  final start = out.length, dir = index.takeBytes();
  out
    ..add(dir)
    ..add(le([(0x06054b50, 4), (0, 2), (0, 2), (files.length, 2), (files.length, 2), (dir.length, 4), (start, 4), (0, 2)]));
  return out.takeBytes();
}
