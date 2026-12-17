import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:diwan_ui/diwan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'receipt_view.dart';

const kA4W = 794.0, kA4H = 1123.0; // A4 بدقة 96 نقطة/بوصة (210×297 ملم)
const _navy = Color(0xFF0F1C38), _ink = Color(0xFF111111), _slate = Color(0xFF475569), _line = Color(0xFF94A3B8);

/// فاتورة A4 مطابقة لصفحة الفاتورة في الويب (bill-sheet): ترويسة، بيانات، جدول، المجاميع، التفقيط، التوقيع والختم، سياسة الإرجاع.
/// تُرسم بعرض صفحة واحد وارتفاع حر؛ تُقطَّع إلى صفحات عند التصدير.
class A4View extends StatelessWidget {
  const A4View({super.key, required this.data, this.logo});
  final ReceiptData data;
  final ui.Image? logo;

  TextStyle _t(double size, {FontWeight w = FontWeight.w600, Color c = _ink}) => TextStyle(fontFamily: kTajawal, package: kUiPackage, fontSize: size, fontWeight: w, color: c, height: 1.35);

  Widget _ltr(String v, TextStyle st, {TextAlign a = TextAlign.start}) => Directionality(textDirection: TextDirection.ltr, child: Text(v, style: st, textAlign: a));

  Widget _field(String label, String value, {bool ltr = false}) => Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$label ', style: _t(13.5, w: FontWeight.w800)),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 28),
              alignment: AlignmentDirectional.centerStart,
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF64748B), width: 1.2))),
              padding: const EdgeInsets.only(bottom: 2, right: 4, left: 4),
              child: ltr ? _ltr(value, _t(15)) : Text(value, style: _t(15)),
            ),
          ),
        ]),
      );

  Widget _cell(Widget w, {Alignment a = Alignment.center, Color? bg}) => Container(color: bg, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6), alignment: a, child: w);

  @override
  Widget build(BuildContext context) {
    final d = data, m = d.meta;
    final showExp = m['exp'] != '0';
    final lines = [
      if ('${m['addr']}'.isNotEmpty) '${m['addr']}',
    ];
    final line2 = [if ('${m['phone']}'.isNotEmpty) 'هاتف: ${m['phone']}', if ('${m['lic']}'.isNotEmpty) 'رقم التسجيل: ${m['lic']}'].join('  |  ');
    final items = d.items;
    Widget trow(String k, Widget v, {bool grand = false, bool last = false}) => Container(
          color: grand ? _navy : null,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: grand ? null : BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFD5DBE6)))),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(k, style: _t(grand ? 16.5 : 14, w: grand ? FontWeight.w900 : FontWeight.w700, c: grand ? Colors.white : _ink)),
            v,
          ]),
        );
    final totals = <Widget>[
      trow('مجموع المواد', _ltr(d.s('sub'), _t(14, w: FontWeight.w800))),
      if (d.s('disc').isNotEmpty) trow('الخصم', _ltr('- ${d.s('disc')}', _t(14, w: FontWeight.w800))),
      trow('المبلغ الكلي', _ltr(d.s('total'), _t(16.5, w: FontWeight.w900, c: Colors.white)), grand: true),
      if (d.s('paid').isNotEmpty) trow('المبلغ المدفوع', _ltr(d.s('paid'), _t(14, w: FontWeight.w800))),
      if (d.s('paid').isNotEmpty) trow('المتبقي (آجل)', _ltr(d.s('rem'), _t(14, w: FontWeight.w800)), last: true),
    ];
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: kA4W,
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(44, 40, 44, 36),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.only(bottom: 12),
              decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _navy, width: 4.5))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
                ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 64, height: 64, child: logo == null ? null : RawImage(image: logo, fit: BoxFit.cover))),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('صيدلية الديوان', style: ruqaa(size: 29, color: _navy).copyWith(decoration: TextDecoration.none)),
                    for (final l in lines) Text(l, style: _t(12.5, c: _slate)),
                    if (line2.isNotEmpty) Directionality(textDirection: TextDirection.rtl, child: Text(line2, style: _t(12.5, c: _slate))),
                  ]),
                ),
                Column(children: [
                  Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), decoration: BoxDecoration(border: Border.all(color: _navy, width: 2), borderRadius: BorderRadius.circular(8)), child: Text('فاتورة بيع', style: _t(20, w: FontWeight.w900, c: _navy))),
                  const SizedBox(height: 6),
                  Row(mainAxisSize: MainAxisSize.min, children: [Text('رقم: ', style: _t(13, w: FontWeight.w700)), _ltr(d.s('no'), _t(14, w: FontWeight.w800))]),
                ]),
              ]),
            ),
            const SizedBox(height: 16),
            Row(children: [
              if (d.s('to').isNotEmpty) ...[_field('إلى شركة:', d.s('to')), const SizedBox(width: 16)],
              _field('التاريخ:', d.s('date'), ltr: true),
            ]),
            const SizedBox(height: 18),
            Row(children: [_field('اسم الزبون:', d.s('customer')), const SizedBox(width: 16), _field('اسم الطبيب المعالج:', d.s('doctor'))]),
            const SizedBox(height: 14),
            Table(
              border: TableBorder.all(color: _line),
              columnWidths: const {0: FixedColumnWidth(36), 1: FlexColumnWidth(), 2: FixedColumnWidth(96), 3: FixedColumnWidth(100), 4: FixedColumnWidth(112)},
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(decoration: const BoxDecoration(color: _navy), children: [for (final h in ['#', 'اسم المادة', 'العدد', 'السعر', 'المجموع']) _cell(Text(h, style: _t(13, w: FontWeight.w800, c: Colors.white)))]),
                for (var i = 0; i < items.length; i++)
                  TableRow(children: [
                    _cell(Text('${i + 1}', style: _t(14, w: FontWeight.w700))),
                    _cell(
                      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${items[i]['name']}', style: _t(14.5)))),
                        if (showExp && '${items[i]['exp']}'.isNotEmpty) Text('الصلاحية: ${items[i]['exp']}', style: _t(11.5, c: _slate)),
                      ]),
                      a: Alignment.centerRight,
                    ),
                    _cell(Text('${items[i]['ql']}', style: _t(14.5))),
                    _cell(_ltr('${items[i]['p']}', _t(14.5))),
                    _cell(_ltr('${items[i]['sum']}', _t(14.5, w: FontWeight.w800))),
                  ]),
              ],
            ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(width: 330, decoration: BoxDecoration(border: Border.all(color: _navy, width: 1.6), borderRadius: BorderRadius.circular(8)), clipBehavior: Clip.antiAlias, child: Column(mainAxisSize: MainAxisSize.min, children: totals)),
            ),
            if (d.s('words').isNotEmpty) ...[const SizedBox(height: 10), Text('${d.s('words')} دينار عراقي فقط لا غير', style: _t(13.5, w: FontWeight.w800, c: const Color(0xFF334155)))],
            if (d.s('notes').isNotEmpty) ...[const SizedBox(height: 12), Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('ملاحظات: ', style: _t(13.5, w: FontWeight.w800)), Expanded(child: Text(d.s('notes'), style: _t(14.5)))])],
            const SizedBox(height: 26),
            Row(children: [
              for (final l in ['توقيع الصيدلاني', 'ختم الصيدلية']) ...[
                Expanded(
                  child: Column(children: [
                    Container(height: 96, decoration: BoxDecoration(border: Border.all(color: _line, width: 1.5), borderRadius: BorderRadius.circular(10))),
                    const SizedBox(height: 6),
                    Text(l, style: _t(13.5, w: FontWeight.w800, c: _navy)),
                  ]),
                ),
                if (l != 'ختم الصيدلية') const SizedBox(width: 20),
              ],
            ]),
            if ('${m['ret']}'.isNotEmpty) ...[const SizedBox(height: 12), Center(child: Text('سياسة الإرجاع: ${m['ret']}', textAlign: TextAlign.center, style: _t(12.8, w: FontWeight.w700, c: const Color(0xFF334155))))],
            if ('${m['foot']}'.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(padding: const EdgeInsets.only(top: 8), decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFCBD5E1)))), child: Center(child: Text('${m['foot']}', textAlign: TextAlign.center, style: _t(12.5, c: _slate)))),
            ],
          ]),
          if (d.j['cancelled'] == true)
            Positioned.fill(child: Center(child: Transform.rotate(angle: -0.31, child: Container(padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 6), decoration: BoxDecoration(border: Border.all(color: const Color(0x38B91C1C), width: 8), borderRadius: BorderRadius.circular(12)), child: Text('ملغاة', style: _t(80, w: FontWeight.w900, c: const Color(0x38B91C1C))))))),
        ]),
      ),
    );
  }
}

/// صفحات A4 كصور RGBA (بعرض [scale]×794). يقطع الورقة الطويلة إلى صفحات متتالية.
class A4Page {
  A4Page(this.w, this.h, this.rgba);
  final int w, h;
  final Uint8List rgba;
}
