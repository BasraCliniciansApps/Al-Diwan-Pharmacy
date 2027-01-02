// «＋ تسجيل مردود»: a copy of the web's #lgRet sheet (ledger.js lgOpenReturn,
// lgrFillLists, lgrLoadListLines, lgrAutoMode, lgrHint, lgrRender, lgrBonTog,
// lgrSearchInput, lgrAddProd, lgrSave_).
import '../web/date_pick.dart';
import 'package:flutter/material.dart';

import '../../core/js.dart';
import '../../core/ledger.dart';
import '../../core/list_stock.dart' show RetLine;
import '../../core/purchases.dart';
import '../../core/stock.dart' show stockLabel;
import '../app_state.dart';
import '../list_edits.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/overlays.dart';
import '../web/switch.dart';
import 'purchase_entry.dart' show DottedLine, pickRow;
import 'purchase_log.dart' show dmy;
import 'purchase_month.dart' show regChoose;

const _ink = Color(0xFF0F172A), _navy = Color(0xFF0F1C38), _field = Color(0xFF718096), _label = Color(0xFF475569), _mute = Color(0xFF5B6B82);

/// Opens the sheet; true when a return was saved.
/// lgOpenReturn(opts): [listId] its lines; [supplier]; [pid] one item from
/// the stock (the item's «↩️ إرجاع لمذخر»); [pre] ptOpenReturnFor's counts
/// marked «مردود» while the list was typed.
Future<bool> showReturnNew(BuildContext context, {String listId = '', String supplier = '', int pid = 0, Map<int, int> pre = const {}}) async {
  final saved = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x66000000),
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (c, _, _) => _ReturnNew(listId: listId, supplier: supplier, pid: pid, pre: pre),
  );
  return saved == true;
}

/// bidi.js dirOf: the first Latin or Arabic letter decides; none: right to left.
TextDirection bidiDir(String v) {
  final m = RegExp(r'[A-Za-z\u0600-\u06FF]').firstMatch(v);
  return m != null && RegExp(r'[A-Za-z]').hasMatch(m[0]!) ? TextDirection.ltr : TextDirection.rtl;
}

class _Line {
  _Line({required this.pid, required this.name, required this.cost, required this.max, this.bmax = 0, required this.fromList, this.qty = 0});
  final int pid;
  final String name;
  int qty, bq = 0;
  double cost;
  final int max, bmax;
  final bool fromList;
  bool bon = false;
  late final qtyText = TextEditingController(text: qty > 0 ? '$qty' : '');
  late final costText = TextEditingController(text: cost > 0 ? jsStr(tidy(cost)) : '');
  late final bqText = TextEditingController();
}

class _ReturnNew extends StatefulWidget {
  const _ReturnNew({required this.listId, required this.supplier, this.pid = 0, this.pre = const {}});
  final String listId, supplier;
  final int pid;
  final Map<int, int> pre;
  @override
  State<_ReturnNew> createState() => _ReturnNewState();
}

class _ReturnNewState extends State<_ReturnNew> {
  late final AppState _s = AppScope.read(context);
  late final String _evId = _s.newLgId();
  final _sup = TextEditingController(), _amount = TextEditingController(), _note = TextEditingController(), _cn = TextEditingController(), _search = TextEditingController();
  late String _date = _iso(_s.today), _listId = '', _reason = lgReasons.first, _mode = 'net', _cnDate = '';
  bool _modeAuto = true, _deduct = true, _stmt = false, _busy = false;
  final _supFocus = FocusNode();
  List<_Line> _lines = [];
  String _refMonth = '';
  bool _closed = false;

  static String _iso(DateTime d) => '${d.year}-${lgPad(d.month)}-${lgPad(d.day)}';

  PurData? get _d => _s.purchases.data;

  @override
  void initState() {
    super.initState();
    final r = widget.listId.isEmpty ? null : _d?.list(widget.listId);
    _sup.text = r != null ? str(r['supplier']) : widget.supplier;
    _listId = r != null ? widget.listId : '';
    if (r != null) _loadListLines(r);
    if (widget.pid > 0) {
      final p = _s.product('${widget.pid}');
      if (p != null) _lines.add(_Line(pid: widget.pid, name: str(p['name']), qty: 1, cost: floatOf(p['costPrice']), max: intOf(p['qty']), fromList: false));
    }
    // ptOpenReturnFor: the counts marked «مردود», no more than is left to return
    for (final l in _lines) {
      final q = widget.pre[l.pid];
      if (q != null) {
        l.qty = q < l.max ? q : l.max;
        l.qtyText.text = l.qty > 0 ? '${l.qty}' : '';
      }
    }
    _autoMode();
  }

  @override
  void dispose() {
    for (final c in [_sup, _amount, _note, _cn, _search, for (final l in _lines) ...[l.qtyText, l.costText, l.bqText]]) {
      c.dispose();
    }
    _supFocus.dispose();
    super.dispose();
  }

  /// lgrFillLists: the supplier's live lists, the newest first.
  List<Json> _lists() {
    final d = _d, k = puKey(_sup.text.trim());
    if (d == null || k.isEmpty) return const [];
    return stableSorted([for (final r in d.purchases) if (!truthy(r['cancelled']) && !puIsBonusOnly(r) && puKey(r['supplier']) == k) r], (a, b) => str(b['date']).compareTo(str(a['date'])));
  }

  int _returned(String listId, int pid, String f) =>
      (_d?.returns ?? const <Json>[]).where((e) => e['listId'] == listId).expand((e) => e['items'] is List ? e['items'] as List : const []).whereType<Map>().where((l) => intOf(l['pid']) == pid).fold(0, (s, l) => s + puNum(l[f]).toInt());

  /// lgrLoadListLines.
  void _loadListLines(Json r) {
    final id = jsStr(r['id']);
    _lines = [
      for (final l in puLines(r))
        _Line(
          pid: intOf(l['pid']),
          name: str(l['name']),
          cost: puNum(l['cost']).toDouble(),
          max: (puNum(l['qty']) - _returned(id, intOf(l['pid']), 'qty')).clamp(0, 1 << 30).toInt(),
          bmax: (puNum(l['bonus']) - _returned(id, intOf(l['pid']), 'bq')).clamp(0, 1 << 30).toInt(),
          fromList: true,
        ),
      ..._lines.where((l) => !l.fromList),
    ];
  }

  /// lgrAutoMode / lgrHint.
  void _autoMode() {
    final r = _listId.isEmpty ? null : _d?.list(_listId);
    _refMonth = r != null ? puMonthOf(r) : lgMonthOfDate(_date);
    _closed = _d?.closed.contains(_refMonth) ?? false;
    if (_modeAuto) _mode = _closed ? 'unrec' : 'net';
  }

  String get _hint => _closed
      ? 'شهر ${lgMonthLabel(_refMonth)} مُغلق، لذلك يُسجَّل تلقائياً «غير مقطوع» ولا يغيّر الكشف المُرسل.'
      : _mode == 'unrec'
          ? 'سيُسجَّل في «غير المقطوع» ولن يُخصم من أي كشف.'
          : 'سيُطرح من كشف شهر ${lgMonthLabel(_refMonth.isNotEmpty ? _refMonth : '${_s.today.year}-${lgPad(_s.today.month)}')}.';

  double get _auto => _lines.where((l) => l.qty > 0).fold(0.0, (s, l) => s + l.qty * l.cost);

  // ---- fields as the sheet draws them (.lg-grid label) ----

  Widget _labelled(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 18.2, child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(12.16, FontWeight.w800, _label, 18.2))),
        const SizedBox(height: 4),
        field,
      ]);

  InputDecoration _deco(String hint, {double size = 14.72}) => InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: css(size, FontWeight.w400, const Color(0xFF757575), size * 1.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        filled: true,
        fillColor: Colors.white,
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _field)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
      );

  /// [bidi]: bidi.js, what is typed in English reads from the left.
  Widget _input(TextEditingController c, String key, {String hint = '', bool number = false, bool ltr = false, bool bidi = false, double size = 14.72, ValueChanged<String>? onChanged}) => SizedBox(
        height: 48,
        child: TextField(
          key: Key(key),
          controller: c,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          textDirection: ltr ? TextDirection.ltr : (bidi ? bidiDir(c.text) : null),
          style: css(size, FontWeight.w400, size == 16 ? Colors.black : _navy, size * 1.5),
          decoration: _deco(hint, size: size),
          onChanged: onChanged,
        ),
      );

  Widget _select(String value, String key, VoidCallback onTap) => Box(
        key: Key(key),
        height: 48,
        radius: 12,
        color: Colors.white,
        border: _field,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.clip, softWrap: false, style: css(14.72, FontWeight.w400, _navy, 22))),
          const WebIc('lu_chevron_down', size: 16, color: Colors.black),
        ]),
      );

  Widget _dateBox(String iso, String key, ValueChanged<String> onPicked) => Box(
        key: Key(key),
        height: 48,
        radius: 12,
        color: Colors.white,
        border: _field,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        onTap: () async {
          final v = await regPickDate(context, initial: DateTime.tryParse(iso) ?? _s.today, first: DateTime(2000), last: DateTime(2100));
          if (v != null) onPicked(_iso(v));
        },
        child: Row(textDirection: TextDirection.ltr, children: [
          Text(iso.length == 10 ? '${iso.substring(5, 7)}/${iso.substring(8)}/${iso.substring(0, 4)}' : 'mm/dd/yyyy', textDirection: TextDirection.ltr, style: css(14.72, FontWeight.w400, _navy, 22)),
          const Spacer(),
          const WebIc('lu_calendar_days', size: 16, color: Colors.black),
        ]),
      );

  Widget _pair(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.end, children: [Expanded(child: a), const SizedBox(width: 8), Expanded(child: b)]);

  /// .pu-chk with its switch.
  Widget _check(String label, bool on, String key, VoidCallback onTap, {String? icon}) => GestureDetector(
        key: Key(key),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          height: 44,
          child: Row(children: [
            WebSwitch(on: on, onTap: onTap),
            const SizedBox(width: 8),
            // the web's "✓ استلمتُ الكشف": the mark leads the words
            if (icon != null) ...[WebIc(icon, size: 15.7, color: const Color(0xFF334155)), const SizedBox(width: 4.2)],
            Flexible(child: Text(label, style: css(13.12, FontWeight.w700, const Color(0xFF334155), 19.7))),
          ]),
        ),
      );

  /// lgrSupChanged: another supplier, no list.
  void _supChanged() => setState(() {
        _listId = '';
        _lines = _lines.where((l) => !l.fromList).toList();
        _autoMode();
      });

  /// <input list="puSupList">: the open suppliers' names as one types.
  Widget _supplier() {
    final d = _d;
    final shut = {for (final r in d?.suppliers ?? const <Json>[]) if (truthy(r['closed'])) puKey(r['name'])};
    final names = d == null ? const <String>[] : [for (final n in supplierNames(d)) if (!shut.contains(puKey(n))) n];
    return RawAutocomplete<String>(
      textEditingController: _sup,
      focusNode: _supFocus,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        return q.isEmpty ? const Iterable<String>.empty() : names.where((n) => n.toLowerCase().contains(q) && n.toLowerCase() != q).take(8);
      },
      onSelected: (_) => _supChanged(),
      fieldViewBuilder: (c, controller, focus, submit) => SizedBox(
        height: 48,
        child: TextField(
          key: const Key('rn-sup'),
          scrollPadding: const EdgeInsets.only(bottom: 280),
          controller: controller,
          textDirection: bidiDir(controller.text),
          focusNode: focus,
          style: css(14.72, FontWeight.w400, _navy, 22.08),
          decoration: _deco('اسم المذخر'),
          onChanged: (_) => _supChanged(),
        ),
      ),
      optionsViewBuilder: (c, select, options) => Align(
        alignment: AlignmentDirectional.topStart,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(12),
          color: Colors.white,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220, maxWidth: 260),
            child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
              for (final o in options)
                InkWell(key: Key('rn-sup-$o'), onTap: () => select(o), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: Text(o, style: css(15, FontWeight.w400, _ink)))),
            ]),
          ),
        ),
      ),
    );
  }

  /// One .lg-line.
  Widget _line(int i) {
    final l = _lines[i];
    final small = css(12, FontWeight.w400, _mute, 18);
    final num = css(16, FontWeight.w400, Colors.black, 24);
    InputDecoration deco(String hint) => _deco(hint, size: 16).copyWith(contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12));
    return Container(
      key: Key('rn-line-$i'),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE5EAF2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(l.name, textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(13.6, FontWeight.w700, _ink, 20.4)),
              Text(l.fromList ? 'المتاح للإرجاع من القائمة: ${fmtNum(l.max)}' : 'من المخزن', style: small),
            ]),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 70,
            height: 48,
            child: TextField(key: Key('rn-qty-$i'), controller: l.qtyText, keyboardType: TextInputType.number, style: num, decoration: deco('العدد'), onChanged: (v) => setState(() => l.qty = int.tryParse(v.trim()) ?? 0)),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 90,
            height: 48,
            child: TextField(key: Key('rn-cost-$i'), controller: l.costText, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: num, decoration: deco('السعر'), onChanged: (v) => setState(() => l.cost = double.tryParse(v.trim()) ?? 0)),
          ),
          // the grid's fourth column (auto) keeps its gap even when empty
          const SizedBox(width: 6),
          if (!l.fromList) ...[
            Box(key: Key('rn-x-$i'), width: 30, height: 30, radius: 15, color: wRedSoft, onTap: () => setState(() => _lines.removeAt(i)), child: const WebIc('lu_x', size: 14, color: wRed)),
          ],
        ]),
        if (l.bmax > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            // border-top: 1px dashed #e2e8f0
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const DottedLine(color: Color(0xFFE2E8F0)),
              const SizedBox(height: 6),
              Row(children: [
              Expanded(child: _check('إرجاع البونص أيضاً (المتاح ${fmtNum(l.bmax)})', l.bon, 'rn-bon-$i', () => _bonTog(i, !l.bon))),
              // the grid keeps its 110 px column (and the gap) while the count is hidden
              const SizedBox(width: 6),
              if (!l.bon) const SizedBox(width: 110),
              if (l.bon)
                SizedBox(
                  width: 110,
                  height: 48,
                  child: TextField(
                    key: Key('rn-bq-$i'),
                    controller: l.bqText,
                    keyboardType: TextInputType.number,
                    style: num,
                    decoration: deco('كمية البونص'),
                    onChanged: (v) => l.bq = (int.tryParse(v.trim()) ?? 0).clamp(0, l.bmax),
                  ),
                ),
              ]),
            ]),
          ),
      ]),
    );
  }

  /// lgrBonTog: all the bonus left, by default.
  void _bonTog(int i, bool on) => setState(() {
        final l = _lines[i];
        l.bon = on;
        l.bq = on ? l.bmax : 0;
        l.bqText.text = on ? '${l.bmax}' : '';
      });

  /// lgrAddProd: one more of an item already there, else a line from the stock.
  void _addProd(Json p) => setState(() {
        final id = intOf(p['id']);
        final ex = _lines.where((l) => l.pid == id).firstOrNull;
        if (ex != null) {
          ex.qty += 1;
          ex.qtyText.text = '${ex.qty}';
        } else {
          _lines.add(_Line(pid: id, name: str(p['name']), cost: floatOf(p['costPrice']).toDouble(), max: intOf(p['qty']), fromList: false, qty: 1));
        }
        _search.clear();
      });

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final lists = _lists();
    final list = _listId.isEmpty ? null : _d?.list(_listId);
    final q = _search.text.trim();
    final found = q.isEmpty ? const <Json>[] : s.search(q, archived: true).take(6).toList();
    final auto = _auto;
    final top = MediaQuery.paddingOf(context).top;
    return Padding(
      // .lg-card: max-height 94vh, laid at the bottom: 6% of the screen stays above it
      padding: EdgeInsets.only(top: top + (MediaQuery.sizeOf(context).height - top) * .06),
      child: Material(
        key: const Key('rn-sheet'),
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        child: Column(children: [
          SizedBox(
            height: 63,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 17.3, end: 16),
              child: Row(children: [
                // the web's <b> holds the icon then " إرجاع…": the icon sits on the line's top
                Transform.translate(offset: const Offset(0, -3.1), child: const WebIc('lu_undo_2', size: 19.2, color: _ink)),
                const SizedBox(width: 3.2),
                Expanded(child: Text('إرجاع إلى المذخر', style: css(16, FontWeight.w700, _ink, 25.4))),
                Box(key: const Key('rn-close'), width: 34, height: 34, radius: 17, color: const Color(0xFFF1F5F9), onTap: () => Navigator.pop(context, false), child: const WebIc('lu_x', size: 18, color: Colors.black)),
              ]),
            ),
          ),
          Expanded(
            child: ListView(key: const Key('rn-body'), padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), children: [
              _pair(
                _labelled('المذخر', _supplier()),
                _labelled('تاريخ الإرجاع', _dateBox(_date, 'rn-date', (v) => setState(() {
                      _date = v;
                      _autoMode();
                    }))),
              ),
              const SizedBox(height: 8),
              _labelled(
                'قائمة الشراء',
                _select(list == null ? 'بدون قائمة — مردود عام للمذخر' : '${str(list['no'])} — ${dmy(list['date'])} — ${fmtNum(puTotalOf(list))}', 'rn-list', () async {
                  final v = await regChoose(context, [('', 'بدون قائمة — مردود عام للمذخر'), for (final r in lists) (jsStr(r['id']), '${str(r['no'])} — ${dmy(r['date'])} — ${fmtNum(puTotalOf(r))}')], _listId, 'rn-list');
                  if (v == null) return;
                  setState(() {
                    _listId = v;
                    final r = v.isEmpty ? null : _d?.list(v);
                    if (r != null) {
                      _loadListLines(r);
                    } else {
                      _lines = _lines.where((l) => !l.fromList).toList();
                    }
                    _autoMode();
                  });
                }),
              ),
              const SizedBox(height: 10),
              if (_lines.isEmpty)
                Padding(padding: const EdgeInsets.all(30), child: Text('اختر قائمة شراء لإظهار موادها، أو ابحث عن مادة لإضافتها.', textAlign: TextAlign.center, style: css(16, FontWeight.w700, _mute, 24)))
              else
                for (var i = 0; i < _lines.length; i++) ...[if (i > 0) const SizedBox(height: 8), _line(i)],
              const SizedBox(height: 10),
              _input(_search, 'rn-search', hint: 'أضف مادة أخرى من المخزن...', size: 14.4, bidi: true, onChanged: (_) => setState(() {})),
              if (q.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 0),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFCBD5E1))),
                  clipBehavior: Clip.antiAlias,
                  child: found.isEmpty
                      ? Padding(padding: const EdgeInsets.all(14), child: Text('لا توجد نتائج', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 21)))
                      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (final p in found) pickRow(s, p, 'rn-found-${p['id']}', 'بالمخزن ${stockLabel(p)}${floatOf(p['costPrice']) > 0 ? ' · شراء ${fmtNum(p['costPrice'])}' : ''}', () => _addProd(p)),
                        ]),
                ),
              const SizedBox(height: 10),
              _pair(
                _labelled('السبب', _select(_reason, 'rn-reason', () async {
                  final v = await regChoose(context, [for (final r in lgReasons) (r, r)], _reason, 'rn-reason');
                  if (v != null) setState(() => _reason = v);
                })),
                _labelled('المبلغ الكلي (د.ع)', _input(_amount, 'rn-amount', hint: auto > 0 ? jsStr(tidy(auto)) : '0', number: true)),
              ),
              const SizedBox(height: 8),
              _labelled('ملاحظات', _input(_note, 'rn-note')),
              const SizedBox(height: 8),
              _pair(
                _labelled('رقم فاتورة المردود (إن وُجدت)', _input(_cn, 'rn-cn', ltr: true)),
                _labelled('تاريخها', _dateBox(_cnDate, 'rn-cn-date', (v) => setState(() => _cnDate = v))),
              ),
              const SizedBox(height: 8),
              _labelled(
                'طريقة الاحتساب',
                _select(_mode == 'unrec' ? 'مردود غير مقطوع (يتراكم)' : 'يُخصم من كشف شهر القائمة', 'rn-mode', () async {
                  final v = await regChoose(context, const [('net', 'يُخصم من كشف شهر القائمة'), ('unrec', 'مردود غير مقطوع (يتراكم)')], _mode, 'rn-mode');
                  if (v != null) {
                    setState(() {
                      _modeAuto = false;
                      _mode = v;
                    });
                  }
                }),
              ),
              const SizedBox(height: 10),
              Container(
                key: const Key('rn-hint'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
                child: Text.rich(
                  TextSpan(children: [
                    if (_closed) const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 4), child: WebIc('lu_lock', size: 14.4, color: Color(0xFF1E3A8A)))),
                    TextSpan(text: _hint),
                  ]),
                  style: css(12.8, FontWeight.w400, const Color(0xFF1E3A8A), 21.8),
                ),
              ),
              const SizedBox(height: 10),
              _check('إنقاص الكميات من المخزن', _deduct, 'rn-deduct', () => setState(() => _deduct = !_deduct)),
              const SizedBox(height: 10),
              _check('استلمتُ الكشف', _stmt, 'rn-stmt', () => setState(() => _stmt = !_stmt), icon: 'lu_check'),
            ]),
          ),
          Container(
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFE5EAF0)))),
            padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.paddingOf(context).bottom),
            child: Row(children: [
              Text.rich(TextSpan(children: [const TextSpan(text: 'مجموع المواد: '), TextSpan(text: fmtNum(auto), style: const TextStyle(fontWeight: FontWeight.w700))]), style: css(16, FontWeight.w400, _ink, 24)),
              const Spacer(),
              Box(
                key: const Key('rn-save'),
                height: 48,
                radius: 12,
                color: const Color(0xFFF9A825),
                border: const Color(0xFFF9A825),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                onTap: _save,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const WebIc('lu_save', size: 16.3, color: _navy),
                  const SizedBox(width: 6),
                  Text('حفظ المردود', style: css(13.6, FontWeight.w800, _navy, 20.4)),
                ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Future<void> _warn(String t) => webAlert(context, t);

  /// lgrSave_.
  Future<void> _save() async {
    if (_busy) return;
    _busy = true;
    try {
      final sup = _sup.text.trim(), date = _date.isEmpty ? _iso(_s.today) : _date;
      final lines = _lines.where((l) => l.qty > 0 || (l.bon && l.bq > 0)).toList();
      for (final l in lines) {
        if (!l.bon) l.bq = 0;
      }
      final hasBq = lines.any((l) => l.bq > 0);
      final typed = double.tryParse(_amount.text.trim()) ?? 0;
      final amt = typed > 0 ? typed : _auto;
      if (sup.isEmpty) return await _warn('اكتب اسم المذخر');
      if (!(amt > 0) && !hasBq) return await _warn('أدخل مواداً بأسعارها أو اكتب المبلغ الكلي');
      final list = _listId.isEmpty ? null : _d?.list(_listId);
      if (list != null) {
        final over = lines.where((l) => l.fromList && l.qty > l.max).firstOrNull;
        if (over != null) return await _warn('الكمية أكبر من المتاح للإرجاع في «${over.name}»');
        final ob = lines.where((l) => l.bq > l.bmax).firstOrNull;
        if (ob != null) return await _warn('كمية البونص أكبر من المتاح في «${ob.name}»');
      }
      final deduct = _deduct && lines.isNotEmpty;
      if (deduct) {
        final why = _s.listEditBlocked;
        if (why != null) return await _warn(why);
        final setup = _s.engine.setupMode;
        final short = [
          for (final l in lines)
            if (_s.product('${l.pid}') case final p? when !(setup && p['counted'] != true) && l.qty + l.bq > intOf(p['qty'])) l.name
        ];
        if (short.isNotEmpty) {
          final ok = await webSheet(context, kind: SheetKind.question, title: 'الكمية أكبر من الموجود في المخزن', text: '${short.join('، ')} — سيصبح رصيدها صفراً. متابعة؟', confirm: 'متابعة', cancel: 'رجوع');
          if (ok != 'ok' || !mounted) return;
        }
      }
      final cn = _cn.text.trim();
      final ev = <String, dynamic>{
        'id': _evId, 'kind': 'ret', 'date': date, 'supplier': sup, 'listId': list != null ? jsStr(list['id']) : '', 'listNo': list != null ? str(list['no']) : '',
        'items': [for (final l in lines) {'pid': l.pid, 'name': l.name, 'qty': l.qty, 'cost': tidy(l.cost), 'bq': l.bq}],
        'amount': tidy(amt), 'reason': _reason, 'note': _note.text.trim(), 'mode': _mode, 'cnNo': cn, 'cnDate': cn.isNotEmpty ? (_cnDate.isNotEmpty ? _cnDate : date) : '',
        'stmt': _stmt, 'stockOut': deduct, 'deductMonth': '', 'createdTs': _s.ledgerNow,
      };
      final retLines = <RetLine>[for (final l in lines) (pid: l.pid, name: l.name, qty: l.qty, cost: l.cost, bq: l.bq)];
      final why = await _s.busy(() => _s.retCreate(ev, retLines, deduct: deduct));
      if (!mounted) return;
      if (why != null) return await _warn(why);
      webToast(context, 'سُجّل المردود${_mode == 'unrec' ? ' (غير مقطوع)' : ''}', kind: SheetKind.info, ms: 2200);
      Navigator.pop(context, true);
    } finally {
      _busy = false;
    }
  }
}
