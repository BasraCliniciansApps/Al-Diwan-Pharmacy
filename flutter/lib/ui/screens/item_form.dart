// «تعديل الصنف»: the web's item form (data.js openFormModal, formsec.js
// sections, formx.js preview and folded barcodes), one full page.
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/barcode.dart';
import '../../core/display.dart';
import '../../core/js.dart';
import '../../core/merge.dart';
import '../../core/new_item.dart';
import '../../core/purchases.dart' show puIsBonusOnly;
import '../../core/stock.dart';
import '../../core/stock_edit.dart' show formFields, formMeaning;
import '../app_state.dart';
import '../stock_changes.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'scanner.dart';
import 'stock_forms.dart' show pickMonth;

const _label = Color(0xFF5B6578), _fieldBg = Color(0xFFFAFBFD), _fieldLine = Color(0xFFDFE4EE), _small = Color(0xFF475569);
const _hint = 'اترك «سعر هذه الدفعة» فارغاً لتُباع بسعر المادة. اكتبه فقط إذا كان سعر ملصق الدفعة مختلفاً.';
const _priceModes = [
  ('manual', 'تسعيرة وزارة الصحة (الملصق)'),
  ('free', 'يدوي'),
  ('syndicate', 'حسب كتاب نقابة الصيادلة (سعر المذخر + نسبة)'),
  ('percent', 'بنسبة مئوية أدخلها أنا (سعر الشراء + %)'),
];
const _sellPris = [('pack', 'العلبة أولاً'), ('part', 'الجزء أولاً'), ('packOnly', 'العلبة فقط'), ('partOnly', 'الجزء فقط')];
const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

/// «✏️ تعديل الصنف» from the item card.
Future<void> openItemForm(BuildContext context, int pid) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ItemFormScreen(pid)));

class ItemFormScreen extends StatefulWidget {
  const ItemFormScreen(this.pid, {super.key});
  final int pid;
  @override
  State<ItemFormScreen> createState() => _ItemFormState();
}

/// One batch row of the editor (data.js fbtRender): month, packs, parts, its price.
class _Bt {
  _Bt(this.exp, int q, int l, Object? pr)
      : q = TextEditingController(text: '$q'),
        l = TextEditingController(text: '$l'),
        pr = TextEditingController(text: num0(pr) > 0 ? jsStr(pr) : '');
  String exp;
  final TextEditingController q, l, pr;
  void dispose() {
    q.dispose();
    l.dispose();
    pr.dispose();
  }
}

class _ItemFormState extends State<ItemFormScreen> {
  final _name = TextEditingController(), _brand = TextEditingController(), _meta = TextEditingController(), _active = TextEditingController(),
      _keywords = TextEditingController(), _details = TextEditingController(), _price = TextEditingController(), _cost = TextEditingController(),
      _markup = TextEditingController(), _subCount = TextEditingController(), _subType = TextEditingController(), _subPrice = TextEditingController(),
      _loose = TextEditingController(), _qty = TextEditingController(), _min = TextEditingController(), _code = TextEditingController(), _lookup = TextEditingController();
  String _form = '', _dept = '', _cat = '', _pricing = 'manual', _sellPri = 'pack', _counted = 'yes';
  final List<String> _codes = [], _extraDepts = [], _extraCats = [];
  final List<_Bt> _bt = [];
  final Set<String> _open = {'basic', 'ps', 'exp', 'price', 'retail', 'cls'};
  bool _bcClosed = false, _scanOpen = false, _costUsed = false;
  Json? _p;
  Map<String, String> _was = const {};
  String _shown = '';
  bool _saving = false;

  List<TextEditingController> get _all => [_name, _brand, _meta, _active, _keywords, _details, _price, _cost, _markup, _subCount, _subType, _subPrice, _loose, _qty, _min, _code, _lookup];

  @override
  void initState() {
    super.initState();
    final p = AppScope.read(context).product('${widget.pid}');
    if (p != null) _load(p);
  }

  /// Every value of the form as text: what differs from [_was] was changed.
  Map<String, String> _values() => {
        'name': _name.text.trim(),
        'brand': _brand.text.trim(),
        'meta': _meta.text.trim(),
        'activeIngredient': _active.text.trim(),
        'keywords': _keywords.text.trim(),
        'details': _details.text.trim(),
        'form': _form,
        'department': _dept,
        'category': _cat,
        'extraDepartments': jsonEncode(_extraDepts),
        'extraCategories': jsonEncode(_extraCats),
        'barcodes': jsonEncode(_codes),
        'price': _price.text.trim(),
        'part': _subPrice.text.trim(),
        'minQty': _min.text.trim(),
        'طريقة التسعير': _pricing,
        'سعر الشراء': _cost.text.trim(),
        'نسبة الإضافة': _markup.text.trim(),
        'عدد الأجزاء': _subCount.text.trim(),
        'نوع الجزء': _subType.text.trim(),
        'أولوية البيع': _sellPri,
        'الكمية': '${_qty.text.trim()}+${_loose.text.trim()}',
        'حالة الجرد': _counted,
        'الوجبات وتواريخ النفاذ': jsonEncode([for (final b in _bt) [b.exp, b.q.text, b.l.text, b.pr.text]]),
      };

  /// Saves what was changed, and only that; with no connection it waits on the
  /// phone and goes up by itself.
  Future<void> _save() async {
    if (_saving) return;
    final s = AppScope.read(context);
    if (cleanBarcode(_code.text).isNotEmpty) await _addCode();
    if (!mounted) return;
    final now = _values();
    final changed = {for (final e in now.entries) if (e.value != _was[e.key]) e.key};
    if (changed.isEmpty) return webAlert(context, 'لا يوجد تغيير لحفظه', info: true);
    final fields = <String, dynamic>{
      for (final k in changed)
        if (formFields.containsKey(k))
          k: switch (k) {
            'extraDepartments' => [for (final x in _extraDepts) if (x != _dept) x],
            'extraCategories' => [for (final x in _extraCats) if (x != _cat) x],
            'brand' => now[k]!.isEmpty ? 'GENERIC' : now[k]!,
            'meta' => fixMetaOrder(now[k]!),
            _ => now[k]!,
          },
    };
    final edit = <String, dynamic>{
      if (fields.isNotEmpty) 'fields': fields,
      if (changed.contains('barcodes')) 'barcodes': [..._codes],
      // a price worked out from the cost is not a typed one
      if (changed.contains('price') && _pricing != 'percent' && _pricing != 'syndicate') 'price': num0(now['price']),
      if (changed.contains('طريقة التسعير') || changed.contains('price') && (_pricing == 'percent' || _pricing == 'syndicate')) 'mode': _pricing,
      if (changed.contains('نسبة الإضافة')) 'markup': now['نسبة الإضافة']!.isEmpty ? null : num0(now['نسبة الإضافة']),
      if (changed.contains('سعر الشراء')) 'cost': num0(now['سعر الشراء']),
      if (changed.contains('عدد الأجزاء')) 'subCount': intOf(_subCount.text),
      if (changed.contains('نوع الجزء')) 'subType': now['نوع الجزء'],
      if (changed.contains('أولوية البيع')) 'sellPri': _sellPri,
      if (changed.contains('الكمية') && _qty.text.trim() != _was['الكمية']!.split('+').first) 'qty': intOf(_qty.text),
      if (changed.contains('الكمية') && _loose.text.trim() != _was['الكمية']!.split('+').last) 'loose': intOf(_loose.text),
      if (changed.contains('الوجبات وتواريخ النفاذ') || changed.contains('الكمية') || changed.contains('عدد الأجزاء'))
        'rows': [for (final b in _bt) {'e': b.exp, 'q': intOf(b.q.text), 'l': intOf(b.l.text), 'pr': num0(b.pr.text)}],
      if (changed.contains('حالة الجرد')) 'counted': _counted == 'yes',
      if (changed.contains('part')) 'part': num0(now['part']),
      if (changed.contains('minQty')) 'minQty': now['minQty']!.isEmpty ? null : intOf(now['minQty']),
    };
    setState(() => _saving = true);
    try {
      final sent = await s.saveStock(pid: widget.pid, type: 'form', body: {'edit': edit}, shown: _shown);
      if (!mounted) return;
      webToast(context, sent ? 'تم حفظ الصنف' : 'محفوظ على الهاتف وبانتظار الرفع', kind: SheetKind.info);
      Navigator.pop(context);
    } on StockRefused catch (e) {
      if (!mounted) return;
      final p = e.reload ? s.product('${widget.pid}') : null;
      setState(() {
        _saving = false;
        if (p != null) _load(p);
      });
      await webAlert(context, e.title, text: e.message);
    }
  }

  void _load(Json p) {
    _p = p;
    _name.text = str(p['name']);
    _brand.text = str(p['brand']);
    _meta.text = fixMetaOrder(p['meta']);
    _active.text = str(p['activeIngredient']);
    _keywords.text = str(p['keywords']);
    _details.text = str(p['details']);
    _form = p['form'] == 'other' ? '' : str(p['form']);
    // as stored: the list's own fill-in for an item with none is not a choice
    final raw = AppScope.read(context).engine.pub['${widget.pid}'] ?? p;
    _dept = str(raw['department']);
    _cat = str(raw['category']);
    _pricing = const {'syndicate', 'percent', 'free'}.contains(p['pricing']) ? str(p['pricing']) : 'manual';
    _markup.text = num0(p['markupPct']) > 0 ? jsStr(p['markupPct']) : '';
    _price.text = jsStr(num0(p['price']));
    _cost.text = num0(p['costPrice']) > 0 ? jsStr(p['costPrice']) : '';
    _subCount.text = subCountOf(p) > 0 ? '${subCountOf(p)}' : '';
    _subType.text = str(p['subType']);
    _subPrice.text = hasRetail(p) && num0(p['subPrice']) > 0 ? jsStr(p['subPrice']) : '';
    _loose.text = '${intOf(p['loose'])}';
    _sellPri = str(p['sellPri']).isEmpty ? 'pack' : str(p['sellPri']);
    _qty.text = '${intOf(p['qty'])}';
    _min.text = p['minQty'] == null ? '' : jsStr(p['minQty']);
    _counted = p['counted'] == true ? 'yes' : 'no';
    _extraDepts
      ..clear()
      ..addAll([for (final x in (p['extraDepts'] is List ? p['extraDepts'] as List : const [])) str(x)]);
    _extraCats
      ..clear()
      ..addAll([for (final x in (p['extraCats'] is List ? p['extraCats'] as List : const [])) str(x)]);
    _codes
      ..clear()
      ..addAll(barcodesOf(p));
    _bcClosed = _codes.isNotEmpty;
    for (final b in _bt) {
      b.dispose();
    }
    _bt.clear();
    // fbtLoad: the batches with their counts, then the dates that have none
    for (final b in getBatches(p)) {
      if (b['legacy'] is List) {
        for (final d in b['legacy'] as List) {
          _bt.add(_Bt(str(d), 0, 0, null));
        }
      } else {
        _bt.add(_Bt(str(b['e']), intOf(b['q']), intOf(b['l']), b['pr']));
      }
    }
    for (final d in getProductExpiryDates(p)) {
      if (!_bt.any((b) => b.exp == d)) _bt.add(_Bt(d, 0, 0, null));
    }
    _was = _values();
    // the stored documents, as the save reads them: the screen's own fill-ins are not a change
    final e = AppScope.read(context).engine, id = '${widget.pid}';
    _shown = formMeaning(mergeProduct(e.pub[id] ?? p, e.stock[id], e.cost[id]), owner: AppScope.read(context).isOwner);
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    for (final b in _bt) {
      b.dispose();
    }
    super.dispose();
  }

  // ---------- small pieces in the web's look ----------

  Widget _lbl(String t, {Widget? after, double bottom = 6}) => Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Row(children: [
          Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(13.12, FontWeight.w800, _label, 19.68))),
          if (after != null) ...[const SizedBox(width: 6), after],
        ]),
      );

  Widget _field(TextEditingController c, String key, {String hint = '', bool number = false, bool ltr = false, int lines = 1, TextAlign? align, ValueChanged<String>? onChanged}) => Container(
        key: Key(key),
        height: lines > 1 ? null : 48,
        constraints: lines > 1 ? const BoxConstraints(minHeight: 96) : null,
        decoration: BoxDecoration(color: _fieldBg, borderRadius: BorderRadius.circular(12), border: Border.all(color: _fieldLine)),
        alignment: lines > 1 ? Alignment.topRight : Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: TextField(
          controller: c,
          maxLines: lines,
          minLines: lines > 1 ? 3 : 1,
          textDirection: ltr ? TextDirection.ltr : null,
          // the web: Latin text from the left, numbers on the right
          textAlign: align ?? (ltr && !number ? TextAlign.left : TextAlign.right),
          keyboardType: number ? TextInputType.number : (lines > 1 ? TextInputType.multiline : TextInputType.text),
          style: css(16, FontWeight.w400, wText, 24),
          onChanged: (v) {
            onChanged?.call(v);
            setState(() {});
          },
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(vertical: lines > 1 ? 12 : 0),
            hintText: hint.isEmpty ? null : hint,
            hintTextDirection: ltr ? TextDirection.ltr : null,
            hintStyle: css(16, FontWeight.w400, const Color(0xFF757575), 24),
          ),
        ),
      );

  /// A select of the web (.ss-btn): the chosen label with its chevron at the left.
  Widget _select(String key, String label, Future<void> Function() onTap, {bool bold = false, Color? bg, TextStyle? style, double height = 48, double radius = 12, Color chevron = wText, double chevronSize = 16}) => Box(
        key: Key(key),
        height: height,
        radius: radius,
        color: bg ?? _fieldBg,
        border: _fieldLine,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        onTap: () => onTap(),
        child: Row(children: [
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: style ?? css(16, bold ? FontWeight.w700 : FontWeight.w400, wText, 24))),
          const SizedBox(width: 8),
          WebIc('lu_chevron_down', size: chevronSize, color: chevron),
        ]),
      );

  /// The classification's searchable select (.ss-btn): white, its words greyed.
  Widget _ss(String key, String label, Future<void> Function() onTap) =>
      _select(key, label, onTap, bg: Colors.white, style: css(13.44, FontWeight.w500, _label, 17), chevron: wMute, chevronSize: 14.8);

  Future<String?> _pick(String title, String value, List<(String, String)> options) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .8),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), children: [
              Text(title, style: css(16.8, FontWeight.w800, wNavy, 25)),
              const SizedBox(height: 6),
              for (final (v, t) in options)
                InkWell(
                  key: Key('pick-$v'),
                  onTap: () => Navigator.pop(c, v),
                  child: SizedBox(
                    height: 46,
                    child: Row(children: [
                      Expanded(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(15, FontWeight.w700, wNavy, 22))),
                      if (v == value) const WebIc('lu_check', size: 18, color: wGreen),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
      );

  /// .icon-btn: its icon before the words, as the web's emoji was.
  Widget _btn(String text, String key, VoidCallback onTap, {String? icon, double? width, double height = 48, double pad = 12}) => Box(
        key: Key(key),
        width: width,
        height: height,
        radius: 12,
        color: Colors.white,
        border: _fieldLine,
        alignment: width == null ? null : Alignment.center,
        padding: width == null ? EdgeInsets.symmetric(horizontal: pad) : null,
        onTap: onTap,
        child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
          if (icon != null) ...[WebIc(icon, size: 16.9, color: wNavy), const SizedBox(width: 7)],
          Text(text, style: css(14.08, FontWeight.w700, wNavy, 21)),
        ]),
      );

  // ---------- the sections (formsec.js FS_DEF) ----------

  Widget _section(String id, String icon, String title, List<Widget> body, {String sum = '', bool dot = true, bool bad = false, bool chev = true}) {
    final open = _open.contains(id);
    return Container(
      key: Key('fs-$id'),
      margin: const EdgeInsets.only(top: 16),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _fieldLine))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('fs-bar-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
          child: SizedBox(
            height: 50,
            child: Row(children: [
              SizedBox(width: 25, child: Align(alignment: AlignmentDirectional.centerStart, child: WebIc(icon, size: 22.1, color: wNavy))),
              const SizedBox(width: 8),
              if (!chev) Expanded(child: Text(title, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: css(14.72, FontWeight.w800, wNavy, 17))) else Text(title, maxLines: 1, style: css(14.72, FontWeight.w800, wNavy, 17)),
              if (chev) const SizedBox(width: 14),
              if (chev) Expanded(child: open || sum.isEmpty ? const SizedBox() : Text(sum, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.left, style: css(12, FontWeight.w700, wMute, 14))),
              if (dot) ...[
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: bad ? const Color(0xFFF59E0B) : const Color(0xFF22C55E), boxShadow: bad ? const [BoxShadow(color: Color(0x33F59E0B), spreadRadius: 3)] : null),
                ),
                const SizedBox(width: 8),
              ],
              if (chev) WebIc(open ? 'lu_chevron_up' : 'lu_chevron_down', size: 13.3, color: wMute),
            ]),
          ),
        ),
        if (open) Padding(padding: const EdgeInsets.only(top: 2, bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
      ]),
    );
  }

  Widget _sub(String id, String icon, String title, List<Widget> body, {String sum = '', bool first = false}) {
    final open = _open.contains(id);
    return Container(
      key: Key('fs-$id'),
      margin: EdgeInsets.only(bottom: open ? 10 : 0),
      // a dashed rule over every part but the first
      child: CustomPaint(foregroundPainter: first ? null : const _DashTop(_fieldLine), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: Key('fs-bar-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
          child: SizedBox(
            height: 44,
            child: Row(children: [
              SizedBox(width: 25, child: Align(alignment: AlignmentDirectional.centerStart, child: WebIc(icon, size: 22.1, color: wNavy))),
              const SizedBox(width: 8),
              Text(title, maxLines: 1, style: css(14.4, FontWeight.w800, wNavy, 17)),
              const SizedBox(width: 14),
              Expanded(child: open || sum.isEmpty ? const SizedBox() : Text(sum, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: css(12, FontWeight.w700, wMute, 14))),
              // the web turns the open section's arrow, and with it its parts' arrows
              const WebIc('lu_chevron_up', size: 13.3, color: wMute),
            ]),
          ),
        ),
        if (open) Padding(padding: const EdgeInsets.only(top: 2), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body)),
      ])),
    );
  }

  Widget _two(Widget right, Widget left) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: right), const SizedBox(width: 12), Expanded(child: left)]);

  Widget _group(String label, Widget field, {Widget? after, double bottom = 12}) => Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_lbl(label, after: after), field]),
      );

  // ---------- the parts ----------

  /// formx.js fxPrev: the item's card as it will look.
  Widget _preview(AppState s) {
    final price = num0(_price.text), qty = intOf(_qty.text);
    final formTxt = _form.isEmpty ? '' : (s.forms.choices().where((f) => f.$1 == _form).firstOrNull?.$2 ?? '');
    final meta = [_meta.text.trim(), formTxt].where((x) => x.isNotEmpty).join(' | ');
    final img = _p == null ? '' : str(_p!['img']);
    return Container(
      key: const Key('fx-prev'),
      margin: const EdgeInsets.only(top: 10, bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: wLine),
        gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Colors.white, Color(0xFFF8FAFC)]),
        boxShadow: [cssShadow(const Color(0x0F0F1C38), 0, 2, 10)],
      ),
      child: Row(children: [
        Container(
          width: 52,
          height: 52,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: const Color(0xFFEEF2F7), borderRadius: BorderRadius.circular(12)),
          alignment: Alignment.center,
          child: img.isNotEmpty ? ProductImage(img, placeholder: 30) : const WebIc('lu_pill', size: 30.7, color: wText),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(_brand.text.trim().isEmpty ? 'الشركة' : _brand.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w700, wMute, 18)),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Text(_name.text.trim().isEmpty ? 'اسم المادة' : _name.text.trim(), maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.left, style: css(14.72, FontWeight.w700, wText, 22.08)),
            ),
            if (meta.isNotEmpty)
              Directionality(textDirection: TextDirection.ltr, child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.left, style: css(12, FontWeight.w400, wSec, 18))),
          ]),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 70,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(fmtNum(price), maxLines: 1, style: css(16.8, FontWeight.w700, wNavy, 25.2)),
            // in the line of the column (24 px), as the web's inline small
            Text('د.ع', style: css(12, FontWeight.w400, wMute, 24)),
            const SizedBox(height: 3),
            Container(
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: qty > 0 ? wOkSoft : wRedSoft, borderRadius: BorderRadius.circular(99)),
              child: Text(qty > 0 ? '$qty علبة' : 'نفد', maxLines: 1, style: css(12, FontWeight.w800, qty > 0 ? wOkText : const Color(0xFF991B1B), 18)),
            ),
          ]),
        ),
      ]),
    );
  }

  /// .fm-img: the picture, or the dashed box that picks one.
  Widget _image() {
    final img = _p == null ? '' : str(_p!['img']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: CustomPaint(
          key: const Key('fm-img'),
          foregroundPainter: img.isEmpty ? const _Dashed(Color(0xFF94A3B8), 16, 2) : null,
          child: Container(
            width: 76,
            height: 76,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: const Color(0xFFF8FAFC), borderRadius: BorderRadius.circular(16)),
            child: img.isNotEmpty
                ? ProductImage(img, placeholder: 30)
                : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    // the web's 📷 takes its place but shows nothing
                    const SizedBox(height: 30.7),
                    Text('صورة', style: css(12, FontWeight.w400, wMute, 18)),
                  ]),
          ),
        ),
      ),
    );
  }

  /// data.js addFormBarcode, with one change (Saad 12-31): a scanned code
  /// is added at once with one notice and the camera closes; the web keeps
  /// the camera open and first says «باركود غير مسجّل» for a new code.
  Future<void> _addCode([String? code, bool fromScan = false]) async {
    final c = cleanBarcode(code ?? _code.text);
    if (c.isEmpty) return;
    if (_codes.contains(c)) {
      setState(_code.clear);
      if (fromScan) webToast(context, 'الباركود مضاف أصلاً لهذه المادة', kind: SheetKind.info);
      return;
    }
    final dup = AppScope.read(context).barcodes.find(c);
    if (dup != null && '${dup['id']}' != '${widget.pid}') {
      await webAlert(context, 'الباركود مستعمل', text: 'هذا الباركود مسجّل للصنف: ${dup['name'] ?? ''}');
      return;
    }
    setState(() {
      _codes.add(c);
      _code.clear();
    });
    if (fromScan) webToast(context, 'أُضيف الباركود (${_codes.length})', kind: SheetKind.info);
  }

  /// .fs-bcTop: the barcodes, folded when the item has some (formx.js fxBcInit).
  Widget _barcodes() {
    final n = _codes.length;
    const sum = 'لا يوجد';
    return Container(
      key: const Key('fs-bc'),
      padding: const EdgeInsets.only(top: 4, bottom: 10),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _fieldLine))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: const Key('fx-bch'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _bcClosed = !_bcClosed),
          child: Container(
            // the label's line box: 30 px over the fields, 35.8 alone
            height: _bcClosed ? 35.8 : 30,
            padding: const EdgeInsets.only(top: 1.5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const WebIc('lu_scan_barcode', size: 15.7, color: _label),
              const SizedBox(width: 4),
              Text('الباركود', style: css(13.12, FontWeight.w800, _label, 19.68)),
              const SizedBox(width: 3),
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  // the web's line is LTR: the first code at the left, «N باركود» after it
                  child: n == 0
                      ? Text(sum, maxLines: 1, style: css(12.48, FontWeight.w600, wMute, 14))
                      : Text('$n ${n == 1 ? 'باركود' : 'باركودات'} · ${_codes.first}', maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: css(12.48, FontWeight.w600, wMute, 14)),
                ),
              ),
              SizedBox(width: 15.2, child: const Padding(padding: EdgeInsets.only(top: 2), child: WebIc('lu_chevron_down', size: 13.1, color: wMute))),
            ]),
          ),
        ),
        if (!_bcClosed) ...[
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: _field(_code, 'fBarcode', hint: 'امسح أو اكتب الرقم', number: true, ltr: true, onChanged: (_) {})),
            const SizedBox(width: 8),
            _btn('+', 'bc-add', () => _addCode(), width: 44),
            const SizedBox(width: 8),
            _btn('مسح', 'bc-scan', () async {
              final c = await scanCode(context);
              if (c != null && mounted) await _addCode(c, true);
            }, icon: 'lu_scan_barcode'),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            _btn('توليد باركود داخلي', 'bc-gen', () => _soon('توليد باركود داخلي')),
            const SizedBox(width: 8),
            _btn('طباعة ملصق', 'bc-print', () => _soon('طباعة ملصق'), icon: 'lu_tag'),
          ]),
          // #fBarcodeChips: 8 px over it, even with none
          const SizedBox(height: 8),
          if (_codes.isNotEmpty) ...[
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (var i = 0; i < _codes.length; i++)
                // .bc-chip (dir=ltr): 5/6/5/10 padding, 6 gap, a 20 px round ✕
                Container(
                  key: Key('bc-chip-$i'),
                  padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
                  decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFFD5DBE6))),
                  child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
                    Flexible(child: Text('${i == 0 ? '★ ' : ''}${_codes[i].length > 18 ? '${_codes[i].substring(0, 9)}…${_codes[i].substring(_codes[i].length - 6)}' : _codes[i]}', maxLines: 1, overflow: TextOverflow.clip, textDirection: TextDirection.ltr, style: css(12.8, FontWeight.w800, wNavy))),
                    const SizedBox(width: 6),
                    Box(width: 20, height: 20, radius: 10, color: const Color(0xFFCBD5E1), label: 'حذف', onTap: () => setState(() => _codes.removeAt(i)), child: Text('✕', style: css(12, FontWeight.w400, const Color(0xFF0F172A), 12))),
                  ]),
                ),
            ]),
          ],
        ],
      ]),
    );
  }

  Future<void> _soon(String what) => webAlert(context, what, text: 'هذا الجزء لم يكتمل في التطبيق بعد.', info: true);

  String get _unit => _subType.text.trim().isEmpty ? 'جزء' : _subType.text.trim();
  int get _sc => intOf(_subCount.text);

  /// data.js fbtRender: a row for each batch.
  List<Widget> _batches(AppState s) {
    final retail = _sc > 1;
    final out = <Widget>[
      Text(_hint, style: css(12, FontWeight.w600, wMute, 20.4)),
      const SizedBox(height: 6),
    ];
    for (var i = 0; i < _bt.length; i++) {
      final b = _bt[i];
      Widget small(String t, Widget f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t, style: css(12, FontWeight.w800, _small, 18)),
            const SizedBox(height: 3),
            f,
          ]);
      final month = b.exp.length >= 7 ? '${_months[(intOf(b.exp.substring(5, 7)) - 1).clamp(0, 11)].substring(0, 3)} ${b.exp.substring(0, 4)}' : '';
      out.add(Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          flex: 1095,
          child: Box(
            key: Key('bt-exp-$i'),
            height: 48,
            radius: 12,
            color: _fieldBg,
            border: _fieldLine,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onTap: () async {
              final m = await pickMonth(context, b.exp, s.outbox.serverNow);
              if (m != null && mounted) setState(() => b.exp = m);
            },
            child: Row(textDirection: TextDirection.ltr, children: [
              Expanded(child: Text(month.isEmpty ? '-------- ----' : month, maxLines: 1, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(16, FontWeight.w400, wText, 24))),
              const WebIc('lu_calendar_days', size: 16, color: wText),
            ]),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(flex: 782, child: small('علب', _field(b.q, 'bt-q-$i', number: true, ltr: true, align: TextAlign.center))),
        if (retail) ...[const SizedBox(width: 6), Expanded(flex: 782, child: small('أجزاء', _field(b.l, 'bt-l-$i', number: true, ltr: true, align: TextAlign.center)))],
        const SizedBox(width: 6),
        Box(
          key: Key('bt-del-$i'),
          width: 48,
          height: 48,
          radius: 12,
          color: wRedSoft,
          border: const Color(0xFFFECACA),
          label: 'حذف هذه الدفعة',
          onTap: () => setState(() => _bt.removeAt(i).dispose()),
          child: const WebIc('lu_x', size: 18, color: wRed),
        ),
      ]));
      out.add(const SizedBox(height: 6));
      out.add(Text('سعر هذه الدفعة (اختياري)', style: css(12, FontWeight.w800, _small, 18)));
      out.add(const SizedBox(height: 3));
      out.add(_field(b.pr, 'bt-pr-$i', hint: 'مثال: 13750', number: true, ltr: true, align: TextAlign.center));
      out.add(const SizedBox(height: 6));
    }
    if (_bt.isNotEmpty) {
      var q = 0, l = 0;
      for (final b in _bt) {
        q += intOf(b.q.text);
        l += intOf(b.l.text);
      }
      out.add(Text('الإجمالي بالدفعات: $q علبة${retail && l > 0 ? ' + $l جزء' : ''}', key: const Key('fbt-tot'), textAlign: TextAlign.center, style: css(12.8, FontWeight.w800, wNavy, 19.2)));
      out.add(const SizedBox(height: 6));
    }
    out.add(Align(
      alignment: AlignmentDirectional.centerStart,
      child: _btn('+ إضافة دفعة', 'bt-add', () => setState(() => _bt.add(_Bt('', 0, 0, null))), height: 44, pad: 16.9),
    ));
    return out;
  }

  /// purchase.js puCostHint: the last cost of a receipt, with «استخدمه».
  Widget? _costHint(AppState s) {
    if (!s.isOwner) return null;
    final pid = widget.pid;
    final lines = <(Json, Map)>[
      for (final r in s.purchases.data?.purchases ?? const <Json>[])
        if (!truthy(r['cancelled']) && !puIsBonusOnly(r))
          for (final l in (r['items'] is List ? (r['items'] as List) : const []).whereType<Map>())
            if (intOf(l['pid']) == pid && num0(l['cost']) > 0 && num0(l['qty']) > 0) (r, l)
    ]..sort((a, b) => str(b.$1['date']).compareTo(str(a.$1['date'])));
    const green = Color(0xFF065F46);
    final box = BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10));
    if (lines.isEmpty) {
      return Container(
        margin: const EdgeInsets.only(top: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: box,
        child: Text('لا يوجد سعر شراء مسجّل لهذه المادة بالوارد.', style: css(12.8, FontWeight.w700, const Color(0xFF64748B), 20)),
      );
    }
    final (r, l) = lines.first;
    final d = str(r['date']);
    final date = d.length >= 10 ? '${d.substring(8, 10)}/${d.substring(5, 7)}/${d.substring(0, 4)}' : d;
    return Container(
      key: const Key('cost-hint'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: box,
      child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text.rich(TextSpan(children: [
          const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 4), child: WebIc('lu_package_open', size: 15, color: green))),
          const TextSpan(text: 'آخر سعر شراء بالوارد: '),
          TextSpan(text: fmtNum(l['cost']), style: const TextStyle(fontWeight: FontWeight.w900)),
          TextSpan(text: ' (${str(r['supplier'])} — $date)'),
        ]), style: css(12.8, FontWeight.w700, green, 19.6)),
        if (!_costUsed && num0(_cost.text) != num0(l['cost']))
          Box(
            key: const Key('cost-use'),
            height: 48,
            alignment: null,
            radius: 12,
            color: Colors.white,
            border: wSoftLine,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onTap: () => setState(() {
              _cost.text = jsStr(l['cost']);
              _costUsed = true;
            }),
            child: Text('استخدمه', style: css(13.6, FontWeight.w800, wNavy, 20)),
          ),
      ]),
    );
  }

  String _priceHint() => switch (_pricing) {
        'free' => 'اكتب سعر البيع.',
        'syndicate' => 'يُحسب السعر من سعر الشراء حسب كتاب النقابة.',
        'percent' => 'يُحسب السعر من سعر الشراء + النسبة.',
        _ => 'اكتب السعر المطبوع على ملصق الوزارة.',
      };

  List<Widget> _pricingBody(AppState s) {
    final pr = num0(_price.text), co = num0(_cost.text);
    final hint = _costHint(s);
    return [
      _select('fPriceMode', _priceModes.firstWhere((m) => m.$1 == _pricing).$2, () async {
        final v = await _pick('طريقة التسعير', _pricing, _priceModes);
        if (v != null) setState(() => _pricing = v);
      }),
      if (_pricing == 'percent') ...[const SizedBox(height: 8), _group('نسبة الإضافة على سعر الشراء (%)', _field(_markup, 'fMarkup', hint: 'مثال: 25', number: true, ltr: true), bottom: 0)],
      Padding(padding: const EdgeInsets.only(top: 5, bottom: 17), child: Text(_priceHint(), key: const Key('fPriceHint'), style: css(13.33, FontWeight.w400, const Color(0xFF64748B), 14))),
      _two(
        _group('سعر البيع (د.ع)', _field(_price, 'fPrice', number: true, ltr: true), bottom: 0),
        s.isOwner
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _lbl('سعر الشراء', after: Row(mainAxisSize: MainAxisSize.min, children: [const WebIc('lu_lock', size: 12, color: wMute), const SizedBox(width: 3), Text('خاص', style: css(12, FontWeight.w600, wMute, 12))])),
                _field(_cost, 'fCost', hint: 'لحساب الربح', number: true, ltr: true),
                if (hint != null) hint,
              ])
            : const SizedBox(),
      ),
      if (pr > 0 && co > 0)
        Container(
          key: const Key('fMarginLive'),
          margin: EdgeInsets.only(top: hint == null ? 8 : 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: pr < co ? const Color(0xFFFEE2E2) : const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'الربح: '),
              TextSpan(text: '${fmtNum(pr - co)} د.ع (${((pr - co) / pr * 100).toStringAsFixed(1)}٪)', style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
            style: css(13.44, FontWeight.w700, pr < co ? const Color(0xFF991B1B) : const Color(0xFF065F46), 20.2),
          ),
        ),
    ];
  }

  List<Widget> _retailBody() {
    Widget cell(String t, Widget f) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12, FontWeight.w700, _label, 18)),
          const SizedBox(height: 4),
          f,
        ]);
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          const WebIc('lu_puzzle', size: 15, color: _label),
          const SizedBox(width: 4),
          Text('البيع بالتجزئة (اختياري)', style: css(13.12, FontWeight.w800, _label, 21.3)),
        ]),
      ),
      _two(cell('عدد الأجزاء في العبوة', _field(_subCount, 'fSubCount', hint: 'مثال: 10', number: true, ltr: true)), cell('حجم الجزء', _field(_subType, 'fSubType', hint: 'يُحسب تلقائياً (مثال: 8)'))),
      const SizedBox(height: 10),
      _two(cell('سعر الجزء (يُحسب تلقائياً)', _field(_subPrice, 'fSubPrice', number: true, ltr: true)), cell('أجزاء مفتوحة من عبوة', _field(_loose, 'fLoose', number: true, ltr: true))),
      const SizedBox(height: 10),
      _two(
        cell('أولوية البيع', _select('fSellPri', _sellPris.firstWhere((x) => x.$1 == _sellPri, orElse: () => _sellPris.first).$2, () async {
          final v = await _pick('أولوية البيع', _sellPri, _sellPris);
          if (v != null) setState(() => _sellPri = v);
        })),
        const SizedBox(),
      ),
    ];
  }

  /// count.js cnFormDraw: counted or not, and the count list it is on.
  List<Widget> _countBody() => [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(children: [
            const WebIc('lu_clipboard_list', size: 15, color: _label),
            const SizedBox(width: 4),
            Text('الجرد', style: css(13.12, FontWeight.w800, _label, 19.68)),
          ]),
        ),
        _group(
            'حالة الجرد',
            _select('cn-state', _counted == 'yes' ? 'مجرودة' : 'غير مجرودة', () async {
              final v = await _pick('حالة الجرد', _counted, const [('yes', 'مجرودة'), ('no', 'غير مجرودة')]);
              if (v != null) setState(() => _counted = v);
            })),
        _group('قائمة الجرد', _select('cn-list', '— غير مضافة لأي قائمة —', () async {}), bottom: 0),
      ];

  /// A box that opens a list with ticks (.fs-dd), «اختر أقساماً إضافية...».
  Widget _multi(String key, String hint, List<String> chosen, List<String> options, String title) => _select(key, chosen.isEmpty ? hint : chosen.join('، '), bg: Colors.white, height: 44, radius: 10, style: css(13.12, FontWeight.w400, _label, 16), chevron: _label, chevronSize: 15.4, () async {
        final picked = await showModalBottomSheet<List<String>>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.white,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
          builder: (c) {
            final now = [...chosen];
            return StatefulBuilder(
              builder: (c, set) => SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .8),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Padding(padding: const EdgeInsets.fromLTRB(20, 16, 20, 8), child: Text(title, style: css(16.8, FontWeight.w800, wNavy, 25))),
                    Flexible(
                      child: ListView(shrinkWrap: true, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                        if (options.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('لا يوجد', textAlign: TextAlign.center, style: css(13, FontWeight.w400, wMute, 20))),
                        for (final o in options)
                          CheckboxListTile(
                            key: Key('dd-$o'),
                            value: now.contains(o),
                            onChanged: (v) => set(() => v == true ? now.add(o) : now.remove(o)),
                            title: Text(o, style: css(14.08, FontWeight.w700, wNavy, 21)),
                            controlAffinity: ListTileControlAffinity.leading,
                          ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Box(height: 48, radius: 12, color: wNavy, onTap: () => Navigator.pop(c, now), child: Text('تم', style: css(14.08, FontWeight.w800, Colors.white, 21))),
                    ),
                  ]),
                ),
              ),
            );
          },
        );
        if (picked != null) {
          setState(() => chosen
            ..clear()
            ..addAll(picked));
        }
      });

  List<Widget> _classBody(AppState s) {
    final depts = deptList(s.engine.settings, s.products), cats = subsFor(s.engine.settings, _dept);
    Widget note(String t) => Padding(padding: const EdgeInsets.only(top: 6, bottom: 4), child: Text(t, style: css(12, FontWeight.w400, _label, 18)));
    return [
      _lbl('القسم الرئيسي'),
      _ss('fDepartment', _dept.isEmpty ? 'اختر…' : _dept, () async {
        final v = await _pick('القسم الرئيسي', _dept, [for (final d in depts) (d, d)]);
        if (v != null) {
          setState(() {
            _dept = v;
            if (!subsFor(s.engine.settings, v).contains(_cat)) _cat = '';
          });
        }
      }),
      note('يظهر أيضاً في قسم:'),
      _multi('fExtraDepts', 'اختر أقساماً إضافية...', _extraDepts, [for (final d in depts) if (d != _dept) d], 'أقسام إضافية'),
      const SizedBox(height: 12),
      _lbl('التصنيف الفرعي'),
      _ss('fCategory', _cat.isEmpty ? 'اختر…' : _cat, () async {
        final v = await _pick('التصنيف الفرعي', _cat, [for (final c in cats) (c, c)]);
        if (v != null) setState(() => _cat = v);
      }),
      note('ويظهر أيضاً في تصنيف:'),
      _multi('fExtraCats', 'اختر تصنيفات إضافية...', _extraCats, [for (final c in cats) if (c != _cat) c], 'تصنيفات إضافية'),
    ];
  }

  List<Widget> _moreBody() => [
        _group('المادة الفعالة', _field(_active, 'fActive', hint: 'مثال: Tretinoin — للمركّب: Clindamycin + Benzoyl peroxide', ltr: true)),
        _group('كلمات مفتاحية', _field(_keywords, 'fKeywords', hint: 'مثال: مسكن، ألم رأس، بديل كذا...')),
        _group('المادة الفعالة والاستخدام', _field(_details, 'fDetails', lines: 3), bottom: 0),
      ];

  /// .scan-box: filling the form from a photo or a typed name.
  Widget _scanBox() => Container(
        key: const Key('scan-box'),
        margin: const EdgeInsets.only(top: 8, bottom: 14),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _fieldLine))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GestureDetector(
            key: const Key('scan-head'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _scanOpen = !_scanOpen),
            child: SizedBox(
              height: 38,
              child: Row(children: [
                SizedBox(width: 18.5, child: WebIc(_scanOpen ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: wMute)),
                const Spacer(),
                const WebIc('lu_sparkles', size: 19, color: wNavy),
                const SizedBox(width: 6),
                Text('تعبئة سريعة', style: css(15.2, FontWeight.w800, wNavy, 24.4)),
              ]),
            ),
          ),
          if (_scanOpen) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Box(key: const Key('scan-cam'), height: 52, radius: 12, color: wNavy, onTap: () => _soon('التعبئة من الكاميرا'), child: Row(mainAxisSize: MainAxisSize.min, children: [Text('كاميرا', style: css(14.08, FontWeight.w800, Colors.white, 21)), const SizedBox(width: 6), const WebIc('lu_camera', size: 17, color: Colors.white)]))),
              const SizedBox(width: 8),
              Expanded(child: Box(key: const Key('scan-gal'), height: 52, radius: 12, color: Colors.white, border: wNavy, onTap: () => _soon('التعبئة من الاستوديو'), child: Row(mainAxisSize: MainAxisSize.min, children: [Text('الاستوديو', style: css(14.08, FontWeight.w800, wNavy, 21)), const SizedBox(width: 6), const WebIc('lu_image', size: 17, color: wNavy)]))),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: _field(_lookup, 'nameLookupInput', hint: 'أو اكتب اسم المنتج: Differin 0.1%', ltr: true)),
              const SizedBox(width: 8),
              Box(key: const Key('scan-go'), width: 78, height: 48, radius: 12, color: const Color(0xFFF5A623), onTap: () => _soon('التعبئة بالاسم'), child: Row(mainAxisSize: MainAxisSize.min, children: [Text('املأ', style: css(14.08, FontWeight.w800, wNavy, 21)), const SizedBox(width: 4), const WebIc('lu_search', size: 15, color: wNavy)])),
            ]),
            const SizedBox(height: 6),
            Text('صوّر واجهة العبوة بإضاءة جيدة. راجع القيم قبل الحفظ.', style: css(12, FontWeight.w400, wMute, 18)),
          ],
        ]),
      );

  /// #qkBox: the quick entry of this phone (a line that opens its settings).
  Widget _quick() => Box(
        key: const Key('qk-box'),
        height: 46,
        radius: 12,
        color: const Color(0xFFF8FAFC),
        border: wLine,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        onTap: () => _soon('الإدخال السريع'),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const WebIc('lu_zap', size: 18, color: wNavy),
          Text('الإدخال السريع', style: css(13.76, FontWeight.w800, wNavy, 21)),
          Text('إعدادات هذا الجهاز', style: css(12, FontWeight.w600, wMute, 18)),
        ]),
      );

  Widget _addBox(String text, String key) => CustomPaint(
        key: Key(key),
        foregroundPainter: const _Dashed(Color(0xFF718096), 12, 1),
        child: Box(height: 48, radius: 12, onTap: () => _soon(text), child: Text('+ $text', style: css(16, FontWeight.w800, wMute, 24))),
      );

  List<Widget> _links() => [
        const SizedBox(height: 8),
        Text.rich(
          TextSpan(children: [
            const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 4), child: WebIc('lu_link', size: 15, color: _label))),
            TextSpan(text: 'المواد المرافقة (اختياري)', style: css(13.12, FontWeight.w800, _label, 20.5)),
            TextSpan(text: ' — تُقترح عند البيع، مثل السرنجة والماء المقطر للأمبول', style: css(13.12, FontWeight.w400, const Color(0xFF64748B), 20.5)),
          ]),
        ),
        const SizedBox(height: 6),
        _addBox('إضافة مادة مرافقة', 'lk-add'),
        const SizedBox(height: 12),
        SizedBox(
          height: 21.3,
          child: Row(children: [
            const WebIc('lu_repeat', size: 15, color: _label),
            const SizedBox(width: 4),
            Text('البدائل (اختياري)', style: css(13.12, FontWeight.w800, _label, 19.68)),
          ]),
        ),
        const SizedBox(height: 6),
        _addBox('إضافة بديل', 'alt-add'),
        const SizedBox(height: 6),
        Text('مواد بنفس المادة الفعالة يظهر تنبيهها عند بيع هذه المادة.', style: css(13.33, FontWeight.w400, wMute, 22.7)),
      ];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = _p;
    final forms = <(String, String)>[('', 'تلقائي (حسب الاسم والعبوة)'), ('none', 'بدون شكل دوائي'), ...s.forms.choices()];
    final pr = num0(_price.text), co = num0(_cost.text);
    final q = intOf(_qty.text);
    final dates = _bt.where((b) => b.exp.isNotEmpty).length;
    final datesTxt = dates == 0 ? '' : '$dates ${dates == 1 ? 'دفعة' : 'دفعات'}';
    final margin = pr > 0 && co > 0 ? 'هامش ${((pr - co) / pr * 100).toStringAsFixed(1)}٪' : '';
    // not left while a save is on its way
    return PopScope(canPop: !_saving, child: Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: 'تعديل بيانات الصنف', icon: const WebIc('lu_pencil', size: 20.16, color: wTitle), titleTop: 57.9, actions: headerTools(context), onClose: null),
        Expanded(
          child: p == null
              ? Center(child: Text('المادة غير موجودة', style: css(14, FontWeight.w700, wMute, 20)))
              : ListView(key: const Key('item-form'), padding: const EdgeInsets.symmetric(horizontal: 14), children: [
                  _preview(s),
                  _image(),
                  _barcodes(),
                  const SizedBox(height: 8),
                  _section('basic', 'lu_tag', 'الأساسي', sum: [_name.text.trim(), _brand.text.trim()].where((x) => x.isNotEmpty).join(' · '), bad: _name.text.trim().isEmpty, [
                    _group('الاسم التجاري والتركيز', _field(_name, 'fName', ltr: true)),
                    _group('الشركة', _field(_brand, 'fBrand', ltr: true)),
                    _two(
                      _group('حجم العبوة', _field(_meta, 'fMeta', hint: '30 أو 50 ml', ltr: true)),
                      _group('الشكل الدوائي', _select('fForm', forms.where((f) => f.$1 == _form).firstOrNull?.$2 ?? forms.first.$2, () async {
                        final v = await _pick('الشكل الدوائي', _form, forms);
                        if (v != null) setState(() => _form = v);
                      })),
                    ),
                  ]),
                  _section('ps', 'lu_wallet', 'الدفعات والتسعير والمخزون', sum: [pr > 0 ? '${fmtNum(pr)} د.ع' : 'غير مسعّر', margin, '$q علبة', datesTxt].where((x) => x.isNotEmpty).join(' · '), bad: !(pr > 0), [
                    _sub('exp', 'lu_calendar_days', 'الدفعات وتواريخ النفاذ', _batches(s), sum: datesTxt.isEmpty ? 'لا يوجد' : datesTxt, first: true),
                    _sub('price', 'lu_wallet', 'طريقة التسعير', _pricingBody(s), sum: pr > 0 ? '${fmtNum(pr)} د.ع' : 'غير مسعّر'),
                    _sub('retail', 'lu_puzzle', 'البيع بالتجزئة', _retailBody(), sum: _sc > 1 ? '$_sc $_unit${num0(_subPrice.text) > 0 ? ' · ${fmtNum(num0(_subPrice.text))} د.ع' : ''}' : 'بدون تجزئة'),
                    _sub('stock', 'lu_package', 'المخزون', [
                      _two(_group('العدد المتوفر (علب)', _field(_qty, 'fQty', number: true, ltr: true), bottom: 0), _group('تنبيه عند (علب)', _field(_min, 'fMinQty', hint: 'الحد العام', number: true, ltr: true), bottom: 0)),
                    ], sum: '$q علبة${intOf(_min.text) > 0 ? ' · تنبيه ${_min.text.trim()}' : ''}'),
                  ]),
                  _section('cnt', 'lu_clipboard_list', 'الجرد', _countBody()),
                  _section('cls', 'lu_folders', 'التصنيف', sum: [_dept, _cat].where((x) => x.isNotEmpty).join(' › '), bad: _dept.isEmpty, _classBody(s)),
                  _section('more', 'lu_microscope', 'الاسم العلمي والكلمات المفتاحية والاستخدام', dot: false, chev: false, sum: [_active.text.trim(), _keywords.text.trim()].where((x) => x.isNotEmpty).join(' · '), _moreBody()),
                  _scanBox(),
                  _quick(),
                  ..._links(),
                  const SizedBox(height: 12),
                ]),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: _fieldLine))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 11 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            Expanded(
              child: Box(
                key: const Key('fm-save'),
                height: 48,
                radius: 12,
                color: wNavy,
                border: wNavy,
                onTap: _save,
                child: Text(_saving ? 'جارٍ الحفظ…' : 'حفظ في السحابة', style: css(14.08, FontWeight.w800, Colors.white, 21)),
              ),
            ),
            const SizedBox(width: 10),
            Box(
              key: const Key('fm-cancel'),
              width: 92,
              height: 48,
              radius: 12,
              color: Colors.white,
              border: _fieldLine,
              onTap: () => Navigator.maybePop(context),
              child: Text('إلغاء', style: css(14.08, FontWeight.w800, wNavy, 21)),
            ),
          ]),
        ),
      ]),
    ));
  }
}

/// A dashed rounded border (the picture box, «＋ إضافة بديل»).
class _Dashed extends CustomPainter {
  const _Dashed(this.color, this.radius, this.width);
  final Color color;
  final double radius, width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final h = width / 2;
    final path = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(h, h, size.width - width, size.height - width), Radius.circular(radius)));
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += width * 5) {
        canvas.drawPath(m.extractPath(d, d + width * 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}

/// The web's 1px dashed rule over a part of a section.
class _DashTop extends CustomPainter {
  const _DashTop(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 3, 1), p);
    }
  }

  @override
  bool shouldRepaint(_DashTop old) => false;
}
