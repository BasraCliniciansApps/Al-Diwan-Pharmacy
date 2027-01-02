// «لقطات المخزن» (the manager's): the stock's value kept by date, and one page
// of differences between a count list and the system (web count.js cnSnapRender,
// cnSnapTake, cnDiffRender, cnVarRender).
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/count_list.dart';
import '../../core/count_report.dart';
import '../../core/js.dart';
import '../../data/count_lists.dart';
import '../app_state.dart';
import '../selling.dart';
import '../stock_changes.dart';
import '../web/css.dart';
import '../web/date_pick.dart';
import '../web/dialogs.dart';
import '../web/drop_list.dart';
import '../web/header.dart';
import '../web/overlays.dart';
import '../web/tools.dart';
import '../widgets/common.dart';
import 'item_form.dart' show openItemForm;

const _line = Color(0xFFE2E8F0), _mute = Color(0xFF64748B), _page = Color(0xFFF8FAFC), _teal = Color(0xFF0F766E);

String _dmy(Object? v) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(v));
  return m == null ? str(v) : '${m[3]}/${m[2]}/${m[1]}';
}

String _signed(num v) => '${v < 0 ? '−' : v > 0 ? '+' : ''}${fmtNum(v.abs().round())}';

Widget _frame(BuildContext context, String title, Widget body) => Scaffold(
      backgroundColor: _page,
      body: Column(children: [
        WebHeader(title: title, icon: const SizedBox.shrink(), actions: headerTools(context), close: HeaderClose.back),
        Expanded(child: body),
      ]),
    );

Widget _card(Widget child, {Key? key}) => Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, border: Border.all(color: _line), borderRadius: BorderRadius.circular(12)),
      child: child,
    );

Widget _pair(String a, String b) => _card(Row(children: [
      Expanded(child: Text(a, style: css(14, FontWeight.w700, wText, 22))),
      Text(b, textDirection: TextDirection.ltr, style: css(15, FontWeight.w800, wNavy, 22)),
    ]));

Widget _note(String text) => Padding(padding: const EdgeInsets.all(10), child: Text(text, textAlign: TextAlign.center, style: css(12, FontWeight.w400, _mute, 18)));

Widget _big(String key, String label, Color bg, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: webDialogButton(label, bg, Colors.white, onTap, key: Key(key)),
    );

class CountSnapsScreen extends StatefulWidget {
  const CountSnapsScreen({super.key});
  @override
  State<CountSnapsScreen> createState() => _SnapsState();
}

class _SnapsState extends State<CountSnapsScreen> {
  List<Json>? _snaps;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _show(List<Json> got) {
    if (!mounted) return;
    setState(() => _snaps = AppScope.read(context).counts.overlaySnaps(got)..sort((a, b) => str(b['ts']).compareTo(str(a['ts']))));
  }

  Future<void> _reload() async {
    final s = AppScope.read(context);
    _show((await cachedCounts(s.db)).snaps);
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    await _reload();
    if (!mounted) return;
    final got = await s.busy(() => readCounts(s.db, s.remote));
    _show(got.snaps);
  }

  /// cnSnapTake.
  Future<void> _take() async {
    final s = AppScope.read(context);
    if (!s.sellingOn || !s.isOwner) return webToast(context, 'الحفظ غير مفعّل على هذا الهاتف', kind: SheetKind.warning);
    if (!s.ready) return webToast(context, 'انتظر اكتمال تحديث المخزن ثم أعد المحاولة', kind: SheetKind.warning);
    final got = await showDialog<({String label, String date})>(context: context, builder: (_) => _TakeDialog(s.today));
    if (got == null || !mounted) return;
    final ts = DateTime.now().toUtc().toIso8601String();
    const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
    final r = Random();
    await s.counts.putSnap({
      'id': 's${ts.replaceAll(RegExp(r'\D'), '').substring(0, 14)}${[for (var i = 0; i < 3; i++) abc[r.nextInt(36)]].join()}',
      'date': got.date,
      'label': got.label,
      'ts': ts,
      'by': s.actor().by,
      ...snapCalc(s.products),
    });
    await _reload();
    if (mounted) webToast(context, 'حُفظت اللقطة');
  }

  Future<void> _delete(Json x) async {
    final s = AppScope.read(context);
    if (!s.sellingOn) return webToast(context, 'الحفظ غير مفعّل على هذا الهاتف', kind: SheetKind.warning);
    final ok = await appConfirm(context, title: 'حذف اللقطة؟', text: 'تُحذف هذه اللقطة نهائياً ولا يتأثر المخزن.', confirm: 'حذف');
    if (!ok || !mounted) return;
    await s.counts.removeSnap(str(x['id']));
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final snaps = _snaps;
    return _frame(
      context,
      'لقطات المخزن',
      ListView(padding: const EdgeInsets.all(12), children: [
        _big('cn-sn-take', 'أخذ لقطة الآن', _teal, _take),
        _big('cn-sn-diff', 'الفروقات (قائمة الجرد مقابل النظام)', wNavy, () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CountDiffScreen()))),
        if (snaps == null) _note('جارٍ تحميل اللقطات...') else if (snaps.isEmpty) _note('لا توجد لقطات بعد.'),
        for (final (i, x) in (snaps ?? const <Json>[]).indexed)
          _card(
            key: Key('cn-sn-${x['id']}'),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(x['label']).isEmpty ? _dmy(x['date']) : str(x['label']), style: css(15, FontWeight.w800, wNavy, 23)),
                  Text('${_dmy(x['date'])} • ${fmtNum(countNum(x['n']))} مادة • مجرودة ${fmtNum(countNum(x['counted']))} • بلا كلفة ${fmtNum(countNum(x['noCost']))}', style: css(12.5, FontWeight.w400, _mute, 20)),
                  Text(
                    'بالكلفة ${fmtNum(countNum(x['cost']))} • بسعر البيع ${fmtNum(countNum(x['saleAll']))}${i + 1 < snaps!.length ? ' • الفرق عن السابقة ${_signed(countNum(x['cost']) - countNum(snaps[i + 1]['cost']))}' : ''}',
                    style: css(13, FontWeight.w700, wText, 21),
                  ),
                ]),
              ),
              IconButton(key: Key('cn-sx-${x['id']}'), icon: const WebIc('lu_trash', size: 18, color: Color(0xFFB91C1C)), onPressed: () => _delete(x)),
            ]),
          ),
        _note('تُحسب القيمة من المخزن الحالي (العبوات والأجزاء)، وتُحفظ بتاريخها ولا تتغير بعد ذلك.\n«بالكلفة» تشمل المواد التي لها سعر شراء وسعر بيع فقط.\n«بسعر البيع» تشمل كل المواد الموجودة.'),
      ]),
    );
  }
}

class _TakeDialog extends StatefulWidget {
  const _TakeDialog(this.today);
  final DateTime today;
  @override
  State<_TakeDialog> createState() => _TakeState();
}

class _TakeState extends State<_TakeDialog> {
  late String _date = '${widget.today.year}-${'${widget.today.month}'.padLeft(2, '0')}-${'${widget.today.day}'.padLeft(2, '0')}';
  late final _name = TextEditingController(text: _dmy(_date));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
        backgroundColor: Colors.white,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('أخذ لقطة للمخزن', style: css(18, FontWeight.w800, wNavy, 27)),
            const SizedBox(height: 10),
            TextField(key: const Key('cn-sn-name'), controller: _name, maxLength: 100, decoration: InputDecoration(labelText: 'الاسم', counterText: '', border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
            const SizedBox(height: 10),
            GestureDetector(
              key: const Key('cn-sn-date'),
              onTap: () async {
                final got = await regPickDate(context, initial: DateTime.tryParse(_date) ?? widget.today, first: DateTime(2015), last: DateTime(2100));
                if (got == null || !mounted) return;
                final d = '${got.year}-${'${got.month}'.padLeft(2, '0')}-${'${got.day}'.padLeft(2, '0')}';
                setState(() {
                  // the name follows the date while it was not typed over
                  if (_name.text == _dmy(_date)) _name.text = _dmy(d);
                  _date = d;
                });
              },
              child: Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  Expanded(child: Text(_dmy(_date), style: css(14.4, FontWeight.w400, wText, 22))),
                  const WebIc('lu_calendar_days', size: 18, color: wText),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            webDialogButton('حفظ اللقطة', wNavy, Colors.white, () => Navigator.pop(context, (label: _name.text.trim().isEmpty ? _dmy(_date) : _name.text.trim(), date: _date)), key: const Key('cn-sn-save')),
            const SizedBox(height: 8),
            webDialogButton('إلغاء', const Color(0xFFEEF2F7), wText, () => Navigator.pop(context)),
          ]),
        ),
      );
}

/// One page for both comparisons: a list against the stock now, and, for a
/// frozen list, what was counted against the system's number then.
class CountDiffScreen extends StatefulWidget {
  const CountDiffScreen({super.key});
  @override
  State<CountDiffScreen> createState() => _DiffState();
}

class _DiffState extends State<CountDiffScreen> {
  List<Json>? _lists;
  String? _id;
  bool _frozenView = true, _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  void _show(List<Json> got) {
    if (!mounted) return;
    setState(() => _lists = AppScope.read(context).counts.overlay(got)..sort((a, b) => str(b['date']).compareTo(str(a['date']))));
  }

  Future<void> _load() async {
    final s = AppScope.read(context);
    final kept = (await cachedCounts(s.db)).lists;
    if (kept.isNotEmpty) _show(kept);
    if (!mounted) return;
    _show((await s.busy(() => readCounts(s.db, s.remote))).lists);
  }

  Future<void> _reason(Json list, Json row, String now) async {
    final s = AppScope.read(context);
    if (!s.sellingOn) return webToast(context, 'الحفظ غير مفعّل على هذا الهاتف', kind: SheetKind.warning);
    final copy = (jsonDecode(jsonEncode(list)) as Map).cast<String, dynamic>();
    final r = countRows(copy).where((x) => x['id'] == row['id']).firstOrNull;
    if (r == null) return;
    now.isEmpty ? r.remove('rs') : r['rs'] = now;
    copy['upd'] = DateTime.now().toUtc().toIso8601String();
    await s.counts.put(copy);
    setState(() => _lists = [for (final x in _lists!) if (x['id'] == copy['id']) copy else x]);
  }

  Widget _drop(String key, List<(String, String)> options, String now, ValueChanged<String> to) => Builder(
        builder: (at) => GestureDetector(
          key: Key(key),
          onTap: () async {
            dropFrom(at);
            final v = await dropList<String>(at, options, now, '$key-o');
            if (v != null && mounted) to(v.$1);
          },
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(color: Colors.white, border: Border.all(color: wControl), borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(options.firstWhere((o) => o.$1 == now).$2, style: css(14, FontWeight.w700, wText, 22))),
              const WebIc('lu_chevron_down', size: 16, color: wText),
            ]),
          ),
        ),
      );

  Widget _entry(AppState s, Map? p, Object? pid, String unit, Widget below, num value) => _card(Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: p == null || !s.canEditStock
                  ? null
                  : () async {
                      await openItemForm(context, intOf(pid));
                      if (mounted) setState(() {});
                    },
              child: Text(p == null ? 'مادة محذوفة' : s.forms.dispName(p, part: unit == 'part'), textDirection: TextDirection.ltr, textAlign: TextAlign.left, style: css(14, FontWeight.w800, wText, 22)),
            ),
            below,
          ]),
        ),
        const SizedBox(width: 8),
        Text(_signed(value), textDirection: TextDirection.ltr, style: css(15, FontWeight.w800, value < 0 ? const Color(0xFFB91C1C) : _teal, 22)),
      ]));

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), lists = _lists;
    if (lists == null || lists.isEmpty) return _frame(context, 'الفروقات', ListView(children: [_note(lists == null ? 'جارٍ تحميل قوائم الجرد...' : 'لا توجد قوائم جرد.')]));
    final found = lists.where((l) => l['id'] == _id).firstOrNull ?? lists.first;
    // a list that was not opened may not have followed the stock yet
    final l = (jsonDecode(jsonEncode(found)) as Map).cast<String, dynamic>();
    final items = {for (final p in s.products) intOf(p['id']): p};
    countRefresh(l, items);
    final frozen = l['frozen'] == true;
    final body = <Widget>[
      _drop('cn-df-list', [for (final x in lists) (str(x['id']), '${str(x['name'])} • ${_dmy(x['date'])}')], str(l['id']), (v) => setState(() => _id = v)),
      const SizedBox(height: 8),
      if (frozen) ...[
        _drop('cn-df-kind', const [('frozen', 'فروقات الجرد (مقابل عدد النظام وقت التثبيت)'), ('now', 'مقارنة بالمخزن الحالي')], _frozenView ? 'frozen' : 'now', (v) => setState(() => _frozenView = v == 'frozen')),
        const SizedBox(height: 8),
      ],
      if (!s.ready) _note('المخزن لم يكتمل تحديثه بعد، قد تتغير الأرقام.'),
    ];
    if (frozen && _frozenView) {
      final v = varCalc(l, items);
      num sum(List<VarRow> a) => a.fold<num>(0, (t, x) => t + x.value);
      final reasons = <String, num>{};
      for (final x in v.rows) {
        final k = str(x.row['rs']).isEmpty ? 'بلا سبب' : str(x.row['rs']);
        reasons[k] = (reasons[k] ?? 0) + x.value;
      }
      body.addAll([
        _pair('النواقص (${fmtNum(v.short.length)} مادة)', _signed(sum(v.short))),
        _pair('الزيادات (${fmtNum(v.over.length)} مادة)', _signed(sum(v.over))),
        _pair('الصافي', _signed(sum(v.rows))),
        _pair('مواد مطابقة لعدد النظام', fmtNum(v.same)),
        for (final e in reasons.entries) _pair(e.key, _signed(e.value)),
        for (final x in v.rows.take(60))
          _entry(
            s,
            x.p,
            x.row['pid'],
            '${x.row['unit']}',
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('النظام ${fmtNum(x.base)} ← المجرود ${fmtNum(x.count)} • ${x.count < x.base ? 'نقص' : 'زيادة'} ${fmtNum((x.count - x.base).abs())}', style: css(12.5, FontWeight.w400, _mute, 20)),
              const SizedBox(height: 6),
              _drop('cn-rs-${x.row['id']}', [('', 'السبب: غير محدد'), for (final r in {...countReasons, if (str(x.row['rs']).isNotEmpty) str(x.row['rs'])}) (r, r)], str(x.row['rs']), (now) => _reason(found, x.row, now)),
            ]),
            x.value,
          ),
        if (v.rows.isEmpty) _note('لا توجد فروقات بعد. غيّر أعداد القائمة المثبّتة بحسب الجرد الفعلي.'),
        if (v.rows.length > 60) _note('يُعرض أكبر 60 فرقاً بالقيمة من ${fmtNum(v.rows.length)}.'),
        _note('الفرق = (المجرود − عدد النظام وقت التثبيت) × سعر السطر.\nاضغط على اسم المادة لفتح بطاقتها.${v.noBase > 0 ? '\nلا يوجد عدد نظام محفوظ لـ ${fmtNum(v.noBase)} مادة، فلم تدخل بالتقرير.' : ''}'),
      ]);
    } else {
      final d = diffCalc(l, items);
      body.addAll([
        _pair('قيمة القائمة', fmtNum(d.list)),
        _pair('قيمة المخزن الحالي (بسعر البيع)', fmtNum(d.stock)),
        _pair('الفرق (القائمة − المخزن)', _signed(d.list - d.stock)),
        for (final x in d.rows.take(40))
          _entry(
            s,
            x.p,
            x.p?['id'],
            x.unit,
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('القائمة: ${fmtNum(x.listCount)} × ${fmtNum(x.listPrice.round())} • المخزن: ${fmtNum(x.stockCount)} × ${fmtNum(x.stockPrice.round())}', style: css(12.5, FontWeight.w400, _mute, 20)),
              Text(x.why, style: css(12.5, FontWeight.w700, const Color(0xFFB45309), 20)),
            ]),
            x.diff,
          ),
        if (d.rows.isEmpty) _note('لا توجد فروقات.'),
        if (d.rows.length > 40) _note('يُعرض أكبر 40 فرقاً من ${fmtNum(d.rows.length)}.'),
        _note('الفرق لكل مادة = (عدد القائمة × سعرها) − (عدد المخزن × سعره الحالي).'),
      ]);
    }
    return _frame(context, 'الفروقات', ListView(padding: const EdgeInsets.all(12), children: body));
  }
}
