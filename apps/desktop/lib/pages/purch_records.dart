import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'ledger_actions.dart';
import 'ledger_forms.dart';
import 'ledger_forms3.dart';
import 'purch_actions.dart' show todayIso;
import 'purch_data.dart';
import 'purch_log.dart' show dmy;
import 'purch_records3.dart';

class RChip extends StatelessWidget {
  const RChip(this.text, this.color);
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsetsDirectional.only(start: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(8)),
        child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

Widget _num(BuildContext c, num v, {bool bold = false, Color? color}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Text(v == 0 ? '' : fmtNum(v), style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500, color: color)),
    );

Widget sumCard(BuildContext c, String label, String value, {String? sub, Color? color}) => DCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: TextStyle(color: c.cTextSub, fontSize: 12)),
        const SizedBox(height: 2),
        Directionality(textDirection: TextDirection.ltr, child: Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color ?? c.cText))),
        if (sub != null) Text(sub, style: TextStyle(color: c.cTextSub, fontSize: 11)),
      ]),
    );

/// تبويب «السجلات»: سجل الطلبيات، مردود المذاخر، المردود غير المقطوع، التسديد والوصولات، أرصدة المذاخر.
class PurchRecordsTab extends ConsumerStatefulWidget {
  const PurchRecordsTab({super.key, this.initial = 'month'});
  final String initial;
  @override
  ConsumerState<PurchRecordsTab> createState() => _PurchRecordsTabState();
}

class _PurchRecordsTabState extends ConsumerState<PurchRecordsTab> {
  late String _sec = widget.initial;

  @override
  void initState() {
    super.initState();
    final dlg = Platform.environment['DIWAN_B3DLG'];
    if (dlg != null && dlg.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.delayed(const Duration(seconds: 3));
        final d = ref.read(purchProvider).value;
        final cat = ref.read(catalogProvider).value;
        if (!mounted || d == null || cat == null) return;
        final act = LedgerActions(ref, context);
        if (dlg == 'bonus') {
          await showDialog<bool>(context: context, builder: (_) => BonusDialog(act: act, data: d, cat: cat));
        } else if (dlg == 'xfer') {
          final phs = [for (final p in (act.xfers({'type': 'all'})?['pharmacies'] as List? ?? const [])) '$p'];
          await showDialog<bool>(context: context, builder: (_) => XferDialog(act: act, cat: cat, pharmacies: phs));
        } else if (dlg == 'exp') {
          await showDialog<bool>(context: context, builder: (_) => ExpDialog(act: act, cat: cat));
        } else if (dlg == 'blink') {
          final row = (act.blink({'st': 'all'})?['rows'] as List? ?? const []).first as Map<String, dynamic>;
          await showDialog<bool>(context: context, builder: (_) => BlinkDialog(act: act, row: row, reps: const ['أحمد', 'سعد']));
        }
      });
    }
  }

  static const _groups = [
    ('الطلبيات والمردود', [('month', 'سجل الطلبيات'), ('ret', 'مردود المذاخر'), ('unrec', 'المردود غير المقطوع')]),
    ('الحسابات', [('pay', 'التسديد والوصولات'), ('bal', 'أرصدة المذاخر')]),
    ('البونص والتوحيد', [('bonus', 'سجل البونص'), ('blink', 'ربط البونص'), ('unify', 'توحيد الوارد')]),
    ('المناقلة', [('xfer', 'بين الصيدليات')]),
    ('الخسائر والملخص', [('exp', 'المنتهي والتالف'), ('sum', 'الملخص المالي')]),
  ];

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const Center(child: Text('جارٍ التحميل…'));
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 190,
          child: DCard(
            padding: const EdgeInsets.all(10),
            child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              for (final g in _groups) ...[
                Padding(padding: const EdgeInsets.fromLTRB(6, 4, 6, 2), child: Text(g.$1, style: TextStyle(color: context.cTextSub, fontSize: 12))),
                for (final it in g.$2)
                  Material(
                    color: _sec == it.$1 ? DiwanColors.navy : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setState(() => _sec = it.$1),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), child: Text(it.$2, style: TextStyle(fontWeight: FontWeight.w700, color: _sec == it.$1 ? DiwanColors.gold : context.cText))),
                    ),
                  ),
              ],
            ])),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: switch (_sec) {
            'month' => const _MonthSec(),
            'ret' => const _RetSec(kind: 'ret'),
            'unrec' => const _RetSec(kind: 'unrec'),
            'pay' => const _PaySec(),
            'bonus' => const BonusSec(),
            'blink' => const BlinkSec(),
            'unify' => const UnifySec(),
            'xfer' => const XferSec(),
            'exp' => const ExpSec(),
            'sum' => const SumSec(),
            _ => const _BalSec(),
          },
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------------------------
// سجل الطلبيات (شهري/سنوي)
// ---------------------------------------------------------------------------------------------
class _MonthSec extends ConsumerStatefulWidget {
  const _MonthSec();
  @override
  ConsumerState<_MonthSec> createState() => _MonthSecState();
}

class _MonthSecState extends ConsumerState<_MonthSec> {
  String _type = 'month', _sup = '', _ord = 'manual';
  String _month = todayIso().substring(0, 7), _year = todayIso().substring(0, 4);
  bool _group = false, _detail = true;
  late final _mc = TextEditingController(text: _month);
  late final _yc = TextEditingController(text: _year);

  @override
  void dispose() {
    _mc.dispose();
    _yc.dispose();
    super.dispose();
  }

  void _shift(int d) {
    final y = int.parse(_month.substring(0, 4)), m = int.parse(_month.substring(5, 7));
    final t = DateTime(y, m + d, 1);
    setState(() {
      _month = '${t.year}-${t.month.toString().padLeft(2, '0')}';
      _mc.text = _month;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    if (d == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final year = _type == 'year';
    final okM = RegExp(r'^\d{4}-\d{2}$').hasMatch(_month), okY = RegExp(r'^\d{4}$').hasMatch(_year);
    final res = (year ? okY : okM)
        ? act.statement({'from': year ? '$_year-01' : _month, 'to': year ? '$_year-12' : _month, 'sup': _sup, 'group': _group, 'year': year, 'ord': _ord})
        : null;
    final rows = [for (final r in (res?['rows'] as List? ?? const [])) r as Map<String, dynamic>];
    final sum = (res?['sum'] as Map?) ?? const {};
    final closed = res?['monthClosed'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DCard(
        child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'month', label: Text('شهري')), ButtonSegment(value: 'year', label: Text('سنوي'))],
            selected: {_type},
            onSelectionChanged: (s) => setState(() => _type = s.first),
          ),
          if (!year) ...[
            IconButton(tooltip: 'الشهر السابق', onPressed: okM ? () => _shift(-1) : null, icon: const Icon(LucideIcons.chevronRight, size: 18)),
            SizedBox(width: 110, child: TextField(controller: _mc, textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _month = v.trim()), decoration: const InputDecoration(labelText: 'الشهر', hintText: 'YYYY-MM', isDense: true))),
            IconButton(tooltip: 'الشهر التالي', onPressed: okM ? () => _shift(1) : null, icon: const Icon(LucideIcons.chevronLeft, size: 18)),
          ] else
            SizedBox(width: 100, child: TextField(controller: _yc, textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _year = v.trim()), decoration: const InputDecoration(labelText: 'السنة', isDense: true))),
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String>(
              initialValue: _sup,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'المذخر', isDense: true),
              items: [const DropdownMenuItem(value: '', child: Text('كل المذاخر')), for (final n in d.supplierNames) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _sup = v ?? ''),
            ),
          ),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: _ord,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الترتيب', isDense: true),
              items: const [DropdownMenuItem(value: 'manual', child: Text('يدوي')), DropdownMenuItem(value: 'date', child: Text('حسب التاريخ')), DropdownMenuItem(value: 'seq', child: Text('حسب رقم القائمة'))],
              onChanged: (v) => setState(() => _ord = v ?? 'manual'),
            ),
          ),
          Row(mainAxisSize: MainAxisSize.min, children: [Switch(value: _group, onChanged: (b) => setState(() => _group = b)), const Text('تجميع حسب المذخر')]),
          Row(mainAxisSize: MainAxisSize.min, children: [Switch(value: _detail, onChanged: (b) => setState(() => _detail = b)), const Text('تفصيل المردود')]),
        ]),
      ),
      const SizedBox(height: 10),
      if (!year && res != null)
        DCard(
          child: Row(children: [
            Switch(value: closed, onChanged: (_) => act.toggleClose(_month)),
            const SizedBox(width: 6),
            Text(closed ? 'هذا الشهر مُغلق (أُرسل للحسابات)' : 'هذا الشهر مفتوح', style: const TextStyle(fontWeight: FontWeight.w700)),
            const Spacer(),
            if (numOf(res['unrec']) > 0) Text('مردود غير مقطوع يخص هذا الشهر: ${fmtNum(numOf(res['unrec']))} (لا يدخل في الصافي)', style: TextStyle(color: context.cTextSub, fontSize: 12)),
          ]),
        ),
      const SizedBox(height: 10),
      Expanded(
        child: res == null
            ? Center(child: Text('اكتب ${year ? 'السنة' : 'الشهر'} بصيغة صحيحة.', style: TextStyle(color: context.cTextSub)))
            : DCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: ListView(children: [
                      if (year) ..._yearTables(context, res),
                      if (!year || _detail) _stmtTable(context, act, rows),
                    ]),
                  ),
                  const Divider(),
                  Row(children: [
                    Text(year ? 'المجموع السنوي' : 'المجموع الشهري', style: const TextStyle(fontWeight: FontWeight.w800)),
                    const SizedBox(width: 14),
                    Text('${numOf(sum['n'])} قائمة', style: TextStyle(color: context.cTextSub)),
                    const Spacer(),
                    Text('المبلغ ${fmtNum(numOf(sum['total']))}', style: TextStyle(color: context.cTextSub)),
                    const SizedBox(width: 14),
                    Text('المردود ${fmtNum(numOf(sum['ret']))}', style: TextStyle(color: context.cTextSub)),
                    const SizedBox(width: 14),
                    Text('الصافي ${fmtNum(numOf(sum['net']))} د.ع', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  ]),
                ]),
              ),
      ),
    ]);
  }

  Widget _head(BuildContext c, List<(String, int)> cols) => Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(color: c.cBorder.withValues(alpha: .35), borderRadius: BorderRadius.circular(8)),
        child: Row(children: [for (final h in cols) Expanded(flex: h.$2, child: Text(h.$1, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: c.cTextSub)))]),
      );

  List<Widget> _yearTables(BuildContext c, Map<String, dynamic> res) {
    final months = [for (final m in (res['months'] as List)) m as Map<String, dynamic>];
    final by = [for (final m in (res['bySup'] as List)) m as Map<String, dynamic>];
    Widget line(List<Widget> cells) => Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6), child: Row(children: cells));
    Widget cell(Widget w, int f) => Expanded(flex: f, child: w);
    return [
      _head(c, const [('الشهر', 2), ('عدد القوائم', 2), ('المبلغ', 3), ('المردود', 3), ('الصافي', 3), ('الحالة', 2)]),
      for (final m in months)
        line([
          cell(Text(monthLabel('${m['m']}')), 2),
          cell(Text('${m['n']}'), 2),
          cell(_num(c, numOf(m['total'])), 3),
          cell(_num(c, numOf(m['ret'])), 3),
          cell(_num(c, numOf(m['net']), bold: true), 3),
          cell(m['closed'] == true ? const Align(alignment: AlignmentDirectional.centerStart, child: RChip('مُغلق', DiwanColors.goldDark)) : const SizedBox.shrink(), 2),
        ]),
      if (by.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text('حسب المذخر', style: ruqaa(size: 18, color: c.cTitle)),
        const SizedBox(height: 6),
        _head(c, const [('المذخر', 4), ('عدد القوائم', 2), ('المبلغ', 3), ('المردود', 3), ('الصافي', 3)]),
        for (final g in by) line([cell(Text('${g['name']}', overflow: TextOverflow.ellipsis), 4), cell(Text('${g['n']}'), 2), cell(_num(c, numOf(g['total'])), 3), cell(_num(c, numOf(g['ret'])), 3), cell(_num(c, numOf(g['net']), bold: true), 3)]),
      ],
      if (_detail) ...[const SizedBox(height: 14), Text('تفصيل القوائم', style: ruqaa(size: 18, color: c.cTitle)), const SizedBox(height: 6)],
    ];
  }

  Widget _stmtTable(BuildContext c, LedgerActions act, List<Map<String, dynamic>> rows) {
    final out = <Widget>[_head(c, const [('', 1), ('المذخر', 3), ('القائمة', 4), ('التاريخ', 2), ('المبلغ', 2), ('المردود', 2), ('الصافي', 2)])];
    if (rows.isEmpty) out.add(Padding(padding: const EdgeInsets.all(24), child: Center(child: Text('لا توجد قوائم في هذه الفترة.', style: TextStyle(color: c.cTextSub)))));
    String? last;
    for (final r in rows) {
      if (_group && last != keyOf(r['sup'])) {
        last = keyOf(r['sup']);
        final g = rows.where((x) => keyOf(x['sup']) == last);
        final t = g.fold<num>(0, (s, x) => s + numOf(x['total'])), rt = g.fold<num>(0, (s, x) => s + numOf(x['ret'])), n = g.fold<num>(0, (s, x) => s + numOf(x['net']));
        out.add(Container(
          margin: const EdgeInsets.only(top: 6),
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          decoration: BoxDecoration(color: DiwanColors.gold.withValues(alpha: .15), borderRadius: BorderRadius.circular(8)),
          child: Row(children: [Expanded(flex: 8, child: Text('${r['sup']}', style: const TextStyle(fontWeight: FontWeight.w800))), Expanded(flex: 2, child: _num(c, t, bold: true)), Expanded(flex: 2, child: _num(c, rt, bold: true)), Expanded(flex: 2, child: _num(c, n, bold: true))]),
        ));
      }
      final inv = r['t'] == 'inv';
      out.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 6),
        child: Row(children: [
          Expanded(flex: 1, child: Checkbox(value: r['stmt'] == true, onChanged: (_) => act.toggleStmt(inv ? 'inv' : 'ev', '${r['id']}'))),
          Expanded(flex: 3, child: Text('${r['sup']}', overflow: TextOverflow.ellipsis)),
          Expanded(flex: 4, child: inv ? Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${r['no']}', maxLines: 1, overflow: TextOverflow.ellipsis))) : Text('${r['label']}${'${r['no']}'.isEmpty ? '' : ' — ${r['no']}'}', style: TextStyle(color: c.cTextSub, fontSize: 12))),
          Expanded(flex: 2, child: Text(dmy(r['date']) + (r['useEntry'] == true ? ' *' : ''), maxLines: 1)),
          Expanded(flex: 2, child: _num(c, numOf(r['total']))),
          Expanded(flex: 2, child: _num(c, numOf(r['ret']))),
          Expanded(flex: 2, child: _num(c, numOf(r['net']), bold: true)),
        ]),
      ));
      if (inv && _detail) {
        for (final e in (r['subs'] as List)) {
          final s = e as Map;
          out.add(Padding(
            padding: const EdgeInsetsDirectional.only(start: 60, end: 6, top: 0, bottom: 2),
            child: Row(children: [
              Expanded(child: Text('مردود: ${s['reason']}${'${s['cnNo']}'.isEmpty ? '' : ' — فاتورة مردود ${s['cnNo']}'}', style: TextStyle(color: c.cTextSub, fontSize: 12))),
              _num(c, numOf(s['amount'])),
            ]),
          ));
        }
      }
      out.add(Divider(height: 1, color: c.cBorder));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: out);
  }
}

// ---------------------------------------------------------------------------------------------
// مردود المذاخر + المردود غير المقطوع
// ---------------------------------------------------------------------------------------------
class _RetSec extends ConsumerStatefulWidget {
  const _RetSec({required this.kind});
  final String kind;
  @override
  ConsumerState<_RetSec> createState() => _RetSecState();
}

class _RetSecState extends ConsumerState<_RetSec> {
  final _q = TextEditingController();
  String _sup = '', _st = '', _m = '', _y = '', _sel = '';
  int _days = 30;

  @override
  void initState() {
    super.initState();
    if (Platform.environment['DIWAN_RETDEMO'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.delayed(const Duration(seconds: 3));
        final d = ref.read(purchProvider).value;
        final cat = ref.read(catalogProvider).value;
        if (!mounted || d == null || cat == null) return;
        final its = LedgerActions(ref, context).returns({'kind': widget.kind}, 30)?['items'] as List? ?? const [];
        if (its.isNotEmpty) setState(() => _sel = '${(its.first['e'] as Map)['id']}');
        if (Platform.environment['DIWAN_RETDLG'] == '1') {
          final r = d.purchases.firstWhere((x) => x['cancelled'] != true, orElse: () => d.purchases.first);
          await showDialog<bool>(context: context, builder: (_) => NewReturnDialog(act: LedgerActions(ref, context), data: d, cat: cat, supplier: '${r['supplier']}', listId: '${r['id']}'));
        }
      });
    }
    ref.read(dbProvider).getKv('retDays').then((v) {
      final n = int.tryParse(v ?? '');
      if (n != null && n >= 1 && mounted) setState(() => _days = n);
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _newReturn(LedgerActions act, PurchData d, CatalogState cat) async {
    await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => NewReturnDialog(act: act, data: d, cat: cat, supplier: _sup));
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final ret = widget.kind == 'ret';
    final res = act.returns({'kind': widget.kind, 'sup': _sup, 'q': _q.text, 'st': _st, 'm': _m, 'y': _y}, _days);
    final items = [for (final i in (res?['items'] as List? ?? const [])) i as Map<String, dynamic>];
    Map<String, dynamic>? cur;
    for (final i in items) {
      if ((i['e'] as Map)['id'] == _sel) cur = Map<String, dynamic>.from(i['e'] as Map);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: sumCard(context, ret ? 'مجموع المردود' : 'مجموع المردود غير المقطوع', '${fmtNum(numOf(res?['total']))} د.ع', sub: ret ? '${items.length} مردود • بانتظار فاتورة: ${res?['pending']}${numOf(res?['late']) > 0 ? ' • متأخر: ${res?['late']}' : ''}' : 'متراكم: ${fmtNum(numOf(res?['openAmt']))} • مُحدَّد اقتطاعه: ${fmtNum(numOf(res?['dedAmt']))}')),
      ]),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(width: 220, child: TextField(controller: _q, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'بحث بالمذخر أو القائمة أو المادة', prefixIcon: Icon(LucideIcons.search, size: 18), isDense: true))),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: _sup,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'المذخر', isDense: true),
              items: [const DropdownMenuItem(value: '', child: Text('كل المذاخر')), for (final n in d.supplierNames) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _sup = v ?? ''),
            ),
          ),
          if (ret) ...[
            SizedBox(
              width: 170,
              child: DropdownButtonFormField<String>(
                initialValue: _st,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'الحالة', isDense: true),
                items: const [DropdownMenuItem(value: '', child: Text('الكل')), DropdownMenuItem(value: 'pending', child: Text('بانتظار فاتورة')), DropdownMenuItem(value: 'done', child: Text('فاتورة مسجّلة')), DropdownMenuItem(value: 'nostmt', child: Text('لم يُستلم كشفها'))],
                onChanged: (v) => setState(() => _st = v ?? ''),
              ),
            ),
            SizedBox(width: 100, child: TextField(textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _m = v.trim().length == 7 ? v.trim() : ''), decoration: const InputDecoration(labelText: 'الشهر', hintText: 'YYYY-MM', isDense: true))),
            SizedBox(
              width: 160,
              child: TextField(
                controller: TextEditingController(text: '$_days'),
                textDirection: TextDirection.ltr,
                onSubmitted: (v) {
                  final n = int.tryParse(v);
                  if (n != null && n >= 1) {
                    setState(() => _days = n);
                    ref.read(dbProvider).setKv('retDays', '$n');
                  }
                },
                decoration: const InputDecoration(labelText: 'مهلة التأخير (يوم)', isDense: true),
              ),
            ),
          ] else
            SizedBox(width: 100, child: TextField(textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _y = v.trim().length == 4 ? v.trim() : ''), decoration: const InputDecoration(labelText: 'السنة', isDense: true))),
          if (ret) FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44)), onPressed: () => _newReturn(act, d, cat), icon: const Icon(LucideIcons.plus, size: 18), label: const Text('مردود جديد', style: TextStyle(fontWeight: FontWeight.w800))),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 6,
            child: items.isEmpty
                ? Center(child: Text('لا توجد سجلات.', style: TextStyle(color: context.cTextSub)))
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _card(context, items[i], cur?['id'] == (items[i]['e'] as Map)['id']),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(flex: 5, child: cur == null ? DCard(child: SizedBox(height: 200, child: Center(child: Text('اختر مردوداً لعرض تفاصيله.', style: TextStyle(color: context.cTextSub))))) : _details(context, act, cur, items.firstWhere((i) => (i['e'] as Map)['id'] == cur!['id']))),
        ]),
      ),
    ]);
  }

  Widget _card(BuildContext c, Map<String, dynamic> it, bool sel) {
    final e = it['e'] as Map<String, dynamic>;
    final done = it['status'] == 'done';
    final late = it['late'] == true;
    final n = ((e['items'] as List?) ?? const []).length;
    return DCard(
      selected: sel,
      onTap: () => setState(() => _sel = '${e['id']}'),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${e['supplier']}', style: const TextStyle(fontWeight: FontWeight.w800)),
              if (done) RChip('فاتورة مردود ${e['cnNo']}', DiwanColors.success) else RChip('بانتظار فاتورة المردود • ${it['age']} يوم', late ? DiwanColors.danger : DiwanColors.goldDark),
              if (e['mode'] == 'unrec') RChip('${'${e['deductMonth'] ?? ''}'.isEmpty ? 'غير مقطوع' : 'سيُقتطع في ${monthLabel('${e['deductMonth']}')}'}', DiwanColors.goldDark),
              if (e['stmt'] == true) const RChip('استُلم الكشف', DiwanColors.success),
            ]),
            const SizedBox(height: 3),
            Text('${dmy(e['date'])} • ${'${e['listNo'] ?? ''}'.isEmpty ? 'مردود عام' : 'قائمة ${e['listNo']}'}${'${e['reason'] ?? ''}'.isEmpty ? '' : ' • ${e['reason']}'}${n > 0 ? ' • $n مادة' : ''}', style: TextStyle(color: c.cTextSub, fontSize: 12)),
          ]),
        ),
        Directionality(textDirection: TextDirection.ltr, child: Text(fmtNum(numOf(e['amount'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
      ]),
    );
  }

  Widget _details(BuildContext c, LedgerActions act, Map<String, dynamic> e, Map<String, dynamic> it) {
    final lines = [for (final l in (e['items'] as List? ?? const [])) l as Map];
    final id = '${e['id']}';
    return SingleChildScrollView(child: DCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [Expanded(child: Text('${e['supplier']}', style: ruqaa(size: 22, color: c.cTitle))), Directionality(textDirection: TextDirection.ltr, child: Text('${fmtNum(numOf(e['amount']))} د.ع', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)))]),
        Text('${dmy(e['date'])} • ${'${e['listNo'] ?? ''}'.isEmpty ? 'مردود عام' : 'قائمة ${e['listNo']}'}${'${e['reason'] ?? ''}'.isEmpty ? '' : ' • ${e['reason']}'}', style: TextStyle(color: c.cTextSub)),
        if ('${e['cnDate'] ?? ''}'.isNotEmpty) Text('تاريخ فاتورة المردود: ${dmy(e['cnDate'])}', style: TextStyle(color: c.cTextSub)),
        if ('${e['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('ملاحظات: ${e['note']}')),
        if (lines.isNotEmpty) ...[
          const Divider(height: 22),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${l['name']}', overflow: TextOverflow.ellipsis)))),
                Text('العدد ${fmtNum(numOf(l['qty']))}${numOf(l['bq']) > 0 ? ' + بونص ${fmtNum(numOf(l['bq']))}' : ''} — السعر ${fmtNum(numOf(l['cost']))}', style: TextStyle(color: c.cTextSub, fontSize: 12)),
                const SizedBox(width: 10),
                SizedBox(width: 80, child: Align(alignment: AlignmentDirectional.centerEnd, child: _num(c, numOf(l['qty']) * numOf(l['cost'])))),
              ]),
            ),
        ],
        const Divider(height: 22),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)),
            onPressed: () => _cn(act, e),
            icon: const Icon(LucideIcons.receipt, size: 16),
            label: Text('${e['cnNo'] ?? ''}'.isEmpty ? 'تسجيل فاتورة المردود' : 'تعديل فاتورة المردود'),
          ),
          OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => act.toggleStmt('ev', id), child: Text(e['stmt'] == true ? 'إلغاء علامة الكشف' : 'استلمتُ الكشف')),
          if (e['mode'] == 'unrec') OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => _deduct(act, e), child: Text('${e['deductMonth'] ?? ''}'.isEmpty ? 'اقتطاع في شهر…' : 'تغيير شهر الاقتطاع')),
          if (e['mode'] == 'unrec' && '${e['deductMonth'] ?? ''}'.isNotEmpty) OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => act.setDeduct(id, '', cancel: true), child: const Text('إلغاء الاقتطاع')),
          OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => _edit(act, e, lines.isNotEmpty), icon: const Icon(LucideIcons.pencil, size: 16), label: const Text('تعديل')),
          OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger, minimumSize: const Size(0, 40)), onPressed: () => _delete(act, e, lines.isNotEmpty), icon: const Icon(LucideIcons.trash2, size: 16), label: const Text('حذف')),
        ]),
      ]),
    ));
  }

  Future<void> _cn(LedgerActions act, Map<String, dynamic> e) async {
    final r = await showFields(context, title: 'فاتورة مردود المذخر', fields: [
      FSpec('no', 'رقم فاتورة المردود', initial: '${e['cnNo'] ?? ''}', ltr: true),
      FSpec('date', 'تاريخ الفاتورة', initial: '${'${e['cnDate'] ?? ''}'.isEmpty ? todayIso() : e['cnDate']}', kind: FKind.date),
    ], info: (_) => 'اترك الرقم فارغاً لإرجاع الحالة إلى «بانتظار فاتورة المردود».');
    if (r != null) await act.setCn('${e['id']}', r['no']!, r['date']!);
  }

  Future<void> _deduct(LedgerActions act, Map<String, dynamic> e) async {
    final r = await showFields(context, title: 'شهر اقتطاع المردود غير المقطوع', fields: [
      FSpec('m', 'شهر الاقتطاع', initial: '${'${e['deductMonth'] ?? ''}'.isEmpty ? todayIso().substring(0, 7) : e['deductMonth']}', kind: FKind.month),
    ], info: (_) => 'المبلغ: ${fmtNum(numOf(e['amount']))} د.ع. يظهر مطروحاً في سجل الطلبيات لهذا الشهر.');
    if (r != null) await act.setDeduct('${e['id']}', r['m']!);
  }

  Future<void> _edit(LedgerActions act, Map<String, dynamic> e, bool hasItems) async {
    final reasons = [for (final x in (act.returns({'kind': 'ret'}, _days)?['reasons'] as List? ?? const [])) '$x'];
    final cur = '${e['reason'] ?? ''}';
    final r = await showFields(context, title: 'تعديل المردود', fields: [
      FSpec('date', 'التاريخ', initial: '${e['date']}', kind: FKind.date),
      FSpec('reason', 'السبب', initial: cur, kind: FKind.select, options: [for (final x in {...reasons, if (cur.isNotEmpty) cur}) (x, x)]),
      FSpec('amount', hasItems ? 'المبلغ (من المواد، غير قابل للتعديل)' : 'المبلغ', initial: '${numOf(e['amount'])}', kind: FKind.number, enabled: !hasItems),
      FSpec('mode', 'الاحتساب', initial: e['mode'] == 'unrec' ? 'unrec' : 'net', kind: FKind.select, options: const [('net', 'يُخصم من كشف الشهر'), ('unrec', 'مردود غير مقطوع')]),
      FSpec('note', 'ملاحظات', initial: '${e['note'] ?? ''}', kind: FKind.multiline),
    ], info: (_) => hasItems ? 'لتعديل المواد احذف المردود وسجّله من جديد.' : '', validate: (v) => !hasItems && !((num.tryParse(v['amount'] ?? '') ?? 0) > 0) ? 'أدخل مبلغاً صحيحاً' : null);
    if (r != null) await act.editReturn('${e['id']}', {'date': r['date'], 'reason': r['reason'], 'amount': r['amount'], 'mode': r['mode'], 'note': r['note']});
  }

  Future<void> _delete(LedgerActions act, Map<String, dynamic> e, bool hasItems) async {
    final stock = e['stockOut'] == true && hasItems;
    if (stock) {
      final r = await showFields(context, title: 'حذف المردود؟', confirmLabel: 'حذف', fields: const [FSpec('restore', 'إعادة الكميات إلى المخزن', initial: '1', kind: FKind.toggle)], info: (_) => 'سيُحذف من السجلات ويعود المبلغ إلى القائمة.');
      if (r != null) await act.deleteReturn('${e['id']}', restoreStock: r['restore'] == '1');
    } else {
      final ok = await showDiwanConfirm(context, title: 'حذف المردود؟', message: 'سيُحذف من السجلات ويعود المبلغ إلى القائمة.', confirmLabel: 'حذف', cancelLabel: 'إلغاء', danger: true);
      if (ok) await act.deleteReturn('${e['id']}', restoreStock: false);
    }
  }
}

// ---------------------------------------------------------------------------------------------
// التسديد والوصولات
// ---------------------------------------------------------------------------------------------
class _PaySec extends ConsumerStatefulWidget {
  const _PaySec();
  @override
  ConsumerState<_PaySec> createState() => _PaySecState();
}

class _PaySecState extends ConsumerState<_PaySec> {
  String _seg = 'recv', _type = 'month', _sup = '', _sel = '';
  String _month = todayIso().substring(0, 7), _year = todayIso().substring(0, 4);

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    if (d == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final recv = _seg == 'recv';
    final valid = _type == 'all' || (_type == 'month' ? RegExp(r'^\d{4}-\d{2}$').hasMatch(_month) : RegExp(r'^\d{4}$').hasMatch(_year));
    final res = valid ? act.payments({'seg': _seg, 'type': _type, 'month': _month, 'year': _year, 'sup': recv ? '' : _sup}) : null;
    final items = [for (final i in (res?['items'] as List? ?? const [])) i as Map<String, dynamic>];
    Map<String, dynamic>? cur;
    for (final i in items) {
      if (i['id'] == _sel) cur = i;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: recv
              ? sumCard(context, 'المقبوض — ${res?['label'] ?? ''}', '${fmtNum(numOf(res?['total']))} د.ع', sub: '${items.length} وصل')
              : sumCard(context, 'مسدَّد للمذاخر — ${res?['label'] ?? ''}', '${fmtNum(numOf(res?['gross']))} د.ع', sub: 'الخصم (ربحك): ${fmtNum(numOf(res?['disc']))} • الصافي المدفوع: ${fmtNum(numOf(res?['net']))} • ${items.length} تسديد'),
        ),
      ]),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'recv', label: Text('وصولات مقبوضة')), ButtonSegment(value: 'pay', label: Text('تسديد للمذاخر'))],
            selected: {_seg},
            onSelectionChanged: (s) => setState(() {
              _seg = s.first;
              _sel = '';
            }),
          ),
          SizedBox(
            width: 120,
            child: DropdownButtonFormField<String>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'الفترة', isDense: true),
              items: const [DropdownMenuItem(value: 'month', child: Text('شهر')), DropdownMenuItem(value: 'year', child: Text('سنة')), DropdownMenuItem(value: 'all', child: Text('الكل'))],
              onChanged: (v) => setState(() => _type = v ?? 'month'),
            ),
          ),
          if (_type == 'month') SizedBox(width: 110, child: TextField(controller: TextEditingController(text: _month), textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _month = v.trim()), decoration: const InputDecoration(labelText: 'الشهر', hintText: 'YYYY-MM', isDense: true))),
          if (_type == 'year') SizedBox(width: 100, child: TextField(controller: TextEditingController(text: _year), textDirection: TextDirection.ltr, onChanged: (v) => setState(() => _year = v.trim()), decoration: const InputDecoration(labelText: 'السنة', isDense: true))),
          if (!recv)
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                initialValue: _sup,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'المذخر', isDense: true),
                items: [const DropdownMenuItem(value: '', child: Text('كل المذاخر')), for (final n in d.supplierNames) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => _sup = v ?? ''),
              ),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44)),
            onPressed: () => recv ? showReceiptForm(context, act) : showPaymentForm(context, act, d),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: Text(recv ? 'تسجيل وصل مقبوض' : 'تسجيل تسديد لمذخر', style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 6,
            child: items.isEmpty
                ? Center(child: Text(recv ? 'لا توجد وصولات في هذه الفترة.' : 'لا توجد تسديدات في هذه الفترة.', style: TextStyle(color: context.cTextSub)))
                : ListView.separated(itemCount: items.length, separatorBuilder: (_, __) => const SizedBox(height: 8), itemBuilder: (_, i) => _card(context, items[i], recv, cur?['id'] == items[i]['id'])),
          ),
          const SizedBox(width: 12),
          Expanded(flex: 5, child: cur == null ? DCard(child: SizedBox(height: 200, child: Center(child: Text('اختر سجلاً لعرض تفاصيله.', style: TextStyle(color: context.cTextSub))))) : _details(context, act, d, cur, recv)),
        ]),
      ),
    ]);
  }

  Widget _card(BuildContext c, Map<String, dynamic> e, bool recv, bool sel) => DCard(
        selected: sel,
        onTap: () => setState(() => _sel = '${e['id']}'),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(recv ? 'وصل ${'${e['no'] ?? ''}'.isEmpty ? '—' : e['no']}' : '${e['supplier']}', style: const TextStyle(fontWeight: FontWeight.w800)),
                if (!recv) RChip(e['by'] == 'me' ? 'أنا' : 'الحسابات', DiwanColors.goldDark),
                if (!recv && numOf(e['disc']) > 0) RChip('خصم ${fmtNum(numOf(e['disc']))}', DiwanColors.success),
                if (e['stmt'] == true) const RChip('استُلم الكشف', DiwanColors.success),
              ]),
              const SizedBox(height: 3),
              Text('${dmy(e['date'])}${!recv && '${e['no'] ?? ''}'.isNotEmpty ? ' • وصل/قيد ${e['no']}' : ''}${'${e['note'] ?? ''}'.isNotEmpty ? ' • ${e['note']}' : ''}', style: TextStyle(color: c.cTextSub, fontSize: 12)),
            ]),
          ),
          Directionality(textDirection: TextDirection.ltr, child: Text(fmtNum(numOf(recv ? e['amount'] : e['gross'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
        ]),
      );

  Widget _details(BuildContext c, LedgerActions act, PurchData d, Map<String, dynamic> e, bool recv) {
    Widget kv(String k, String v) => Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Text(k, style: TextStyle(color: c.cTextSub)), const Spacer(), Directionality(textDirection: TextDirection.ltr, child: Text(v, style: const TextStyle(fontWeight: FontWeight.w700)))]));
    return SingleChildScrollView(child: DCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(recv ? 'وصل ${e['no'] ?? '—'}' : '${e['supplier']}', style: ruqaa(size: 22, color: c.cTitle)),
        Text('${dmy(e['date'])}${!recv ? ' • ${e['by'] == 'me' ? 'سدّدتُ أنا' : 'سدّدت الحسابات'}' : ''}', style: TextStyle(color: c.cTextSub)),
        const Divider(height: 22),
        if (recv)
          kv('المبلغ', '${fmtNum(numOf(e['amount']))} د.ع')
        else ...[
          kv('المسدَّد (قبل الخصم)', '${fmtNum(numOf(e['gross']))} د.ع'),
          kv('الخصم${'${e['pct'] ?? ''}'.isNotEmpty ? ' (${e['pct']}%)' : ''}', '${fmtNum(numOf(e['disc']))} د.ع'),
          kv('الصافي المدفوع', '${fmtNum(numOf(e['gross']) - numOf(e['disc']))} د.ع'),
          if ('${e['no'] ?? ''}'.isNotEmpty) kv('الوصل / القيد', '${e['no']}'),
        ],
        if ('${e['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('ملاحظات: ${e['note']}')),
        const Divider(height: 22),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)), onPressed: () => recv ? showReceiptForm(context, act, ev: e) : showPaymentForm(context, act, d, ev: e), icon: const Icon(LucideIcons.pencil, size: 16), label: const Text('تعديل')),
          if (!recv) OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => act.togglePay('${e['id']}'), child: Text(e['stmt'] == true ? 'إلغاء علامة الكشف' : 'استلمتُ الكشف')),
          OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger, minimumSize: const Size(0, 40)), onPressed: () => act.deletePay('${e['id']}'), icon: const Icon(LucideIcons.trash2, size: 16), label: const Text('حذف')),
        ]),
      ]),
    ));
  }
}

// ---------------------------------------------------------------------------------------------
// أرصدة المذاخر (تقديرية)
// ---------------------------------------------------------------------------------------------
class _BalSec extends ConsumerWidget {
  const _BalSec();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(purchProvider).value;
    if (d == null) return const SizedBox.shrink();
    final arr = LedgerActions(ref, context).balances();
    final total = arr.fold<num>(0, (s, x) => s + numOf(x['bal']));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(context, 'المتبقي على المذاخر (تقديري)', '${fmtNum(total)} د.ع', sub: 'يعتمد على التسديدات التي سجّلتها؛ سجّل التسديدات ليصبح الرصيد أدق.'),
      const SizedBox(height: 10),
      Expanded(
        child: arr.isEmpty
            ? Center(child: Text('لا توجد مشتريات مسجّلة.', style: TextStyle(color: context.cTextSub)))
            : ListView.separated(
                itemCount: arr.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final x = arr[i];
                  final bal = numOf(x['bal']);
                  return DCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [Text('${x['name']}', style: const TextStyle(fontWeight: FontWeight.w800)), if (numOf(x['disc']) > 0) RChip('خصم ${fmtNum(numOf(x['disc']))}', DiwanColors.success)]),
                          const SizedBox(height: 3),
                          Text('مشتريات ${fmtNum(numOf(x['buy']))} − مردود ${fmtNum(numOf(x['ret']))} − مسدَّد ${fmtNum(numOf(x['paid']))}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                        ]),
                      ),
                      Directionality(textDirection: TextDirection.ltr, child: Text(fmtNum(bal), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: bal > 0 ? DiwanColors.goldDark : DiwanColors.success))),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}
