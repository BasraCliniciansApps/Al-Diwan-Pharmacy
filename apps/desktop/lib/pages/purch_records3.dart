import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'csv_out.dart';
import 'ledger_actions.dart';
import 'ledger_forms.dart';
import 'ledger_forms3.dart';
import 'purch_actions.dart' show todayIso;
import 'purch_data.dart';
import 'purch_log.dart' show dmy;
import 'purch_records.dart' show RChip, sumCard;

final _monthRe = RegExp(r'^\d{4}-\d{2}$');
final _yearRe = RegExp(r'^\d{4}$');

ButtonStyle _navy() => FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40));
ButtonStyle _goldBtn() => FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44));
ButtonStyle _out() => OutlinedButton.styleFrom(minimumSize: const Size(0, 40));
ButtonStyle _danger() => OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger, minimumSize: const Size(0, 40));

/// شريط اختيار الفترة (شهر/سنة/الكل) المشترك بين سجل البونص والمناقلة.
class PeriodBar extends StatefulWidget {
  const PeriodBar({super.key, required this.type, required this.month, required this.year, required this.onChanged});
  final String type, month, year;
  final void Function(String type, String month, String year) onChanged;
  @override
  State<PeriodBar> createState() => _PeriodBarState();
}

class _PeriodBarState extends State<PeriodBar> {
  late final _m = TextEditingController(text: widget.month);
  late final _y = TextEditingController(text: widget.year);
  @override
  void dispose() {
    _m.dispose();
    _y.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 120,
          child: DropdownButtonFormField<String>(
            initialValue: widget.type,
            decoration: const InputDecoration(labelText: 'الفترة', isDense: true),
            items: const [DropdownMenuItem(value: 'month', child: Text('شهر')), DropdownMenuItem(value: 'year', child: Text('سنة')), DropdownMenuItem(value: 'all', child: Text('الكل'))],
            onChanged: (v) => widget.onChanged(v ?? 'month', widget.month, widget.year),
          ),
        ),
        if (widget.type == 'month') SizedBox(width: 130, child: TextField(controller: _m, textDirection: TextDirection.ltr, onChanged: (v) => widget.onChanged('month', v.trim(), widget.year), decoration: const InputDecoration(labelText: 'الشهر (2026-12)', isDense: true))),
        if (widget.type == 'year') SizedBox(width: 100, child: TextField(controller: _y, textDirection: TextDirection.ltr, onChanged: (v) => widget.onChanged('year', widget.month, v.trim()), decoration: const InputDecoration(labelText: 'السنة', isDense: true))),
      ]);
}

bool _periodOk(String type, String month, String year) => type == 'all' || (type == 'month' ? _monthRe.hasMatch(month) : _yearRe.hasMatch(year));

Widget _supDrop(BuildContext c, List<String> names, String v, ValueChanged<String> on, {String all = 'كل المذاخر', String label = 'المذخر'}) => SizedBox(
      width: 190,
      child: DropdownButtonFormField<String>(
        initialValue: v,
        isExpanded: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [DropdownMenuItem(value: '', child: Text(all)), for (final n in names) DropdownMenuItem(value: n, child: Text(n, overflow: TextOverflow.ellipsis))],
        onChanged: (x) => on(x ?? ''),
      ),
    );

Widget _kv(BuildContext c, String k, String v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [Text(k, style: TextStyle(color: c.cTextSub)), const Spacer(), Directionality(textDirection: TextDirection.ltr, child: Text(v, style: const TextStyle(fontWeight: FontWeight.w700)))]),
    );

Widget _emptyDetails(BuildContext c, String t) => DCard(child: SizedBox(height: 200, child: Center(child: Text(t, style: TextStyle(color: c.cTextSub)))));

String _monthLabelOf(String m) => m.length >= 7 ? '${m.substring(5, 7)}/${m.substring(0, 4)}' : m;

// ---------------------------------------------------------------------------------------------
// سجل البونص
// ---------------------------------------------------------------------------------------------
class BonusSec extends ConsumerStatefulWidget {
  const BonusSec({super.key});
  @override
  ConsumerState<BonusSec> createState() => _BonusSecState();
}

class _BonusSecState extends ConsumerState<BonusSec> {
  String _type = 'month', _sup = '';
  String _month = todayIso().substring(0, 7), _year = todayIso().substring(0, 4);
  int _sel = -1;

  Future<void> _edit(LedgerActions act, PurchData d, CatalogState cat, Map<String, dynamic> r) async {
    if (r['xid'] != null) {
      Map<String, dynamic>? ev;
      for (final e in d.ledger) {
        if (e['id'] == r['xid']) ev = e;
      }
      if (ev != null) await showDialog<bool>(context: context, builder: (_) => BonusDialog(act: act, data: d, cat: cat, edit: ev));
      return;
    }
    final bo = r['bo'] == true;
    final v = await showFields(
      context,
      title: '${r['name']}',
      fields: [FSpec('sale', 'سعر البيع الإجمالي لهذا البونص (د.ع)', initial: numOf(r['vSale']) > 0 ? '${numOf(r['vSale']).round()}' : '', kind: FKind.number, ltr: true)],
      info: (_) => '${bo ? 'وارد بونص مستورد' : 'قائمة ${r['no'] ?? ''}'} — ${fmtNum(numOf(r['qty']))} مجاني',
    );
    if (v == null) return;
    await act.editBonusLine('${r['rid']}', (r['li'] as num).toInt(), v['sale'] ?? '');
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final res = _periodOk(_type, _month, _year) ? act.bonus({'type': _type, 'month': _month, 'year': _year, 'sup': _sup}) : null;
    final rows = [for (final r in (res?['rows'] as List? ?? const [])) r as Map<String, dynamic>];
    final months = [for (final r in (res?['months'] as List? ?? const [])) r as Map<String, dynamic>];
    final cur = _sel >= 0 && _sel < rows.length ? rows[_sel] : null;
    String? last;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(context, 'البونص — ${res?['label'] ?? ''}', '${fmtNum(numOf(res?['sale']))} د.ع', sub: 'قيمته بسعر البيع (ربحك المتوقع) • بالكلفة (توفيرك): ${fmtNum(numOf(res?['cost']))} • ${fmtNum(numOf(res?['qty']))} عبوة'),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PeriodBar(
            type: _type,
            month: _month,
            year: _year,
            onChanged: (t, m, y) => setState(() {
              _type = t;
              _month = m;
              _year = y;
              _sel = -1;
            }),
          ),
          _supDrop(context, d.supplierNames, _sup, (v) => setState(() {
                _sup = v;
                _sel = -1;
              })),
          FilledButton.icon(
            style: _goldBtn(),
            onPressed: () => showDialog<bool>(context: context, builder: (_) => BonusDialog(act: act, data: d, cat: cat)),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('بونص مستلم', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 6,
            child: rows.isEmpty
                ? Center(child: Text('لا يوجد بونص في هذه الفترة. أضفه من خانة «بونص» عند إدخال الوارد.', style: TextStyle(color: context.cTextSub)))
                : ListView(children: [
                    if (months.isNotEmpty) ...[
                      DCard(
                        child: Column(children: [
                          for (final m in months)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(children: [
                                Expanded(flex: 2, child: Text(_monthLabelOf('${m['m']}'), style: const TextStyle(fontWeight: FontWeight.w700))),
                                Expanded(child: Text('${fmtNum(numOf(m['n']))} عبوة', style: TextStyle(color: context.cTextSub, fontSize: 12))),
                                Expanded(child: Text('كلفة ${fmtNum(numOf(m['cost']))}', style: TextStyle(color: context.cTextSub, fontSize: 12))),
                                Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerEnd, child: Text(fmtNum(numOf(m['sale'])), style: const TextStyle(fontWeight: FontWeight.w800))))),
                              ]),
                            ),
                        ]),
                      ),
                      const SizedBox(height: 8),
                    ],
                    for (var i = 0; i < rows.length; i++)
                      Builder(builder: (_) {
                        final r = rows[i];
                        final dk = '${r['date'] ?? ''}';
                        final head = dk != last;
                        last = dk;
                        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          if (head) Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 4), child: Text(dk.isEmpty ? 'بلا تاريخ' : dmy(dk), style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700))),
                          DCard(
                            selected: i == _sel,
                            onTap: () => setState(() => _sel = i),
                            child: Row(children: [
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${r['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)))),
                                  const SizedBox(height: 3),
                                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                                    RChip('${fmtNum(numOf(r['qty']))} مجاني', DiwanColors.success),
                                    if (r['xid'] != null) RChip(r['bi'] == true ? 'غير مربوط بقائمة' : 'هدية/عرض', DiwanColors.goldDark),
                                    Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Text('${r['sup'] ?? ''}${'${r['no'] ?? ''}'.isNotEmpty ? ' • قائمة ${r['no']}' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12))),
                                  ]),
                                ]),
                              ),
                              Directionality(textDirection: TextDirection.ltr, child: Text(numOf(r['vSale']) > 0 ? fmtNum(numOf(r['vSale'])) : '—', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                            ]),
                          ),
                          const SizedBox(height: 6),
                        ]);
                      }),
                  ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: cur == null
                ? _emptyDetails(context, 'اختر بونصاً لعرض تفاصيله.')
                : SingleChildScrollView(
                    child: DCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                        Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${cur['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)))),
                        const Divider(height: 20),
                        _kv(context, 'العدد المجاني', fmtNum(numOf(cur['qty']))),
                        _kv(context, 'سعر الشراء', numOf(cur['cost']) > 0 ? fmtNum(numOf(cur['cost'])) : '—'),
                        _kv(context, 'بالكلفة', fmtNum(numOf(cur['vCost']))),
                        _kv(context, 'بسعر البيع', fmtNum(numOf(cur['vSale']))),
                        if ('${cur['sup'] ?? ''}'.isNotEmpty) _kv(context, 'المذخر', '${cur['sup']}'),
                        if (cur['bi'] == true)
                          Padding(padding: const EdgeInsets.only(top: 10), child: Text('بونص مستورد: يُربط أو يُحذف من «ربط البونص».', style: TextStyle(color: context.cTextSub, fontSize: 12)))
                        else ...[
                          const Divider(height: 20),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            FilledButton.icon(style: _navy(), onPressed: () => _edit(act, d, cat, cur), icon: const Icon(LucideIcons.pencil, size: 16), label: Text(cur['xid'] != null ? 'تعديل البونص' : 'تعديل سعر البيع')),
                            if (cur['xid'] != null)
                              OutlinedButton.icon(
                                style: _danger(),
                                onPressed: () async {
                                  final ok = await showDiwanConfirm(context, title: 'حذف هذا البونص؟', message: '${cur['name']}', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
                                  if (ok) await act.deleteBonusRequest('${cur['xid']}');
                                },
                                icon: const Icon(LucideIcons.trash2, size: 16),
                                label: const Text('حذف'),
                              ),
                            if (cur['xid'] == null && cur['bo'] == true)
                              OutlinedButton.icon(
                                style: _danger(),
                                onPressed: () async {
                                  final ok = await showDiwanConfirm(context, title: 'حذف هذا السطر؟', message: 'لا يتأثر المخزن ولا مستحقات المذاخر.', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
                                  if (ok) await act.deleteBonusLine('${cur['rid']}', (cur['li'] as num).toInt());
                                },
                                icon: const Icon(LucideIcons.trash2, size: 16),
                                label: const Text('حذف السطر'),
                              ),
                          ]),
                        ],
                      ]),
                    ),
                  ),
          ),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------
// ربط البونص
// ---------------------------------------------------------------------------------------------
class BlinkSec extends ConsumerStatefulWidget {
  const BlinkSec({super.key});
  @override
  ConsumerState<BlinkSec> createState() => _BlinkSecState();
}

class _BlinkSecState extends ConsumerState<BlinkSec> {
  String _st = 'unlinked', _sup = '', _q = '';

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    if (d == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final res = act.blink({'st': _st, 'sup': _sup, 'q': _q});
    final rows = [for (final r in (res?['rows'] as List? ?? const [])) r as Map<String, dynamic>];
    final reps = [for (final r in (res?['reps'] as List? ?? const [])) '$r'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(context, 'سجل ربط البونص', fmtNum(numOf(res?['unlinked'])), sub: 'بدون ربط من أصل ${fmtNum(numOf(res?['total']))} • المربوط ${fmtNum(numOf(res?['total']) - numOf(res?['unlinked']))}'),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'unlinked', label: Text('بدون ربط')), ButtonSegment(value: 'linked', label: Text('المربوط')), ButtonSegment(value: 'all', label: Text('الكل'))],
            selected: {_st},
            onSelectionChanged: (s) => setState(() => _st = s.first),
          ),
          _supDrop(context, d.supplierNames, _sup, (v) => setState(() => _sup = v)),
          SizedBox(width: 220, child: TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(labelText: 'بحث بالاسم', isDense: true, prefixIcon: Icon(LucideIcons.search, size: 16)))),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text('لا يوجد بونص مستورد بهذه الحالة.', style: TextStyle(color: context.cTextSub)))
            : ListView.separated(
                itemCount: rows.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final e = rows[i];
                  final linked = '${e['linkRid'] ?? ''}'.isNotEmpty || '${e['rep'] ?? ''}'.isNotEmpty;
                  return DCard(
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${e['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)))),
                          const SizedBox(height: 3),
                          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                            RChip('${fmtNum(numOf(e['qty']))} مجاني', DiwanColors.success),
                            if ('${e['linkRid'] ?? ''}'.isNotEmpty)
                              RChip('قائمة ${e['linkNo'] ?? ''}', DiwanColors.navy)
                            else if ('${e['rep'] ?? ''}'.isNotEmpty)
                              RChip('هدية مندوب: ${e['rep']}', DiwanColors.goldDark)
                            else
                              const RChip('بدون ربط', DiwanColors.danger),
                            Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Text('${'${e['supplier'] ?? ''}'.isEmpty ? 'بدون مذخر' : e['supplier']}${'${e['date'] ?? ''}'.isNotEmpty ? ' • استُلم ${dmy(e['date'])}' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12))),
                          ]),
                        ]),
                      ),
                      Wrap(spacing: 8, children: [
                        FilledButton(style: _navy(), onPressed: () => showDialog<bool>(context: context, builder: (_) => BlinkDialog(act: act, row: e, reps: reps)), child: Text(linked ? 'تغيير الربط' : 'ربط')),
                        if (linked)
                          OutlinedButton(
                            style: _out(),
                            onPressed: () async {
                              final ok = await showDiwanConfirm(context, title: 'إلغاء ربط هذا البونص؟', message: '${e['name']}', confirmLabel: 'إلغاء الربط', cancelLabel: 'رجوع');
                              if (ok) await act.blinkUnlink('${e['id']}');
                            },
                            child: const Text('إلغاء الربط'),
                          ),
                        OutlinedButton(
                          style: _danger(),
                          onPressed: () async {
                            final ok = await showDiwanConfirm(context, title: 'حذف هذا البونص؟', message: '${e['name']}', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
                            if (ok) await act.blinkDelete('${e['id']}');
                          },
                          child: const Text('حذف'),
                        ),
                      ]),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------
// توحيد الوارد
// ---------------------------------------------------------------------------------------------
class UnifySec extends ConsumerStatefulWidget {
  const UnifySec({super.key});
  @override
  ConsumerState<UnifySec> createState() => _UnifySecState();
}

class _UnifySecState extends ConsumerState<UnifySec> {
  String _st = 'todo', _q = '';
  int _limit = 200;
  final Set<String> _sel = {};
  bool _busy = false;
  String _memoKey = '';
  Map<String, dynamic>? _memo;

  Future<void> _apply(LedgerActions act, CatalogState cat) async {
    final keys = _sel.toList();
    final p = await pickStockItem(context, cat, title: 'توحيد ${fmtNum(keys.length)} مادة', hint: 'اختر مادة المخزن التي تُوحَّد عليها أسماء الوارد المحددة. لا تتغير أسعار الفواتير.');
    if (p == null || !mounted) return;
    setState(() => _busy = true);
    final info = await act.unifyApply(keys, '${p['id']}');
    if (!mounted) return;
    setState(() => _busy = false);
    if (info == null) return;
    _sel.clear();
    final sk = numOf(info['skipped']).toInt();
    await showDiwanConfirm(
      context,
      title: 'تم التوحيد',
      message: '${fmtNum(numOf(info['nSel']))} مادة ← «${info['name']}» (${fmtNum(numOf(info['nRecs']))} فاتورة)${sk > 0 ? '\nتُرك ${fmtNum(sk)} سطر مرتبط بمادة أخرى أُضيفت كميته لها، لتجنّب خطأ المخزن عند إلغائه. لدمج المادتين استخدم «ضم» من سجل الأدوية.' : ''}',
      confirmLabel: 'حسناً',
      cancelLabel: 'إغلاق',
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final key = '${identityHashCode(d)}|$_st|$_q|$_limit';
    if (_memoKey != key) {
      _memo = act.unifyRows({'st': _st, 'q': _q, 'limit': _limit});
      _memoKey = key;
    }
    final res = _memo;
    final rows = [for (final r in (res?['rows'] as List? ?? const [])) r as Map<String, dynamic>];
    final shown = numOf(res?['shown']).toInt();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(context, 'سجل توحيد الوارد', fmtNum(numOf(res?['pending'])), sub: 'مادة بحاجة لربط أو توحيد من أصل ${fmtNum(numOf(res?['total']))} • المعروض ${fmtNum(shown)}'),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'todo', label: Text('بحاجة لتوحيد')), ButtonSegment(value: 'ok', label: Text('موحَّدة')), ButtonSegment(value: 'all', label: Text('الكل'))],
            selected: {_st},
            onSelectionChanged: (s) => setState(() {
              _st = s.first;
              _limit = 200;
            }),
          ),
          SizedBox(width: 240, child: TextField(onChanged: (v) => setState(() => _q = v), decoration: const InputDecoration(labelText: 'بحث بالاسم أو الشركة', isDense: true, prefixIcon: Icon(LucideIcons.search, size: 16)))),
          if (_sel.isNotEmpty) ...[
            FilledButton.icon(style: _goldBtn(), onPressed: _busy ? null : () => _apply(act, cat), icon: const Icon(LucideIcons.combine, size: 18), label: Text('توحيد المحدد (${fmtNum(_sel.length)})', style: const TextStyle(fontWeight: FontWeight.w800))),
            OutlinedButton(style: _out(), onPressed: () => setState(_sel.clear), child: const Text('مسح التحديد')),
          ] else
            OutlinedButton(style: _out(), onPressed: () => setState(() => _sel.addAll(rows.map((r) => '${r['key']}'))), child: const Text('تحديد المعروض')),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text('لا توجد مواد بهذه الحالة.', style: TextStyle(color: context.cTextSub)))
            : ListView.separated(
                itemCount: rows.length + (shown > rows.length ? 1 : 0),
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (_, i) {
                  if (i >= rows.length) return Center(child: OutlinedButton(style: _out(), onPressed: () => setState(() => _limit += 200), child: Text('عرض المزيد (${fmtNum(shown - rows.length)})')));
                  final g = rows[i];
                  final key = '${g['key']}';
                  final st = '${g['state']}';
                  return DCard(
                    selected: _sel.contains(key),
                    onTap: () => setState(() => _sel.contains(key) ? _sel.remove(key) : _sel.add(key)),
                    child: Row(children: [
                      Checkbox(value: _sel.contains(key), onChanged: (v) => setState(() => v == true ? _sel.add(key) : _sel.remove(key))),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${g['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)))),
                          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                            if (st == 'ok') RChip('موحَّدة: ${g['prod']}', DiwanColors.success) else RChip(st == 'multi' ? 'مرتبطة بأكثر من مادة' : st == 'part' ? 'ربط جزئي' : 'بدون ربط', DiwanColors.danger),
                            if ('${g['company'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Directionality(textDirection: TextDirection.ltr, child: Text('${g['company']}', style: TextStyle(color: context.cTextSub, fontSize: 12)))),
                          ]),
                        ]),
                      ),
                      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Directionality(textDirection: TextDirection.ltr, child: Text(numOf(g['lastCost']) > 0 ? fmtNum(numOf(g['lastCost'])) : '—', style: const TextStyle(fontWeight: FontWeight.w800))),
                        Text('${fmtNum(numOf(g['n']))} فاتورة', style: TextStyle(color: context.cTextSub, fontSize: 11)),
                      ]),
                    ]),
                  );
                },
              ),
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------------------------
// المناقلة بين الصيدليات
// ---------------------------------------------------------------------------------------------
class XferSec extends ConsumerStatefulWidget {
  const XferSec({super.key});
  @override
  ConsumerState<XferSec> createState() => _XferSecState();
}

class _XferSecState extends ConsumerState<XferSec> {
  String _type = 'month', _ph = '', _sel = '';
  String _month = todayIso().substring(0, 7), _year = todayIso().substring(0, 4);

  Future<void> _addPharmacy(LedgerActions act) async {
    final v = await showFields(context, title: 'إضافة صيدلية', fields: const [FSpec('name', 'اسم الصيدلية')], validate: (v) => (v['name'] ?? '').trim().isEmpty ? 'اكتب الاسم' : null);
    if (v == null) return;
    await act.addPharmacy(v['name']!.trim());
  }

  Future<void> _payment(LedgerActions act, List<String> phs) async {
    if (phs.isEmpty) {
      await showDiwanConfirm(context, title: 'أضف صيدلية أولاً', message: 'لا توجد صيدليات مسجّلة بعد.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      return;
    }
    final v = await showFields(
      context,
      title: 'دفعة بين الصيدليات',
      fields: [
        FSpec('ph', 'الصيدلية', kind: FKind.select, initial: _ph.isNotEmpty ? _ph : phs.first, options: [for (final n in phs) (n, n)]),
        const FSpec('dir', 'نوع الحركة', kind: FKind.select, initial: 'recv', options: [('recv', 'استلمتُ منهم مبلغاً'), ('paid', 'دفعتُ لهم مبلغاً')]),
        const FSpec('amount', 'المبلغ (د.ع)', kind: FKind.number, ltr: true),
        FSpec('date', 'التاريخ', kind: FKind.date, initial: todayIso(), ltr: true),
        const FSpec('note', 'ملاحظات', kind: FKind.multiline),
      ],
      validate: (v) => (double.tryParse(v['amount'] ?? '') ?? 0) > 0 ? null : 'أدخل المبلغ',
    );
    if (v == null) return;
    await act.savePharmPayment(pharmacy: v['ph']!, dir: v['dir']!, amount: v['amount']!, date: v['date']!, note: v['note'] ?? '');
  }

  Future<void> _delete(LedgerActions act, Map<String, dynamic> e) async {
    final ok = await showDiwanConfirm(context, title: 'حذف هذا السجل؟', message: '${e['pharmacy'] ?? ''} — ${fmtNum(numOf(e['amount']))} د.ع', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
    if (!ok || !mounted) return;
    var restore = false;
    if (e['stockApplied'] == true && (e['items'] as List? ?? const []).isNotEmpty) {
      restore = await showDiwanConfirm(context, title: 'عكس أثره على المخزن؟', message: 'أُدخل أثر هذه المناقلة على كميات المخزن عند حفظها. اختر «نعم» لإرجاع الكميات كما كانت.', confirmLabel: 'نعم، اعكس الأثر', cancelLabel: 'لا، احذف السجل فقط');
      if (!mounted) return;
    }
    await act.deleteLedgerEvent('${e['id']}', restoreStock: restore);
    if (mounted) setState(() => _sel = '');
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final res = _periodOk(_type, _month, _year) ? act.xfers({'type': _type, 'month': _month, 'year': _year, 'ph': _ph}) : null;
    final all = [for (final r in (res?['all'] as List? ?? const [])) r as Map<String, dynamic>];
    final phs = [for (final r in (res?['pharmacies'] as List? ?? const [])) '$r'];
    Map<String, dynamic>? cur;
    for (final e in all) {
      if (e['id'] == _sel) cur = e;
    }
    final bal = numOf(res?['bal']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(
        context,
        '${_ph.isNotEmpty ? '$_ph — ' : ''}الصافي ${bal >= 0 ? 'لك' : 'عليك'} (${res?['label'] ?? ''})',
        '${fmtNum(bal.abs())} د.ع',
        sub: 'مُرسل ${fmtNum(numOf(res?['out']))} • مُستلَم ${fmtNum(numOf(res?['inn']))} • دفعات مستلمة ${fmtNum(numOf(res?['recv']))} • مدفوعة ${fmtNum(numOf(res?['paid']))}',
        color: bal >= 0 ? DiwanColors.success : DiwanColors.goldDark,
      ),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PeriodBar(
            type: _type,
            month: _month,
            year: _year,
            onChanged: (t, m, y) => setState(() {
              _type = t;
              _month = m;
              _year = y;
              _sel = '';
            }),
          ),
          _supDrop(context, phs, phs.contains(_ph) ? _ph : '', (v) => setState(() {
                _ph = v;
                _sel = '';
              }), all: 'كل الصيدليات', label: 'الصيدلية'),
          OutlinedButton.icon(style: _out(), onPressed: () => _addPharmacy(act), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('صيدلية')),
          OutlinedButton.icon(style: _out(), onPressed: () => _payment(act, phs), icon: const Icon(LucideIcons.banknote, size: 16), label: const Text('دفعة')),
          FilledButton.icon(
            style: _goldBtn(),
            onPressed: () => showDialog<bool>(context: context, builder: (_) => XferDialog(act: act, cat: cat, pharmacies: phs, pharmacy: _ph)),
            icon: const Icon(LucideIcons.arrowLeftRight, size: 18),
            label: const Text('مناقلة جديدة', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 6,
            child: all.isEmpty
                ? Center(child: Text('لا توجد مناقلات أو دفعات في هذه الفترة.', style: TextStyle(color: context.cTextSub)))
                : ListView.separated(
                    itemCount: all.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final e = all[i];
                      final isOut = e['_t'] == 'x' && e['dir'] == 'out';
                      return DCard(
                        selected: e['id'] == _sel,
                        onTap: () => setState(() => _sel = '${e['id']}'),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [Text('${e['pharmacy'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w800)), RChip('${e['label']}', isOut ? DiwanColors.goldDark : DiwanColors.navy)]),
                              const SizedBox(height: 3),
                              Text('${dmy(e['date'])}${e['items'] != null ? ' • ${(e['items'] as List).length} مادة' : ''}${'${e['note'] ?? ''}'.isNotEmpty ? ' • ${e['note']}' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                            ]),
                          ),
                          Directionality(textDirection: TextDirection.ltr, child: Text(fmtNum(numOf(e['amount'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                        ]),
                      );
                    },
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: cur == null
                ? _emptyDetails(context, 'اختر سجلاً لعرض تفاصيله.')
                : SingleChildScrollView(
                    child: DCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                        Text('${cur['pharmacy'] ?? ''}', style: ruqaa(size: 22, color: context.cTitle)),
                        Text('${dmy(cur['date'])} • ${cur['label']}', style: TextStyle(color: context.cTextSub)),
                        const Divider(height: 22),
                        _kv(context, 'المبلغ', '${fmtNum(numOf(cur['amount']))} د.ع'),
                        for (final l in (cur['items'] as List? ?? const []))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(children: [
                              Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${(l as Map)['name']}', overflow: TextOverflow.ellipsis)))),
                              Text('${fmtNum(numOf(l['qty']))} × ${fmtNum(numOf(l['cost']))}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                            ]),
                          ),
                        if ('${cur['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('ملاحظات: ${cur['note']}')),
                        const Divider(height: 22),
                        OutlinedButton.icon(style: _danger(), onPressed: () => _delete(act, cur!), icon: const Icon(LucideIcons.trash2, size: 16), label: const Text('حذف')),
                      ]),
                    ),
                  ),
          ),
        ]),
      ),
    ]);
  }
}

// =============================================================================================
// الدفعة 4: المنتهي والتالف
// =============================================================================================
Widget _tbl(BuildContext c, List<String> heads, List<List<String>> rows, {List<int>? flex, Set<int> boldRows = const {}}) {
  final fl = flex ?? [for (final _ in heads) 1];
  Widget cell(String t, int i, {bool head = false, bool bold = false}) => Expanded(
        flex: fl[i],
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
          child: Text(t, style: TextStyle(fontSize: 13, fontWeight: head || bold ? FontWeight.w800 : FontWeight.w500, color: head ? c.cTextSub : null), overflow: TextOverflow.ellipsis),
        ),
      );
  return Column(children: [
    Row(children: [for (var i = 0; i < heads.length; i++) cell(heads[i], i, head: true)]),
    const Divider(height: 1),
    for (var r = 0; r < rows.length; r++) ...[
      Row(children: [for (var i = 0; i < heads.length; i++) cell(rows[r][i], i, bold: boldRows.contains(r))]),
      const Divider(height: 1),
    ],
  ]);
}

class ExpSec extends ConsumerStatefulWidget {
  const ExpSec({super.key});
  @override
  ConsumerState<ExpSec> createState() => _ExpSecState();
}

class _ExpSecState extends ConsumerState<ExpSec> {
  String _type = 'month', _why = '', _sel = '';
  String _month = todayIso().substring(0, 7), _year = todayIso().substring(0, 4);

  Future<void> _delete(LedgerActions act, Map<String, dynamic> e) async {
    final ok = await showDiwanConfirm(context, title: 'حذف هذا السجل؟', message: '${e['reason'] ?? ''} — ${fmtNum(numOf(e['amount']))} د.ع', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true);
    if (!ok || !mounted) return;
    var restore = false;
    if (e['stockApplied'] == true && (e['items'] as List? ?? const []).isNotEmpty) {
      restore = await showDiwanConfirm(context, title: 'إرجاع الكميات إلى المخزن؟', message: 'أُنقصت كميات هذه المواد من المخزن عند الحفظ. اختر «نعم» لإرجاعها، أو «لا» لحذف السجل فقط.', confirmLabel: 'نعم، أرجِع', cancelLabel: 'لا');
      if (!mounted) return;
    }
    await act.deleteLedgerEvent('${e['id']}', restoreStock: restore);
    if (mounted) setState(() => _sel = '');
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final res = _periodOk(_type, _month, _year) ? act.expired({'type': _type, 'month': _month, 'year': _year, 'why': _why}) : null;
    final rows = [for (final r in (res?['rows'] as List? ?? const [])) r as Map<String, dynamic>];
    Map<String, dynamic>? cur;
    for (final e in rows) {
      if (e['id'] == _sel) cur = e;
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(context, 'خسارة المنتهي والتالف — ${res?['label'] ?? ''}', '${fmtNum(numOf(res?['total']))} د.ع',
          sub: '${fmtNum(numOf(res?['qty']))} عبوة • ${fmtNum(numOf(res?['count']))} سجل (بسعر الشراء)', color: DiwanColors.goldDark),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          PeriodBar(
            type: _type,
            month: _month,
            year: _year,
            onChanged: (t, m, y) => setState(() {
              _type = t;
              _month = m;
              _year = y;
              _sel = '';
            }),
          ),
          SizedBox(
            width: 170,
            child: DropdownButtonFormField<String>(
              initialValue: _why,
              decoration: const InputDecoration(labelText: 'السبب', isDense: true),
              items: [const DropdownMenuItem(value: '', child: Text('كل الأسباب')), for (final r in expReasons) DropdownMenuItem(value: r, child: Text(r))],
              onChanged: (v) => setState(() {
                _why = v ?? '';
                _sel = '';
              }),
            ),
          ),
          FilledButton.icon(
            style: _goldBtn(),
            onPressed: () => showDialog<bool>(context: context, builder: (_) => ExpDialog(act: act, cat: cat)),
            icon: const Icon(LucideIcons.plus, size: 18),
            label: const Text('منتهي / تالف', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          OutlinedButton.icon(
            style: _out(),
            onPressed: () => DiwanBusy.instance.run(() async {
              final out = <List<Object?>>[
                ['التاريخ', 'المادة', 'السبب', 'العدد', 'النفاذ', 'سعر المفرد', 'المجموع', 'ملاحظات']
              ];
              for (final e in rows) {
                for (final l in (e['items'] as List? ?? const [])) {
                  final m = l as Map;
                  out.add([e['date'], '${m['name'] ?? ''}${m['unit'] == 'part' ? ' (أجزاء)' : ''}', e['reason'] ?? '', m['unit'] == 'part' ? '${m['qty']} جزء' : m['qty'], m['expiry'] ?? '', m['cost'], numOf(m['qty']) * numOf(m['cost']), e['note'] ?? '']);
                }
              }
              out.add(['المجموع', '', '', '', '', '', numOf(res?['total']), '']);
              await saveCsv('expired-${_type == 'month' ? _month : _type == 'year' ? _year : 'all'}', out);
            }),
            icon: const Icon(LucideIcons.fileDown, size: 16),
            label: const Text('CSV'),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            flex: 6,
            child: rows.isEmpty
                ? Center(child: Text('لا توجد سجلات في هذه الفترة.', style: TextStyle(color: context.cTextSub)))
                : ListView(children: [
                    if ((res?['months'] as List? ?? const []).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: DCard(
                          child: _tbl(context, const ['الشهر', 'العدد', 'الخسارة'], [for (final m in res!['months'] as List) [(m as Map)['label'] as String, fmtNum(numOf(m['n'])), fmtNum(numOf(m['amount']))]]),
                        ),
                      ),
                    for (final e in rows)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: DCard(
                          selected: e['id'] == _sel,
                          onTap: () => setState(() => _sel = '${e['id']}'),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text((e['names'] as List).take(2).join('، ') + ((e['names'] as List).length > 2 ? ' …' : ''), overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)))),
                                const SizedBox(height: 3),
                                Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                                  RChip('${e['reason'] ?? ''}', DiwanColors.goldDark),
                                  Text('${dmy(e['date'])} • ${(e['items'] as List? ?? const []).length} مادة', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                                ]),
                              ]),
                            ),
                            Directionality(textDirection: TextDirection.ltr, child: Text(fmtNum(numOf(e['amount'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                          ]),
                        ),
                      ),
                  ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: cur == null
                ? _emptyDetails(context, 'اختر سجلاً لعرض تفاصيله.')
                : SingleChildScrollView(
                    child: DCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                        Text('${cur['reason'] ?? ''}', style: ruqaa(size: 22, color: context.cTitle)),
                        Text(dmy(cur['date']), style: TextStyle(color: context.cTextSub)),
                        const Divider(height: 22),
                        _kv(context, 'الخسارة', '${fmtNum(numOf(cur['amount']))} د.ع'),
                        for (final l in (cur['items'] as List? ?? const []))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(children: [
                              Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${(l as Map)['name']}', overflow: TextOverflow.ellipsis)))),
                              Text('${fmtNum(numOf(l['qty']))} × ${fmtNum(numOf(l['cost']))}${'${l['expiry'] ?? ''}'.isNotEmpty ? ' • ${l['expiry']}' : ''}', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                            ]),
                          ),
                        if ('${cur['note'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('ملاحظات: ${cur['note']}')),
                        const Divider(height: 22),
                        OutlinedButton.icon(style: _danger(), onPressed: () => _delete(act, cur!), icon: const Icon(LucideIcons.trash2, size: 16), label: const Text('حذف')),
                      ]),
                    ),
                  ),
          ),
        ]),
      ),
    ]);
  }
}

// =============================================================================================
// الدفعة 4: الملخص المالي السنوي (للمالك فقط)
// =============================================================================================
final Map<String, List<Map<String, dynamic>>> _billsCache = {};

class SumSec extends ConsumerStatefulWidget {
  const SumSec({super.key});
  @override
  ConsumerState<SumSec> createState() => _SumSecState();
}

class _SumSecState extends ConsumerState<SumSec> {
  String _year = todayIso().substring(0, 4);
  bool _loading = false;
  String _key = '';
  Map<String, dynamic>? _res;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _ensure());
  }

  /// فواتير السنة كلها لازمة لحساب «الربح الفعلي» (كما في الويب).
  Future<void> _ensure() async {
    if (!_yearRe.hasMatch(_year) || _billsCache.containsKey(_year) || _loading) return;
    final y = _year;
    setState(() => _loading = true);
    try {
      await DiwanBusy.instance.run(() async {
        final docs = await ref.read(restProvider).queryDocs('pharmacy_invoices', gteField: 'date', gteValue: '$y-01-01', limit: 20000);
        _billsCache[y] = [
          for (final b in docs)
            if ('${b['date']}'.startsWith('$y-'))
              {
                'id': b['id'] ?? b['_id'],
                'issued': b['issued'],
                'cancelled': b['cancelled'],
                'date': b['date'],
                'discount': b['discount'],
                'items': [for (final it in (b['items'] as List? ?? const [])) {'qty': (it as Map)['qty'], 'price': it['price'], 'cost': it['cost']}],
              }
        ];
      });
    } catch (_) {
      if (mounted) {
        await showDiwanConfirm(context, title: 'تعذّر تحميل فواتير السنة', message: 'الربح الفعلي المعروض قد يكون ناقصاً. تحقق من الاتصال بالإنترنت.', confirmLabel: 'حسناً', cancelLabel: 'إغلاق');
      }
      _billsCache[y] = const [];
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save(LedgerActions act, String k, Object? v) async {
    await act.saveFinField(int.parse(_year), k, v);
    _key = '';
  }

  Widget _field(LedgerActions act, String k, String label, Object? cur, {String hint = '', double w = 170}) => SizedBox(
        width: w,
        child: TextField(
          key: ValueKey('$_year$k$cur'),
          controller: TextEditingController(text: cur == null ? '' : '$cur'),
          keyboardType: TextInputType.number,
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: label, hintText: hint, isDense: true),
          onSubmitted: (v) {
            final t = v.trim().replaceAll(',', '');
            if (t.isNotEmpty && double.tryParse(t) == null) return;
            _save(act, k, t.isEmpty ? '' : double.parse(t));
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null || user == null) return const SizedBox.shrink();
    if (!user.isOwner) return Center(child: Text('الملخص المالي متاح للمالك فقط.', style: TextStyle(color: context.cTextSub)));
    final act = LedgerActions(ref, context);
    final bills = _billsCache[_year] ?? const <Map<String, dynamic>>[];
    final k = '${identityHashCode(d)}|${identityHashCode(cat)}|$_year|${bills.length}';
    if (_key != k && _yearRe.hasMatch(_year)) {
      _res = act.summary({'year': int.parse(_year), 'bills': bills});
      _key = k;
    }
    final res = _yearRe.hasMatch(_year) ? _res : null;
    final C = (res?['C'] as Map?)?.cast<String, dynamic>() ?? const {};
    final y = (C['y'] as Map?)?.cast<String, dynamic>() ?? const {};
    final T = (res?['T'] as Map?)?.cast<String, dynamic>() ?? const {};
    final months = [for (final m in (res?['months'] as List? ?? const [])) m as Map<String, dynamic>];
    final m = numOf(C['m']);
    final profit = numOf(C['profit']);
    final growth = numOf(C['growth']);
    String f(num v) => fmtNum(v.round());
    Color col(num v) => v > 0 ? DiwanColors.success : (v < 0 ? DiwanColors.danger : context.cTextSub);
    String arrow(num v) => v > 0 ? '▲' : (v < 0 ? '▼' : '■');
    return ListView(children: [
      IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(child: sumCard(context, 'الطلبيات الصافية', f(numOf(C['P'])))),
        const SizedBox(width: 10),
        Expanded(child: sumCard(context, 'المقبوض من الحسابات', f(numOf(C['R'])))),
        const SizedBox(width: 10),
        Expanded(child: sumCard(context, 'كلفة البضاعة المباعة', f(numOf(C['cogs'])))),
        const SizedBox(width: 10),
        Expanded(child: sumCard(context, 'الربح', '${arrow(profit)} ${f(profit)}', sub: 'النسبة ${(numOf(C['pct']) * 100).toStringAsFixed(2)}٪', color: col(profit))),
      ])),
      const SizedBox(height: 10),
      DCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 110,
              child: TextField(
                controller: TextEditingController(text: _year),
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'السنة', isDense: true),
                onChanged: (v) {
                  setState(() => _year = v.trim());
                  _ensure();
                },
              ),
            ),
            _field(act, 'margin', 'هامش الربح %', res?['margin'], w: 130),
            _field(act, 'opening', 'الرصيد السابق (بسعر البيع)', y['opening'], hint: f(numOf(C['opening'])), w: 230),
            _field(act, 'closing', 'مبلغ الجرد الأخير (بسعر البيع)', y['closing'], hint: f(numOf(C['autoClosing'])), w: 250),
            OutlinedButton.icon(
              style: _out(),
              onPressed: res == null
                  ? null
                  : () => DiwanBusy.instance.run(() async {
                        final out = <List<Object?>>[
                          ['الشهر', 'الطلبيات الصافية', 'المقبوض من الحسابات', 'مردود غير مقطوع', 'مرسل لصيدلية أخرى', 'منتهي/تالف', 'بونص', 'المسدد', 'خصم التسديد']
                        ];
                        for (final x in months) {
                          out.add([x['label'], x['ord'], x['recv'], x['unrec'], x['xfer'], x['exp'], x['bonus'], x['paid'], x['disc']]);
                        }
                        out.add(['المجموع', T['ord'], T['recv'], T['unrec'], T['xfer'], T['exp'], T['bonus'], T['paid'], T['disc']]);
                        out.add([]);
                        out.add(['نتائج السنة — طريقة الجرد']);
                        out.add(['الرصيد السابق بسعر البيع', C['opening']]);
                        out.add(['هامش الربح %', m * 100]);
                        out.add(['الطلبيات الصافية', C['P']]);
                        out.add(['مبلغ الجرد الأخير بسعر البيع', C['closing']]);
                        out.add(['كلفة البضاعة المباعة', C['cogs'] == null ? 0 : numOf(C['cogs']).round()]);
                        out.add(['المقبوض من الحسابات', C['R']]);
                        out.add(['الربح', profit.round()]);
                        out.add(['نسبة الربح %', (numOf(C['pct']) * 100).toStringAsFixed(2)]);
                        out.add([]);
                        out.add(['الربح الفعلي من فواتير البيع', numOf(T['profitB']).round()]);
                        await saveCsv('financial-summary-$_year', out);
                      }),
              icon: const Icon(LucideIcons.fileDown, size: 16),
              label: const Text('CSV'),
            ),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 18, children: [
            for (final (key, label) in const [('incUnrec', 'احتساب المردود غير المقطوع'), ('incXfer', 'احتساب المرسل لصيدليات أخرى'), ('incDisc', 'إضافة خصومات التسديد')])
              SizedBox(
                width: 290,
                child: SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(label), value: y[key] == true, onChanged: (v) => _save(act, key, v)),
              ),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      DCard(
        padding: const EdgeInsets.all(12),
        child: _tbl(
          context,
          const ['الشهر', 'الطلبيات الصافية', 'المقبوض', 'غير مقطوع', 'مرسل', 'تالف', 'بونص'],
          [
            for (final x in months) [x['label'] as String, f(numOf(x['ord'])), f(numOf(x['recv'])), f(numOf(x['unrec'])), f(numOf(x['xfer'])), f(numOf(x['exp'])), f(numOf(x['bonus']))],
            ['المجموع', f(numOf(T['ord'])), f(numOf(T['recv'])), f(numOf(T['unrec'])), f(numOf(T['xfer'])), f(numOf(T['exp'])), f(numOf(T['bonus']))],
          ],
          flex: const [2, 3, 3, 2, 2, 2, 2],
          boldRows: {months.length},
        ),
      ),
      const SizedBox(height: 10),
      DCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('نتائج السنة — طريقة الجرد', style: ruqaa(size: 20, color: context.cTitle)),
          const SizedBox(height: 6),
          _kv(context, 'الرصيد السابق (بسعر البيع) ÷ (1 + ${(m * 100).toStringAsFixed(0)}٪) = بالكلفة', f(numOf(C['openCost']))),
          _kv(context, '+ الطلبيات الصافية (المشتريات)', f(numOf(C['P']))),
          _kv(context, '− مبلغ الجرد الأخير ÷ (1 + ${(m * 100).toStringAsFixed(0)}٪) = بالكلفة', f(numOf(C['closeCost']))),
          _kv(context, 'كلفة البضاعة المباعة${y['incUnrec'] == true || y['incXfer'] == true ? ' (بعد التعديلات)' : ''}', f(numOf(C['cogs']))),
          _kv(context, 'المقبوض من الحسابات (الإيراد)${y['incDisc'] == true ? ' + خصومات التسديد ${f(numOf(C['disc']))}' : ''}', f(numOf(C['R']) + (y['incDisc'] == true ? numOf(C['disc']) : 0))),
          _kv(context, 'الربح', '${arrow(profit)} ${f(profit)}'),
          _kv(context, 'مقدار النمو في المخزون (بالكلفة)', '${arrow(growth)} ${f(growth)}'),
          _kv(context, 'نسبة النمو', '${(numOf(C['growthPct']) * 100).toStringAsFixed(1)}٪'),
        ]),
      ),
      const SizedBox(height: 10),
      DCard(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('الربح الفعلي من فواتير البيع المسجّلة في البرنامج', style: ruqaa(size: 20, color: context.cTitle)),
          const SizedBox(height: 6),
          if (_loading) Text('جارٍ تحميل فواتير السنة…', style: TextStyle(color: context.cTextSub)),
          _kv(context, 'عدد الفواتير الصادرة', fmtNum(numOf(res?['cnt']))),
          _kv(context, 'إجمالي المبيعات', f(numOf(res?['revB']))),
          _kv(context, 'الربح الفعلي', f(numOf(T['profitB']))),
          if (numOf(res?['miss']) > 0) Text('${fmtNum(numOf(res?['miss']))} سطر بلا سعر شراء محفوظ لم يدخل في الحساب.', style: TextStyle(color: context.cTextSub, fontSize: 12)),
        ]),
      ),
    ]);
  }
}

// =============================================================================================
// الدفعة 4: مسحوبات المواد (تقرير للقراءة فقط من سجل الوارد)
// =============================================================================================
class PullSec extends ConsumerStatefulWidget {
  const PullSec({super.key});
  @override
  ConsumerState<PullSec> createState() => _PullSecState();
}

class _PullSecState extends ConsumerState<PullSec> {
  String _brand = '', _year = '';
  Set<Object?> _sel = {};
  bool _yearInit = false;

  Future<void> _pickItems(List<Map<String, dynamic>> items) async {
    final cur = {..._sel};
    final r = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('اختيار المواد'),
            content: SizedBox(
              width: 520,
              height: 420,
              child: Column(children: [
                Row(children: [
                  TextButton(onPressed: () => set(() => cur.addAll([for (final i in items) i['pid']])), child: const Text('تحديد الكل')),
                  TextButton(onPressed: () => set(cur.clear), child: const Text('إلغاء التحديد')),
                ]),
                Expanded(
                  child: ListView(children: [
                    for (final i in items)
                      CheckboxListTile(
                        dense: true,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: cur.contains(i['pid']),
                        onChanged: (v) => set(() => v == true ? cur.add(i['pid']) : cur.remove(i['pid'])),
                        title: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${i['name']}', overflow: TextOverflow.ellipsis))),
                      ),
                  ]),
                ),
              ]),
            ),
            actions: [
              FilledButton(style: _navy(), onPressed: () => Navigator.pop(ctx, cur), child: const Text('تم')),
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ],
          ),
        ),
      ),
    );
    if (r != null) setState(() => _sel = r);
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchProvider).value;
    final cat = ref.watch(catalogProvider).value;
    if (d == null || cat == null) return const SizedBox.shrink();
    final act = LedgerActions(ref, context);
    final init = act.pullInit();
    final brands = [for (final b in (init['brands'] as List? ?? const [])) '$b'];
    final years = [for (final b in (init['years'] as List? ?? const [])) '$b'];
    if (!_yearInit && years.isNotEmpty) {
      _yearInit = true;
      final ty = todayIso().substring(0, 4);
      _year = years.contains(ty) ? ty : years.first;
    }
    if (Platform.environment['DIWAN_PULLDEMO'] == '1' && _brand.isEmpty && brands.isNotEmpty) {
      _brand = brands.first;
      _sel = {for (final i in act.pullItems(_brand)) i['pid']};
    }
    final items = _brand.isEmpty ? const <Map<String, dynamic>>[] : act.pullItems(_brand);
    final rows = _brand.isEmpty || _sel.isEmpty ? const <Map<String, dynamic>>[] : act.pullRows(_brand, _sel.toList(), _year);
    final total = rows.fold<num>(0, (s, r) => s + numOf(r['qty']));
    final body = <List<String>>[];
    final bold = <int>{};
    String? curName;
    num sub = 0;
    void flush() {
      if (curName != null) {
        bold.add(body.length);
        body.add(['مجموع $curName', '', '', '', fmtNum(sub)]);
      }
    }

    for (final r in rows) {
      if (curName != null && curName != '${r['name']}') {
        flush();
        sub = 0;
      }
      curName = '${r['name']}';
      sub += numOf(r['qty']);
      body.add(['${r['name']}', '${r['sup']}', dmy(r['date']), '${r['no'] ?? ''}', fmtNum(numOf(r['qty']))]);
    }
    flush();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      sumCard(context, 'مسحوبات المواد', _brand.isEmpty ? '—' : fmtNum(total), sub: _brand.isEmpty ? 'اختر الشركة والمواد والسنة.' : (rows.isEmpty ? 'لا توجد مشتريات لهذه المواد في الفترة المحددة.' : '${fmtNum(rows.length)} سطر شراء • إجمالي الكمية ${fmtNum(total)}')),
      const SizedBox(height: 10),
      DCard(
        child: Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 240,
            child: DropdownButtonFormField<String>(
              initialValue: brands.contains(_brand) ? _brand : '',
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'الشركة', isDense: true),
              items: [const DropdownMenuItem(value: '', child: Text('— اختر الشركة —')), for (final b in brands) DropdownMenuItem(value: b, child: Text(b, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() {
                _brand = v ?? '';
                _sel = _brand.isEmpty ? {} : {for (final i in act.pullItems(_brand)) i['pid']};
              }),
            ),
          ),
          OutlinedButton.icon(
            style: _out(),
            onPressed: _brand.isEmpty ? null : () => _pickItems(items),
            icon: const Icon(LucideIcons.listChecks, size: 16),
            label: Text(_brand.isEmpty ? 'اختر الشركة أولاً' : (_sel.length == items.length ? 'كل المواد (${fmtNum(_sel.length)})' : '${fmtNum(_sel.length)} من ${fmtNum(items.length)} مواد')),
          ),
          SizedBox(
            width: 140,
            child: DropdownButtonFormField<String>(
              initialValue: years.contains(_year) ? _year : '',
              decoration: const InputDecoration(labelText: 'السنة', isDense: true),
              items: [const DropdownMenuItem(value: '', child: Text('كل المدة')), for (final y in years) DropdownMenuItem(value: y, child: Text(y))],
              onChanged: (v) => setState(() => _year = v ?? ''),
            ),
          ),
          OutlinedButton.icon(
            style: _out(),
            onPressed: rows.isEmpty
                ? null
                : () => DiwanBusy.instance.run(() async {
                      final out = <List<Object?>>[
                        ['المادة', 'المذخر', 'التاريخ', 'رقم القائمة', 'الكمية'],
                        for (final r in rows) [r['name'], r['sup'], r['date'], r['no'] ?? '', r['qty']],
                        ['المجموع', '', '', '', total],
                      ];
                      await saveCsv('pull-$_brand-${_year.isEmpty ? 'all' : _year}', out);
                    }),
            icon: const Icon(LucideIcons.fileDown, size: 16),
            label: const Text('CSV'),
          ),
        ]),
      ),
      const SizedBox(height: 10),
      Expanded(
        child: rows.isEmpty
            ? Center(child: Text(_brand.isEmpty ? 'اختر الشركة والمواد والسنة لعرض التقرير.' : 'لا توجد مشتريات لهذه المواد في الفترة المحددة.', style: TextStyle(color: context.cTextSub)))
            : SingleChildScrollView(child: DCard(padding: const EdgeInsets.all(12), child: _tbl(context, const ['المادة', 'المذخر', 'التاريخ', 'رقم القائمة', 'الكمية'], body, flex: const [5, 3, 2, 2, 2], boldRows: bold))),
      ),
    ]);
  }
}
