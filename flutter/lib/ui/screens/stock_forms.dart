// The three stock screens: receive a quantity, correct the count by batch, and
// edit price / barcode / minimum quantity. Full screens, saving needs a
// connection (ui/stock_changes.dart).
import 'package:flutter/material.dart';

import '../../core/barcode.dart';
import '../../core/js.dart';
import '../../core/new_item.dart';
import '../../core/pricing.dart';
import '../../core/stock.dart';
import '../../core/stock_edit.dart';
import '../app_state.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../theme.dart';
import '../web/header.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart';
import 'item_sheet.dart';
import 'scanner.dart';

part 'new_item_form.dart';

const receiveNote = 'هذه الشاشة تزيد كمية المخزون فقط. لا تسجّل شراءً ولا ديناً على المذخر ولا كلفة.\nلا تُدخل هذه الكمية مرة ثانية في «الوارد»، وإلا أُضيفت مرتين.';
const countNote = 'إذا كانت لهذه المادة قائمة وارد لم تُطبَّق بعد، فلا تطبّقها من الموقع بعد هذا التصحيح، وإلا أُضيفت كميتها مرتين.\nاستيراد ملف واتساب في الموقع لا يعلم بهذا الجرد.';
const oldMonthNote = 'تاريخ النفاذ المختار قد مضى';

/// The buttons on the item card and the inspector.
class StockButtons extends StatelessWidget {
  const StockButtons(this.p, {super.key});
  final Json p;

  Future<void> _open(BuildContext context, Widget Function(int pid) screen) async {
    final s = AppScope.read(context);
    final pid = intOf(p['id']);
    final held = s.stockBlock(pid);
    if (held != null) return appNotice(context, title: 'انتظر', text: held);
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen(pid)));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.canEditStock || truthy(p['arch'])) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: AppButton('استلام كمية', key: const Key('stock-receive'), onTap: () => _open(context, ReceiveScreen.new))),
          const SizedBox(width: 8),
          Expanded(child: AppButton('تصحيح الرصيد', key: const Key('stock-count'), onTap: () => _open(context, CountScreen.new))),
        ]),
        const SizedBox(height: 8),
        AppButton('السعر والباركود وحد التنبيه', key: const Key('stock-edit'), color: soft, textColor: navy, onTap: () => _open(context, EditItemScreen.new)),
      ]),
    );
  }
}

String qtyText(Map p, int q, int l) => hasRetail(p) && l != 0 ? '$q علبة + $l ${subTypeOf(p)}' : '$q علبة';

String changeText(Map p, ({int q, int l}) after) => 'الرصيد من ${qtyText(p, intOf(p['qty']), intOf(p['loose']))} إلى ${qtyText(p, after.q, after.l)}';

/// The quantity before and after, on one line (no arrows: the fonts have none).
class _Change extends StatelessWidget {
  const _Change(this.p, this.after);
  final Json p;
  final ({int q, int l}) after;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('stock-change'),
        height: 44,
        margin: const EdgeInsets.only(top: 12),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12)),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(changeText(p, after), maxLines: 1, style: ts(15, FontWeight.w800, navy)),
        ),
      );
}

Widget _note(String text, {Key? key}) => Container(
      key: key,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF59E0B))),
      child: Text(text, style: ts(13, FontWeight.w800, const Color(0xFF92400E), 1.6)),
    );

Widget _labelled(String label, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w700, textSub)),
      const SizedBox(height: 4),
      field,
    ]);

Widget _number(String label, TextEditingController c, VoidCallback onChanged, String key, {String hint = '0'}) =>
    _labelled(label, AppField(key: Key(key), controller: c, hint: hint, ltr: true, keyboard: TextInputType.number, onChanged: (_) => onChanged()));

String monthLabel(String e) => e.isEmpty ? 'بدون تاريخ' : '${e.substring(5)}/${e.substring(0, 4)}';

bool pastMonth(String e, DateTime today) {
  if (e.length < 7) return false;
  final y = intOf(e.substring(0, 4)), m = intOf(e.substring(5, 7));
  return y < today.year || (y == today.year && m < today.month);
}

/// Returns 'YYYY-MM', '' for no date, or null when closed.
Future<String?> pickMonth(BuildContext context, String current, DateTime today) {
  var year = current.length >= 4 ? intOf(current.substring(0, 4)) : today.year;
  return showDialog<String>(
    context: context,
    barrierLabel: 'إغلاق',
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Dialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('تاريخ النفاذ', style: ts(17, FontWeight.w800, navy)),
            const SizedBox(height: 10),
            Row(textDirection: TextDirection.ltr, children: [
              SizedBox(width: 56, child: ChoiceBox('‹', key: const Key('year-back'), height: 40, onTap: () => set(() => year--))),
              Expanded(child: Center(child: Text('$year', style: ts(18, FontWeight.w800, navy)))),
              SizedBox(width: 56, child: ChoiceBox('›', key: const Key('year-next'), height: 40, onTap: () => set(() => year++))),
            ]),
            const SizedBox(height: 10),
            for (var row = 0; row < 3; row++)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(textDirection: TextDirection.ltr, children: [
                  for (var m = row * 4 + 1; m <= row * 4 + 4; m++)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: ChoiceBox('$m', key: Key('month-$m'), height: 40, on: current == '$year-${'$m'.padLeft(2, '0')}', onTap: () => Navigator.pop(c, '$year-${'$m'.padLeft(2, '0')}')),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: 6),
            SizedBox(width: double.infinity, child: AppButton('بدون تاريخ', color: soft, textColor: navy, onTap: () => Navigator.pop(c, ''))),
          ]),
        ),
      ),
    ),
  );
}

class _MonthButton extends StatelessWidget {
  const _MonthButton(this.value, this.onPicked, {super.key});
  final String value;
  final ValueChanged<String> onPicked;

  @override
  Widget build(BuildContext context) => ChoiceBox(monthLabel(value), height: 48, onTap: () async {
        FocusScope.of(context).unfocus();
        final e = await pickMonth(context, value, AppScope.read(context).today);
        if (e != null) onPicked(e);
      });
}

/// The frame of the entry screens: header (with its progress line), a list, and
/// the save button.
class _Form extends StatelessWidget {
  const _Form({required this.title, required this.p, required this.children, required this.onSave, required this.saving});
  final String title;
  /// The item whose name heads the list; null for a new one.
  final Json? p;
  final List<Widget> children;
  final VoidCallback onSave;
  final bool saving;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    // no leaving while the save is being made: its answer belongs to this screen
    // nothing on the page answers while the save is in flight, the header too
    return AbsorbPointer(absorbing: saving, child: PopScope(
      canPop: !saving,
      child: Scaffold(
      body: Column(children: [
        AppHeader(title: title, icon: 'tile_stock', close: HeaderClose.x),
        Expanded(
          child: ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 20 + MediaQuery.paddingOf(context).bottom), children: [
            if (p != null) Text(s.forms.dispName(p!), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(17, FontWeight.w800, navy)),
            ...children,
            const SizedBox(height: 14),
            AppButton('حفظ', key: const Key('stock-save'), onTap: saving ? null : onSave),
          ]),
        ),
      ]),
      ),
    ));
  }
}

/// Saves and closes the screen; a refusal stays on it. No success popup.
/// Returns true when the screen should load the item again.
Future<bool> _save(BuildContext context, {required int pid, required String type, required Json body, String? shown}) async {
  final s = AppScope.read(context);
  FocusScope.of(context).unfocus();
  try {
    final sent = await s.busy(() => s.saveStock(pid: pid, type: type, body: body, shown: shown));
    if (!context.mounted) return false;
    if (!sent) appToast(context, 'حُفظ على الهاتف وينتظر الإرسال');
    Navigator.pop(context);
    return false;
  } on Refused catch (e) {
    if (!context.mounted) return false;
    await appNotice(context, title: e.title, text: e.message);
    return e is StockRefused && e.reload;
  }
}

Widget _gone() => const Scaffold(body: Column(children: [AppHeader(title: 'المخزون', icon: 'tile_stock')]));

class ReceiveScreen extends StatefulWidget {
  const ReceiveScreen(this.pid, {super.key});
  final int pid;
  @override
  State<ReceiveScreen> createState() => _ReceiveState();
}

class _ReceiveState extends State<ReceiveScreen> {
  final _packs = TextEditingController();
  final _parts = TextEditingController();
  final _price = TextEditingController();
  String _exp = '';
  bool _saving = false;

  @override
  void dispose() {
    _packs.dispose();
    _parts.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final q = wholeNumber(_packs.text) ?? 0, l = wholeNumber(_parts.text) ?? 0, pr = wholeNumber(_price.text) ?? 0;
    if (q < 0 || l < 0 || pr < 0) return appNotice(context, title: 'رقم غير صالح', text: 'اكتب أعداداً صحيحة بلا إشارة ولا كسور.');
    if (q == 0 && l == 0) return appNotice(context, title: 'لم تُكتب كمية', text: 'اكتب الكمية المستلمة.');
    setState(() => _saving = true);
    await _save(context, pid: widget.pid, type: 'receive', body: {
      'receive': {'q': q, 'l': l, 'e': _exp, 'pr': pr}
    });
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.product('${widget.pid}');
    if (p == null) return _gone();
    final add = normCount(p, _positive(_packs.text), _positive(_parts.text));
    final after = rowsTotal(p, [
      {'q': p['qty'], 'l': p['loose']},
      {'q': add.q, 'l': add.l},
    ]);
    void changed() => setState(() {});
    return _Form(title: 'استلام كمية', p: p, onSave: _submit, saving: _saving, children: [
      _note(receiveNote, key: const Key('receive-note')),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _number('عدد العلب', _packs, changed, 'receive-packs')),
        if (hasRetail(p)) ...[const SizedBox(width: 8), Expanded(child: _number('أجزاء (${subTypeOf(p)})', _parts, changed, 'receive-parts'))],
      ]),
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(child: _labelled('تاريخ النفاذ', _MonthButton(_exp, (e) => setState(() => _exp = e), key: const Key('receive-month')))),
        const SizedBox(width: 8),
        Expanded(child: _number('سعر هذه الدفعة (اختياري)', _price, changed, 'receive-price', hint: 'سعر المادة')),
      ]),
      if (pastMonth(_exp, s.today)) _note(oldMonthNote, key: const Key('past-month')),
      _Change(p, after),
    ]);
  }
}

int _positive(String text) {
  final n = wholeNumber(text) ?? 0;
  return n < 0 ? 0 : n;
}

class _Row {
  _Row(String e, int q, int l, num pr)
      : exp = e,
        packs = TextEditingController(text: '$q'),
        parts = TextEditingController(text: '$l'),
        price = TextEditingController(text: pr > 0 ? jsStr(tidy(pr)) : '');
  String exp;
  final TextEditingController packs, parts, price;
  void dispose() {
    packs.dispose();
    parts.dispose();
    price.dispose();
  }
}

class CountScreen extends StatefulWidget {
  const CountScreen(this.pid, {super.key});
  final int pid;
  @override
  State<CountScreen> createState() => _CountState();
}

class _CountState extends State<CountScreen> {
  List<_Row>? _rows;
  String _shown = '';
  bool _saving = false;

  /// The rows as the item is now; also after «changed on the server».
  void _load(Json p) {
    for (final r in _rows ?? const <_Row>[]) {
      r.dispose();
    }
    _rows = [for (final r in formRows(p)) _Row(str(r['e']), intOf(r['q']), intOf(r['l']), num0(r['pr']))];
    if (_rows!.isEmpty) _rows!.add(_Row('', 0, 0, 0));
    _shown = stockMeaning(p);
  }

  @override
  void dispose() {
    for (final r in _rows ?? const <_Row>[]) {
      r.dispose();
    }
    super.dispose();
  }

  List<Json> _values(Json p) => [
        for (final r in _rows!) {'e': r.exp, 'q': _positive(r.packs.text), 'l': hasRetail(p) ? _positive(r.parts.text) : 0, 'pr': _positive(r.price.text)}
      ];

  Future<void> _submit() async {
    final s = AppScope.read(context);
    final p = s.product('${widget.pid}');
    if (p == null) return;
    for (final r in _rows!) {
      if ([r.packs, r.parts, r.price].any((c) => (wholeNumber(c.text) ?? 0) < 0)) return appNotice(context, title: 'رقم غير صالح', text: 'اكتب أعداداً صحيحة بلا إشارة ولا كسور.');
    }
    final rows = _values(p);
    final total = rowsTotal(p, rows);
    FocusScope.of(context).unfocus();
    final ok = await appConfirm(context, title: 'حفظ الرصيد الجديد؟', text: '${s.forms.dispName(p)}\n${changeText(p, total)}', confirm: 'حفظ');
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    final reload = await _save(context, pid: widget.pid, type: 'count', body: {'rows': rows}, shown: _shown);
    if (!mounted) return;
    setState(() {
      _saving = false;
      final now = s.product('${widget.pid}');
      if (reload && now != null) _load(now);
    });
  }

  Future<void> _delete(_Row r) async {
    if (!await appConfirm(context, title: 'حذف الدفعة؟', text: 'تُحذف دفعة «${monthLabel(r.exp)}» من الرصيد عند الحفظ.', confirm: 'حذف')) return;
    if (!mounted) return;
    setState(() => _rows!.remove(r));
    // after the frame that no longer shows its fields
    WidgetsBinding.instance.addPostFrameCallback((_) => r.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.product('${widget.pid}');
    if (p == null) return _gone();
    if (_rows == null) _load(p);
    void changed() => setState(() {});
    final total = rowsTotal(p, _values(p));
    return _Form(title: 'تصحيح الرصيد', p: p, onSave: _submit, saving: _saving, children: [
      _note(countNote, key: const Key('count-note')),
      const SizedBox(height: 4),
      for (final (i, r) in _rows!.indexed)
        Container(
          key: ObjectKey(r),
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: _MonthButton(r.exp, (e) => setState(() => r.exp = e), key: Key('row-month-$i'))),
              const SizedBox(width: 8),
              RoundButton('lu_trash', key: Key('row-delete-$i'), label: 'حذف الدفعة', size: 48, color: danger, onTap: () => _delete(r)),
            ]),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: _number('علب', r.packs, changed, 'row-packs-$i')),
              if (hasRetail(p)) ...[const SizedBox(width: 8), Expanded(child: _number('أجزاء', r.parts, changed, 'row-parts-$i'))],
              const SizedBox(width: 8),
              Expanded(child: _number('سعر الدفعة', r.price, changed, 'row-price-$i', hint: 'سعر المادة')),
            ]),
            if (pastMonth(r.exp, s.today)) _note(oldMonthNote),
          ]),
        ),
      const SizedBox(height: 8),
      AppButton('إضافة دفعة', key: const Key('row-add'), color: soft, textColor: navy, onTap: () => setState(() => _rows!.add(_Row('', 0, 0, 0)))),
      _Change(p, total),
    ]);
  }
}

class EditItemScreen extends StatefulWidget {
  const EditItemScreen(this.pid, {super.key, this.barcode});
  final int pid;

  /// A scanned code to add to this item.
  final String? barcode;
  @override
  State<EditItemScreen> createState() => _EditState();
}

class _EditState extends State<EditItemScreen> {
  final _price = TextEditingController();
  final _part = TextEditingController();
  final _barcode = TextEditingController();
  final _min = TextEditingController();
  String? _shown;
  String _price0 = '', _part0 = '', _min0 = '';
  bool _saving = false, _partTyped = false;

  /// The part price follows the pack price as it is typed, unless it was typed
  /// itself (web retailAutoPrice).
  void _priceTyped(Json p) {
    if (hasRetail(p) && !_partTyped) {
      final price = wholeNumber(_price.text) ?? 0;
      _part.text = _price.text.trim() == _price0 ? _part0 : (price > 0 ? jsStr(subPriceCalc(price, subCountOf(p))) : '');
    }
    setState(() {});
  }

  void _load(Json p) {
    _price.text = _price0 = num0(p['price']) > 0 ? jsStr(p['price']) : '';
    _part.text = _part0 = hasRetail(p) && num0(subPriceOf(p)) > 0 ? jsStr(subPriceOf(p)) : '';
    _min.text = _min0 = p['minQty'] == null ? '' : jsStr(p['minQty']);
    _barcode.clear();
    _partTyped = false;
    _shown = editMeaning(p);
  }

  @override
  void dispose() {
    _price.dispose();
    _part.dispose();
    _barcode.dispose();
    _min.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    final code = await scanCode(context);
    if (code != null && mounted) setState(() => _barcode.text = code);
  }

  Future<void> _submit() async {
    final s = AppScope.read(context);
    final p = s.product('${widget.pid}');
    if (p == null) return;
    final edit = <String, dynamic>{};
    Future<void> bad(String text) => appNotice(context, title: 'رقم غير صالح', text: text);
    if (manualPricing(p)) {
      if (_price.text.trim() != _price0) {
        final v = wholeNumber(_price.text);
        if (v == null || v <= 0) return bad('اكتب سعر البيع عدداً صحيحاً أكبر من صفر.');
        edit['price'] = v;
      }
      if (hasRetail(p) && _partTyped && (_part.text.trim() != _part0 || edit.containsKey('price'))) {
        final v = wholeNumber(_part.text) ?? 0;
        if (v < 0) return bad('اكتب سعر الجزء عدداً صحيحاً.');
        edit['part'] = v;
      }
    }
    if (_min.text.trim() != _min0) {
      final v = wholeNumber(_min.text);
      if (v != null && v < 0) return bad('اكتب حد التنبيه عدداً صحيحاً، أو اتركه فارغاً.');
      edit['minQty'] = v;
    }
    final code = cleanBarcode(_barcode.text);
    if (code.isNotEmpty) edit['barcode'] = code;
    if (edit.isEmpty) return appNotice(context, title: 'لا يوجد تغيير', text: noChange);
    setState(() => _saving = true);
    final reload = await _save(context, pid: widget.pid, type: 'edit', body: {'edit': edit}, shown: _shown);
    if (!mounted) return;
    setState(() {
      _saving = false;
      final now = s.product('${widget.pid}');
      if (reload && now != null) _load(now);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.product('${widget.pid}');
    if (p == null) return _gone();
    if (_shown == null) {
      _load(p);
      _barcode.text = widget.barcode ?? '';
    }
    void changed() => setState(() {});
    final codes = barcodesOf(p);
    return _Form(title: 'السعر والباركود', p: p, onSave: _submit, saving: _saving, children: [
      const SizedBox(height: 12),
      if (manualPricing(p))
        Row(children: [
          Expanded(child: _number('سعر البيع (د.ع)', _price, () => _priceTyped(p), 'edit-price')),
          if (hasRetail(p)) ...[
            const SizedBox(width: 8),
            Expanded(
              child: _number('سعر ${subTypeOf(p)}', _part, () {
                _partTyped = true;
                changed();
              }, 'edit-part'),
            ),
          ],
        ])
      else
        _note('سعر البيع ${fmtNum(p['price'])} د.ع: يُعدَّل من الموقع.', key: const Key('price-locked')),
      const SizedBox(height: 10),
      _number('حد التنبيه (فارغ: الحد العام)', _min, changed, 'edit-min', hint: 'الحد العام'),
      const SizedBox(height: 10),
      _labelled(
        'إضافة باركود',
        Row(children: [
          Expanded(child: AppField(key: const Key('edit-barcode'), controller: _barcode, hint: 'امسح أو اكتب', ltr: true, onChanged: (_) => changed())),
          const SizedBox(width: 8),
          SizedBox(width: 90, child: AppButton('مسح', key: const Key('edit-scan'), onTap: _scan)),
        ]),
      ),
      if (codes.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('المسجَّل: \u2066${codes.join('، ')}\u2069', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.5, FontWeight.w700, textSub)),
        ),
    ]);
  }
}
