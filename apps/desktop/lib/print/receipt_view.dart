import 'dart:ui' as ui;

import 'package:diwan_ui/diwan_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'code128.dart';

/// نصوص الإيصال الجاهزة من منطق الويب (`__m2Receipt`) + الوقت المحلي.
class ReceiptData {
  ReceiptData(this.j, this.time);
  final Map<String, dynamic> j;
  final String time;
  String s(String k) => (j[k] ?? '').toString();
  Map<String, dynamic> get meta => (j['meta'] as Map).cast<String, dynamic>();
  List<Map<String, dynamic>> get items => [for (final i in j['items'] as List) (i as Map).cast<String, dynamic>()];
}

const _black = Color(0xFF000000);

/// الإيصال الحراري «العالمي» (receipt.js) بعرض منطقة الطباعة بالنقاط (576 أو 384): عمود واحد، ترويسة وسطية، مادتان بسطرين، المبلغ الكلي بخط كبير، باركود رقم الفاتورة.
class ReceiptView extends StatelessWidget {
  const ReceiptView({super.key, required this.data, required this.width, this.logo, this.clear = false});
  final ReceiptData data;
  final double width;
  final ui.Image? logo;

  /// «تحسين الوضوح» (rc-cl في الويب): نصوص صغيرة أكبر وأسمك وخطوط فاصلة أثخن.
  final bool clear;

  bool get narrow => width < 500;

  TextStyle _t(double size, {FontWeight w = FontWeight.w400, double? ls}) =>
      TextStyle(fontFamily: kTajawal, package: kUiPackage, fontSize: size, fontWeight: w, color: _black, height: 1.35, letterSpacing: ls);

  Widget _line() => Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: SizedBox(height: clear ? 3 : 2, width: double.infinity, child: CustomPaint(painter: _Dash(clear ? 3 : 2, 8, 5))));

  Widget _ltr(String v, TextStyle st) => Directionality(textDirection: TextDirection.ltr, child: Text(v, style: st));

  Widget _row(String l, Widget v, {bool bold = false}) => Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text(l, style: _t(22, w: bold ? FontWeight.w800 : (clear ? FontWeight.w600 : FontWeight.w400))),
        const SizedBox(width: 12),
        v,
      ]);

  @override
  Widget build(BuildContext context) {
    final d = data, m = d.meta;
    final showExp = m['exp'] != '0';
    final info = <(String, Widget)>[
      ('رقم الفاتورة', _ltr(d.s('no').isEmpty ? '—' : d.s('no'), _t(22, w: FontWeight.w700))),
      ('التاريخ', _ltr(d.s('date'), _t(22, w: FontWeight.w700))),
      ('الوقت', _ltr(d.time, _t(22, w: FontWeight.w700))),
      if (d.s('to').isNotEmpty) ('إلى شركة', Text(d.s('to'), style: _t(22, w: FontWeight.w700))),
      if (d.s('customer').isNotEmpty) ('الزبون', Text(d.s('customer'), style: _t(22, w: FontWeight.w700))),
      if (d.s('doctor').isNotEmpty) ('الطبيب', Text(d.s('doctor'), style: _t(22, w: FontWeight.w700))),
    ];
    final items = d.items;
    final bc = code128B(d.s('no'));
    final sm = clear ? _t(narrow ? 19 : 22, w: FontWeight.w700) : _t(narrow ? 17 : 20);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        width: width,
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Center(child: SizedBox(width: 96, height: 96, child: logo == null ? null : RawImage(image: logo, fit: BoxFit.contain, filterQuality: FilterQuality.none))),
          const SizedBox(height: 4),
          Center(child: Text('صيدلية الديوان', style: _t(34, w: FontWeight.w800))),
          if (m['addr'].toString().isNotEmpty) Center(child: Text(m['addr'].toString(), textAlign: TextAlign.center, style: sm)),
          if (m['phone'].toString().isNotEmpty || m['lic'].toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Column(children: [
                if (m['phone'].toString().isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text('هاتف: ', style: sm), _ltr(m['phone'].toString(), sm)]),
                if (m['lic'].toString().isNotEmpty) Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text('رقم التسجيل: ', style: sm), _ltr(m['lic'].toString(), sm)]),
              ]),
            ),
          _line(),
          Center(child: Text('فاتورة بيع', style: _t(28, w: FontWeight.w800))),
          if (d.j['cancelled'] == true)
            Container(margin: const EdgeInsets.fromLTRB(24, 8, 24, 0), padding: const EdgeInsets.symmetric(vertical: 2), decoration: BoxDecoration(border: Border.all(width: 3)), alignment: Alignment.center, child: Text('ملغاة', style: _t(30, w: FontWeight.w800, ls: 2))),
          _line(),
          for (final r in info) _row(r.$1, r.$2),
          _line(),
          for (var i = 0; i < items.length; i++) _item(i, items[i], showExp, last: i == items.length - 1),
          _line(),
          _row('عدد المواد', Text(d.s('count'), style: _t(22, w: FontWeight.w700))),
          _row('مجموع المواد', Text(d.s('sub'), style: _t(22, w: FontWeight.w700))),
          if (d.s('disc').isNotEmpty) _row('الخصم', _ltr('- ${d.s('disc')}', _t(22, w: FontWeight.w700))),
          Container(
            margin: const EdgeInsets.fromLTRB(0, 10, 0, 6),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
            decoration: const BoxDecoration(border: Border(top: BorderSide(width: 3), bottom: BorderSide(width: 3))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text('المبلغ الكلي', style: _t(32, w: FontWeight.w800)),
              Text('${d.s('total')} د.ع', style: _t(32, w: FontWeight.w800)),
            ]),
          ),
          if (d.s('paid').isNotEmpty) ...[
            _row('المدفوع', Text(d.s('paid'), style: _t(22, w: FontWeight.w700))),
            _row('المتبقي (آجل)', Text(d.s('rem'), style: _t(22, w: FontWeight.w800)), bold: true),
          ],
          if (d.s('words').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Center(child: Text('${d.s('words')} دينار عراقي فقط لا غير', textAlign: TextAlign.center, style: clear ? _t(22, w: FontWeight.w700) : _t(19)))),
          if (d.s('notes').isNotEmpty) ...[
            _line(),
            Text.rich(TextSpan(children: [TextSpan(text: 'ملاحظات: ', style: _t(clear ? 22 : 20, w: FontWeight.w700)), TextSpan(text: d.s('notes'), style: clear ? _t(22, w: FontWeight.w700) : _t(20))])),
          ],
          _line(),
          if (m['ret'].toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Center(child: Text('سياسة الإرجاع: ${m['ret']}', textAlign: TextAlign.center, style: clear ? _t(19, w: FontWeight.w700) : _t(19)))),
          if (m['foot'].toString().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Center(child: Text(m['foot'].toString(), textAlign: TextAlign.center, style: _t(clear ? 24 : 22, w: FontWeight.w700)))),
          if (d.s('no').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Column(children: [
                SizedBox(height: 64, width: width - 64, child: CustomPaint(painter: _Bars(bc.bits, bc.quiet))),
                const SizedBox(height: 2),
                _ltr(d.s('no'), clear ? _t(20, w: FontWeight.w700, ls: 2) : _t(18, ls: 2)),
              ]),
            ),
          const SizedBox(height: 40),
        ]),
      ),
    );
  }

  Widget _item(int i, Map<String, dynamic> it, bool showExp, {required bool last}) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: last ? null : const BoxDecoration(border: Border(bottom: BorderSide(width: 1))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 32, child: Text('${i + 1}', style: _t(23, w: FontWeight.w700))),
          const SizedBox(width: 8),
          Expanded(child: Text('${it['name']}', style: _t(23, w: FontWeight.w700))),
        ]),
        if (showExp && '${it['exp']}'.isNotEmpty)
          Padding(padding: const EdgeInsetsDirectional.only(start: 40), child: Row(children: [Text('الصلاحية: ', style: clear ? _t(21, w: FontWeight.w700) : _t(18)), _ltr('${it['exp']}', clear ? _t(21, w: FontWeight.w700) : _t(18))])),
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 40),
          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            _ltr('${it['ql']} × ${it['p']}', _t(22, w: clear ? FontWeight.w600 : FontWeight.w400)),
            Text('${it['sum']}', style: _t(22, w: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }
}

class _Dash extends CustomPainter {
  const _Dash(this.w, this.on, this.off);
  final double w, on, off;
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()..color = _black..strokeWidth = w..isAntiAlias = false;
    for (var x = 0.0; x < s.width; x += on + off) {
      c.drawLine(Offset(x, w / 2), Offset((x + on).clamp(0, s.width), w / 2), p);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}

class _Bars extends CustomPainter {
  const _Bars(this.bits, this.quiet);
  final String bits;
  final int quiet;
  @override
  void paint(Canvas c, Size s) {
    final tot = bits.length + quiet * 2;
    final mod = (s.width / tot).floor().clamp(1, 8).toDouble();
    final x0 = (s.width - tot * mod) / 2;
    final p = Paint()..color = _black..isAntiAlias = false;
    for (var i = 0; i < bits.length; i++) {
      if (bits[i] == '1') c.drawRect(Rect.fromLTWH(x0 + (quiet + i) * mod, 0, mod, s.height), p);
    }
  }

  @override
  bool shouldRepaint(_) => false;
}
