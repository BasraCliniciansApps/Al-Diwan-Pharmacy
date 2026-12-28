import 'dart:math';
// «مخزن المادة»: the window the pencil of a sales card opens (pos.js
// posStockOpen): batches, counts and the pack price of one item.
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/stock.dart';
import '../../core/stock_edit.dart';
import '../app_state.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../web/css.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import 'stock_forms.dart' show pickMonth;

/// How a saved window ended: what the notice says.
typedef StockSaved = ({bool sent});

class SaleStockPage extends StatefulWidget {
  const SaleStockPage({super.key, required this.pid, this.actions = const []});
  final int pid;
  final List<Widget> actions;

  @override
  State<SaleStockPage> createState() => _SaleStockPageState();
}

class _Batch {
  _Batch(this.e, this.q, this.l, this.pr);
  String e;
  int q, l;
  num pr;
}

class _SaleStockPageState extends State<SaleStockPage> {
  static const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  late final Map<String, dynamic> _p = AppScope.read(context).product('${widget.pid}')!;
  late final List<_Batch> _rows = [for (final b in getBatches(_p)) _Batch(str(b['e']), intOf(b['q']), intOf(b['l']), num0(b['pr']))];
  late final _packs = TextEditingController(text: '${intOf(_p['qty'])}');
  late final _parts = TextEditingController(text: '${intOf(_p['loose'])}');
  late final _price = TextEditingController(text: _openedPrice);
  late final String _shown, _openedPrice;
  String? _error;
  bool _saving = false;

  /// What the window was opened on: what is compared at saving (posStockOpen).
  @override
  void initState() {
    super.initState();
    _shown = stockMeaning(_p);
    _openedPrice = floatOf(_p['price']) > 0 ? jsStr(tidy(floatOf(_p['price']))) : '';
  }

  @override
  void dispose() {
    _packs.dispose();
    _parts.dispose();
    _price.dispose();
    super.dispose();
  }

  bool get _retail => hasRetail(_p);
  int get _per => btSc(_p);

  /// posStkTotals: the rows decide the count; without rows it is typed.
  ({int q, int l}) get _totals {
    int typed(TextEditingController c) => intOf(c.text) < 0 ? 0 : intOf(c.text);
    if (_rows.isEmpty) return (q: typed(_packs), l: _retail ? typed(_parts) : 0);
    final u = _rows.fold<int>(0, (a, b) => a + b.q * _per + (_retail ? b.l : 0));
    return (q: u ~/ _per, l: _retail && _per > 1 ? u % _per : 0);
  }

  void _refresh() {
    final t = _totals;
    if (_rows.isNotEmpty) {
      _packs.text = '${t.q}';
      _parts.text = '${t.l}';
    }
    setState(() => _error = null);
  }

  Future<void> _remove(_Batch b) async {
    final ok = await webSheet(context, kind: SheetKind.danger, title: 'حذف الدفعة؟', text: 'تُحذف الدفعة من هذه القائمة، ولا يُحفظ ذلك إلا عند الضغط على حفظ.', confirm: 'حذف', cancel: 'رجوع');
    if (ok != 'ok' || !mounted) return;
    _rows.remove(b);
    // without rows the window shows the count it was opened on (posStkTotals)
    if (_rows.isEmpty) {
      _packs.text = '${intOf(_p['qty'])}';
      _parts.text = '${intOf(_p['loose'])}';
    }
    _refresh();
  }

  Future<void> _month(_Batch b) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final e = await pickMonth(context, b.e, AppScope.read(context).today);
    if (e == null || !mounted) return;
    b.e = e;
    _refresh();
  }

  Future<void> _save() async {
    if (_saving) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final t = _totals, price = floatOf(_price.text);
    String? error;
    if (_retail && t.l >= _per) {
      error = 'عدد الأجزاء يجب أن يكون أقل من $_per';
    } else if (!(price > 0)) {
      error = 'أدخل سعر المادة';
    } else if (_rows.any((b) => !(b.q > 0 || b.l > 0) && b.e.isEmpty)) {
      error = 'دفعة بلا تاريخ ولا عدد: احذفها أو عبّئها';
    }
    if (error != null) return setState(() => _error = error);
    final app = AppScope.read(context);
    setState(() => _saving = true);
    try {
      // without batch rows the typed count is the count
      final plain = _rows.isEmpty;
      final rows = plain ? [_Batch('', t.q, t.l, 0)] : _rows;
      final sent = await app.busy(() => app.saveStock(
            pid: widget.pid,
            type: 'card',
            shown: _shown,
            body: {
              'price': tidy(price),
              // the box as it was opened: no price change of this phone's, so a
              // price changed elsewhere meanwhile stays
              if (price == floatOf(_openedPrice)) 'keepPrice': true,
              if (plain) 'plain': true,
              'rows': [for (final b in rows) {'e': b.e, 'q': b.q, 'l': _retail ? b.l : 0, if (b.pr > 0) 'pr': tidy(b.pr)}],
            },
          ));
      if (mounted) Navigator.pop<StockSaved>(context, (sent: sent));
    } on Refused catch (e) {
      if (mounted) await webSheet(context, kind: SheetKind.warning, title: e.title, text: e.message, confirm: 'حسناً');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _number(TextEditingController c, {required Key key, bool readOnly = false, double height = 48, double size = 16, double radius = 12, double line = 2, ValueChanged<String>? onChanged, TextAlign align = TextAlign.right}) => SizedBox(
        height: height,
        child: TextField(
          key: key,
          controller: c,
          readOnly: readOnly,
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          textAlign: align,
          expands: true,
          maxLines: null,
          textAlignVertical: TextAlignVertical.center,
          onChanged: onChanged ?? (_) => setState(() => _error = null),
          style: css(size, FontWeight.w400, Colors.black),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: wControl, width: line)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(radius), borderSide: BorderSide(color: wNavy, width: line)),
          ),
        ),
      );

  Widget _labelled(String label, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 24.84, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.48, FontWeight.w800, wLabel, 21.84))),
        field,
      ]);

  Widget _cell(String value, {required Key key, required ValueChanged<int> onChanged}) => TextFormField(
        key: key,
        initialValue: value,
        keyboardType: TextInputType.number,
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
        onChanged: (v) {
          final n = intOf(v);
          onChanged(n < 0 ? 0 : n);
          _refresh();
        },
        style: css(14, FontWeight.w400, Colors.black),
        decoration: InputDecoration(
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: wControl)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: wNavy)),
        ),
      );

  Widget _row(int i, _Batch b) {
    final month = b.e.length >= 7 ? '${months[(intOf(b.e.substring(5, 7)) - 1).clamp(0, 11)]} ${b.e.substring(0, 4)}' : '---------- ----';
    // .ps-br: 1.5fr 1fr 1fr 34px, the month field never under its own width
    final least = MediaQuery.sizeOf(context).width <= 380 ? 154.0 : 152.0;
    return SizedBox(
      key: ObjectKey(b),
      height: 48,
      child: LayoutBuilder(builder: (context, box) {
        final free = box.maxWidth - 3 * 6 - 34, wide = max(least, free * 1.5 / 3.5), cell = (free - wide) / 2;
        return Row(children: [
          SizedBox(
            width: wide,
            child: Box(
              key: Key('card-month-$i'),
              height: 48,
              radius: 8,
              border: wControl,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              onTap: () => _month(b),
              // as the browser draws a month field: the words centred in the
              // room left of its picker sign
              child: Row(textDirection: TextDirection.ltr, children: [
                Expanded(child: Text(month, maxLines: 1, textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: css(14, FontWeight.w400, Colors.black))),
                const CustomPaint(size: Size(17, 46), painter: _MonthSign()),
              ]),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(width: cell, height: 48, child: _cell('${b.q}', key: Key('card-q-$i'), onChanged: (n) => b.q = n)),
          if (_retail) ...[const SizedBox(width: 6), SizedBox(width: cell, height: 48, child: _cell('${b.l}', key: Key('card-l-$i'), onChanged: (n) => b.l = n))],
          const SizedBox(width: 6),
          Box(key: Key('card-del-$i'), width: 34, height: 34, color: wRedSoft, radius: 8, label: 'حذف الدفعة', onTap: () => _remove(b), child: const WebIc('lu_x', size: 16, color: wRed)),
        ]);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, Key key) =>
        Expanded(child: Box(key: key, height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    final has = _rows.isNotEmpty;
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'مخزن المادة', actions: widget.actions, onClose: () => Navigator.pop(context)),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 14), children: [
            SizedBox(height: 28, child: Align(alignment: Alignment.centerRight, child: Text(str(_p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: css(16, FontWeight.w800, wText, 24)))),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: _labelled('عدد العلب${has ? ' (من الدفعات)' : ''}', _number(_packs, key: const Key('card-packs'), readOnly: has))),
              if (_retail) ...[const SizedBox(width: 8), Expanded(child: _labelled('عدد الأجزاء (${subTypeOf(_p)})', _number(_parts, key: const Key('card-parts'), readOnly: has)))],
            ]),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: wLine)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  height: 36,
                  child: Row(children: [
                    const WebIc('lu_calendar_days', size: 16.8, color: wSub),
                    Expanded(child: Text(' الدفعات وتواريخ الانتهاء', maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14, FontWeight.w700, wSub, 21))),
                    Box(key: const Key('card-add'), width: 69.84, height: 36, color: const Color(0xFF0F766E), radius: 10, padding: const EdgeInsets.symmetric(horizontal: 6), onTap: () {
                      _rows.add(_Batch('', 0, 0, 0));
                      _refresh();
                    }, child: Text('+  دفعة', style: css(13.3333, FontWeight.w400, Colors.white))),
                  ]),
                ),
                for (var i = 0; i < _rows.length; i++) ...[const SizedBox(height: 6), _row(i, _rows[i])],
                if (!has) ...[const SizedBox(height: 6), Text('لا دفعات. أضف دفعة لتسجيل تاريخ الانتهاء.', style: css(14.08, FontWeight.w800, wSub, 24.64))],
              ]),
            ),
            const SizedBox(height: 8),
            _labelled('سعر العلبة (د.ع)', _number(_price, key: const Key('card-price'))),
            const SizedBox(height: 8),
            Text('بعد الحفظ تُعدّ المادة مجرودة، ويُسجَّل التعديل في سجل العمليات.', style: css(14.08, FontWeight.w800, wSub, 24.64)),
          ]),
        ),
        if (_error != null) Container(key: const Key('card-error'), color: const Color(0xFFF0F0F0), padding: const EdgeInsets.all(12), width: double.infinity, child: Text(_error!, textAlign: TextAlign.center, style: css(14, FontWeight.w700, wSub, 21))),
        Container(
          padding: EdgeInsets.fromLTRB(14, 10, 14, 10 + MediaQuery.paddingOf(context).bottom),
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: wLine))),
          child: Row(children: [
            action('حفظ', const Color(0xFF0A1428), Colors.white, _save, const Key('card-save')),
            const SizedBox(width: 8),
            action('إلغاء', const Color(0xFFEEF1F6), wSec, () => Navigator.pop(context), const Key('card-cancel')),
          ]),
        ),
      ]),
    );
  }
}

/// The browser's picker sign of a month field, as measured on the web's.
class _MonthSign extends CustomPainter {
  const _MonthSign();

  @override
  void paint(Canvas canvas, Size size) {
    const x = 1.7, w = 10.7, h = 11.4;
    final y = (size.height - h) / 2;
    final fill = Paint()..color = Colors.black;
    final line = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x + .6, y + 1.7, w - 1.2, h - 2.3), const Radius.circular(.9)), line);
    canvas.drawRect(Rect.fromLTWH(x + .6, y + 1.7, w - 1.2, 2.3), fill);
    for (final dx in [1.6, w - 2.9]) {
      canvas.drawRect(Rect.fromLTWH(x + dx, y, 1.3, 1.8), fill);
    }
  }

  @override
  bool shouldRepaint(_MonthSign oldDelegate) => false;
}
