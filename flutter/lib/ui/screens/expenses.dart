// «المصروفات», Saad's design for the phone (1/1/2027): the section's tabs at
// the bottom, as «الوارد»; one button for each category, as «السجلات»; inside,
// the year's months in a table like the incoming's. It reads the web's
// pharmacy_expenses; a month is saved, changed or marked deleted through
// expense_store.dart, with or without a connection. A category added here stays on this phone, as the web's
// stays on its device.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/expenses.dart';
import '../../core/js.dart';
import '../app_state.dart';
import '../list_edits.dart';
import '../web/bottom_bar.dart';
import '../web/css.dart';
import '../web/dialogs.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/table.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'purchase_month.dart' show RegLetterhead, regChoose, regGrand, regPickMonth, regSelect, regSheet, regTh;
import 'purchase_return_new.dart' show bidiDir;

const _navy = wNavy, _slate = Color(0xFF475569), _pale = Color(0xFFEEF1F6), _mute = wMute;

const _icons = {
  'إيجار': 'lu_archive',
  'رواتب': 'lu_banknote',
  'كهرباء وماء': 'lu_zap',
  'مولدة': 'lu_refresh_cw',
  'إنترنت': 'lu_link',
  'نقل وتوصيل': 'lu_truck',
  'صيانة': 'lu_settings',
  'مستلزمات': 'lu_package',
  'رسوم نقابة وإجازة': 'lu_file_text',
  'أخرى': 'lu_circle_question_mark',
  exOwn: 'lu_wallet',
};

/// The chevron of a «السجلات» card.
const _chevron = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#000000" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 5l-7 7 7 7"/></svg>';

/// «12/2026» of a record's date.
String _month(Object? iso) {
  final p = str(iso).split('-');
  return p.length > 1 ? '${p[1]}/${p[0]}' : str(iso);
}

enum _Tab { sales, profit, accounts, expenses }

class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key});
  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  static const _tabs = [
    (_Tab.sales, 'ex-t-sales', 'lu_shopping_cart', 'المبيعات'),
    (_Tab.profit, 'ex-t-profit', 'lu_chart_column', 'الأرباح'),
    (_Tab.accounts, 'ex-t-close', 'lu_clipboard_list', 'الحسابات'),
    (_Tab.expenses, 'ex-t-exp', 'lu_wallet', 'المصروفات'),
  ];
  List<Json>? _all;
  bool _failed = false, _opened = false;
  _Tab _tab = _Tab.expenses;
  String? _cat;
  int _year = 0;
  List<String> _added = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_opened) return;
    _opened = true;
    _year = AppScope.read(context).today.year;
    _load();
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    if (s.role?.owner != true) return;
    setState(() => _failed = false);
    try {
      final own = jsonDecode(await s.db.getDevice('ex_cats') ?? '[]');
      if (own is List && mounted) setState(() => _added = [for (final c in own) '$c']);
    } catch (_) {}
    unawaited(s.expenses.send());
    final read = await s.expenses.refresh();
    if (mounted) setState(() => _failed = !read);
  }

  Future<void> _edit(String cat, [Json? record]) async {
    final today = AppScope.read(context).today;
    final month = _year == today.year ? today.month : 12;
    await Navigator.push<void>(context, MaterialPageRoute<void>(builder: (_) => ExpenseForm(cat: cat, record: record, month: '$_year-${'$month'.padLeft(2, '0')}')));
  }

  Future<void> _newCat(List<String> cats) async {
    final v = await webInput(context, title: 'تصنيف جديد', confirm: 'إضافة', number: false, keyPrefix: 'ex-cat-name', check: (t) {
      if (t.trim().isEmpty) return 'اكتب اسم التصنيف';
      if (t.trim().length > 60) return 'الاسم طويل';
      return cats.contains(t.trim()) ? 'هذا التصنيف موجود' : null;
    });
    if (v == null || !mounted) return;
    setState(() => _added = [..._added, v.trim()]);
    await AppScope.read(context).db.setDevice('ex_cats', jsonEncode(_added));
  }

  Widget _yearBox() {
    final now = AppScope.read(context).today.year;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: regSelect('سنة $_year', key: const Key('ex-year'), onTap: () async {
        final v = await regChoose<int>(context, [for (var y = now; y >= now - 5; y--) (y, '$y')], _year, 'ex-year');
        if (v != null && mounted) setState(() => _year = v);
      }),
    );
  }

  Widget _card(String cat, {required bool last}) {
    final y = exYear(_all ?? const <Json>[], cat, _year);
    return Box(
      key: Key('ex-cat-$cat'),
      height: last ? 64 : 63,
      color: Colors.white,
      onTap: () => setState(() => _cat = cat),
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Row(children: [
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: const Color(0xFFEEF2F8), borderRadius: BorderRadius.circular(11)),
          child: WebIc(_icons[cat] ?? 'lu_wallet', size: 24, color: _navy),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(cat, maxLines: 1, overflow: TextOverflow.ellipsis, style: css(14.72, FontWeight.w700, _navy, 17)),
            const SizedBox(height: 2),
            Text(y.list.isEmpty ? 'لا توجد مبالغ' : '${fmtNum(y.total)} د.ع', maxLines: 1, style: css(12, FontWeight.w400, _mute, 16.8)),
          ]),
        ),
        const SizedBox(width: 12),
        SvgPicture.string(_chevron, width: 18, height: 18, colorFilter: const ColorFilter.mode(_mute, BlendMode.srcIn)),
      ]),
    );
  }

  Widget _group(String title, List<String> cats) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
          child: SizedBox(height: 21, child: Text(title, style: css(14, FontWeight.w800, _mute, 21))),
        ),
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFF718096))),
          child: Column(children: [
            for (final (j, cat) in cats.indexed) ...[
              if (j > 0) Container(height: 1, color: const Color(0xFFE5E9F0)),
              _card(cat, last: j == cats.length - 1),
            ],
          ]),
        ),
      ]);

  Widget _status() => Center(
        child: _failed
            ? Column(mainAxisSize: MainAxisSize.min, children: [
                Text('تعذر تحميل المصروفات. تحقق من الاتصال.', textAlign: TextAlign.center, style: css(14, FontWeight.w700, _mute, 22)),
                TextButton(key: const Key('ex-retry'), onPressed: _load, child: Text('إعادة المحاولة', style: css(14, FontWeight.w800, _navy, 22))),
              ])
            : Text('جاري التحميل', style: css(14, FontWeight.w700, _mute, 22)),
      );

  /// The categories, each a button.
  Widget _categories() {
    final cats = [...exCats(_all!)];
    cats.addAll(_added.where((c) => !cats.contains(c)));
    final t = exYearTotals(_all!, _year);
    return ListView(
      key: const Key('ex-list'),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 20),
      children: [
        _yearBox(),
        const SizedBox(height: 10),
        Container(
          key: const Key('ex-sum'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: _navy, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('مجموع مصاريف $_year', textAlign: TextAlign.center, style: css(12.8, FontWeight.w700, wTitle, 20)),
            Text('${fmtNum(t.total)} د.ع', textAlign: TextAlign.center, style: css(24, FontWeight.w800, Colors.white, 37)),
          ]),
        ),
        const SizedBox(height: 14),
        _group('مصاريف التشغيل', [for (final c in cats) if (c != exOwn) c]),
        const SizedBox(height: 14),
        // not an expense: shown apart, out of the total
        _group('السحوبات الشخصية (خارج المصاريف)', const [exOwn]),
        const SizedBox(height: 14),
        Box(key: const Key('ex-cat-new'), height: 44, radius: 12, color: Colors.white, border: const Color(0xFFCBD5E1), onTap: () => _newCat(cats), child: Text('+ تصنيف جديد', style: css(13.12, FontWeight.w800, _navy, 20))),
      ],
    );
  }

  /// One category: the year's months in the incoming's sheet.
  Widget _category(String cat) {
    final y = exYear(_all!, cat, _year);
    WCell td(String t, {bool foot = false, bool nowrap = true}) => WCell(t,
        bg: foot ? const Color(0xFFEEF2F8) : null,
        weight: foot ? FontWeight.w900 : FontWeight.w400,
        nowrap: nowrap,
        pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 7));
    return ListView(
      key: const Key('ex-cat-page'),
      padding: const EdgeInsets.fromLTRB(10, 12, 10, 20),
      children: [
        _yearBox(),
        const SizedBox(height: 10),
        Box(key: const Key('ex-new'), height: 48, radius: 12, color: const Color(0xFF0F766E), onTap: () => _edit(cat), child: Text('+ إضافة شهر', style: css(14, FontWeight.w800, Colors.white, 21))),
        const SizedBox(height: 10),
        regSheet(key: const Key('ex-sheet'), [
          RegLetterhead(title: cat, sub: 'سنة $_year'),
          const SizedBox(height: 6),
          WebTable(key: const Key('ex-table'), [
            WRow([regTh('الشهر'), regTh('المبلغ'), regTh('الملاحظة')]),
            for (final e in y.list)
              WRow([
                WCell(_month(e['date']), nowrap: true, pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), onTap: () => _edit(cat, e)),
                WCell(fmtNum(floatOf(e['amount'])), nowrap: true, pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), onTap: () => _edit(cat, e)),
                WCell(str(e['note']), pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 7), onTap: () => _edit(cat, e)),
              ], key: Key('ex-row-${e['id']}')),
            if (y.list.isEmpty) WRow([const WCell('لا توجد مبالغ في هذه السنة.', span: 3, color: _mute)]),
            WRow([td('المجموع', foot: true), td(fmtNum(y.total), foot: true), td('', foot: true)], key: const Key('ex-foot')),
          ]),
          if (y.total > 0) regGrand('مجموع $cat', y.total),
        ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final owner = s.role?.owner == true;
    _all = s.expenses.records;
    // what waits is sent again by itself; this says so
    final unsent = s.expenses.unsent;
    final wait = unsent == 0 ? '' : (s.expenses.refused ? 'رفض الخادم الرفع، والمبالغ محفوظة على التلفون ($unsent)' : 'محفوظ على التلفون وبانتظار الرفع: $unsent');
    final cat = _tab == _Tab.expenses ? _cat : null;
    final Widget body = !owner
        ? const SizedBox()
        : _tab != _Tab.expenses
            ? Center(child: Text('«${_tabs.firstWhere((t) => t.$1 == _tab).$4}» لم تُبنَ بعد في التطبيق الجديد.', style: css(14, FontWeight.w700, _mute, 22)))
            : _all == null
                ? _status()
                : cat == null
                    ? _categories()
                    : _category(cat);
    return PopScope(
      canPop: cat == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) setState(() => _cat = null);
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFF2F4F8),
        bottomNavigationBar: BottomTabBar<_Tab>(tabs: _tabs, on: _tab, onTap: (v) => setState(() {
          _tab = v;
          _cat = null;
        })),
        body: Column(children: [
          AppHeader(title: cat ?? 'المصروفات والأرباح', icon: 'tile_exp'),
          if (wait.isNotEmpty && _tab == _Tab.expenses)
            Container(
              key: const Key('ex-unsent'),
              color: const Color(0xFFFFEDD5),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Text(wait, textAlign: TextAlign.center, style: css(12.8, FontWeight.w800, const Color(0xFFC2410C), 20)),
            ),
          Expanded(child: body),
        ]),
      ),
    );
  }
}

/// A month's amount of one category: a new one, or one shown.
class ExpenseForm extends StatefulWidget {
  const ExpenseForm({super.key, required this.cat, required this.record, required this.month});
  final String cat;
  final Json? record;

  /// «2026-12»: the month offered for a new one.
  final String month;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  late String _m = widget.record == null ? widget.month : str(widget.record!['date']).padRight(7).substring(0, 7);
  late final _amount = TextEditingController(text: widget.record == null ? '' : '${widget.record!['amount']}');
  late final _note = TextEditingController(text: str(widget.record?['note']));
  /// A new record keeps its id: sent twice after a lost answer, it is written once.
  late final String _id = widget.record == null ? _newId() : str(widget.record!['id']);
  bool _busy = false;

  String _newId() {
    final r = Random();
    return 'ex${AppScope.read(context).clock().millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 4; i++) r.nextInt(36).toRadixString(36)].join()}';
  }

  Future<void> _send(Json fields) async {
    final s = AppScope.read(context);
    final now = s.clock().toUtc().toIso8601String();
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await s.expenses.put({'id': _id, ...fields, 'upd': now, '_u': now});
      if (mounted) Navigator.pop(context);
    } on StateError {
      if (mounted) await webAlert(context, 'الكتابة متوقفة', text: 'مفتاح الكتابة مطفأ في الإعدادات.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final amount = double.tryParse(_amount.text.replaceAll(RegExp(r'[,،\s]'), '')) ?? 0;
    if (!(amount > 0)) return webAlert(context, 'أدخل مبلغاً صحيحاً');
    final old = widget.record;
    // the day of a record is kept while its month is
    final date = old != null && str(old['date']).startsWith(_m) ? str(old['date']) : '$_m-01';
    final note = _note.text.trim();
    final s = AppScope.read(context);
    await _send({
      'date': date,
      'amount': amount == amount.roundToDouble() ? amount.toInt() : amount,
      'note': note,
      if (old == null) ...{'cat': widget.cat, 'type': '', 'by': s.actorEmail, 'ts': s.clock().toUtc().toIso8601String()},
    });
  }

  Future<void> _delete() async {
    final v = await webSheet(context, kind: SheetKind.danger, title: 'حذف المبلغ؟', text: '${widget.cat} — ${fmtNum(floatOf(widget.record!['amount']))} د.ع\nلا يمكن التراجع عن الحذف.', confirm: 'نعم، احذف', cancel: 'إلغاء');
    if (v == 'ok' && mounted) await _send({'del': true});
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Widget _labelled(String t, Widget field) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 23.4, child: Text(t, style: css(12.8, FontWeight.w700, _slate, 23.4))),
        const SizedBox(height: 4),
        field,
      ]);

  Widget _box(String key, String value, VoidCallback? onTap, {String icon = 'lu_chevron_down'}) => Box(
        key: Key(key),
        height: 46,
        radius: 12,
        color: Colors.white,
        border: wSoftLine,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          Expanded(child: Text(value, maxLines: 1, softWrap: false, style: css(16, FontWeight.w400, _navy, 24))),
          if (onTap != null) WebIc(icon, size: 16, color: Colors.black),
        ]),
      );

  Widget _input(TextEditingController c, String key, {bool number = false}) => SizedBox(
        height: 46,
        child: TextField(
          key: Key(key),
          controller: c,
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          textDirection: number ? TextDirection.ltr : bidiDir(c.text),
          textAlign: number ? TextAlign.right : TextAlign.start,
          style: css(16, FontWeight.w400, _navy, 24),
          onChanged: number ? null : (_) => setState(() {}),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            filled: true,
            fillColor: Colors.white,
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: wSoftLine)),
            focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _navy)),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final cur = widget.record;
    Widget action(String label, Color bg, Color ink, VoidCallback onTap, String key) =>
        Expanded(child: Box(key: Key(key), height: 48, color: bg, radius: 12, onTap: onTap, child: Text(label, style: css(13.12, FontWeight.w800, ink, 19.68))));
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(children: [
        WebPageHeader(title: cur == null ? 'إضافة شهر' : 'تعديل المبلغ', titleTop: 57.5, actions: headerTools(context), onClose: () => Navigator.pop(context)),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _labelled('التصنيف', _box('ex-f-cat', widget.cat, null)),
              const SizedBox(height: 12),
              _labelled('الشهر', _box('ex-f-month', _month('$_m-01'), () async {
                final v = await regPickMonth(context, _m);
                if (v != null && v.isNotEmpty && mounted) setState(() => _m = v);
              }, icon: 'lu_calendar_days')),
              const SizedBox(height: 12),
              _labelled('المبلغ (د.ع)', _input(_amount, 'ex-f-amount', number: true)),
              const SizedBox(height: 12),
              _labelled('ملاحظة (اختياري)', _input(_note, 'ex-f-note')),
            ]),
          ),
        ),
        Container(
          decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: wLine))),
          padding: EdgeInsets.fromLTRB(14, 11, 14, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(children: [
            action('حفظ', wPop, Colors.white, _save, 'ex-f-save'),
            const SizedBox(width: 8),
            if (cur != null) ...[action('حذف', _pale, wSec, _delete, 'ex-f-delete'), const SizedBox(width: 8)],
            action('إلغاء', _pale, wSec, () => Navigator.pop(context), 'ex-f-cancel'),
          ]),
        ),
      ]),
    );
  }
}
