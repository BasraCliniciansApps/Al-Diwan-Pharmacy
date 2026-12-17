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
