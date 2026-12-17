import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../ui_bits.dart';
import 'purch_actions.dart';
import 'purch_data.dart';
import 'purch_page.dart' show askAmount;

String dmy(dynamic d) {
  final s = '$d';
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  return m == null ? s : '${m[3]}/${m[2]}/${m[1]}';
}

String _n(num v) => fmtNum(v, frac: v == v.roundToDouble() ? 0 : 2);

Widget _tag(BuildContext c, String t, {Color? color, Color? bg}) => Container(
      margin: const EdgeInsetsDirectional.only(start: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg ?? c.cBorder, borderRadius: BorderRadius.circular(8)),
      child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color ?? c.cTextSub)),
    );

List<Widget> _tags(BuildContext c, PurchData d, Map<String, dynamic> r) {
  final row = d.row(r);
  return [
    if (r['cancelled'] == true) _tag(c, 'ملغى', color: DiwanColors.danger, bg: const Color(0xFFFDECEC)),
    if (row.rem > 0) _tag(c, 'متبقي ${_n(row.rem)}', color: DiwanColors.goldDark, bg: DiwanColors.goldSoft),
    if (numOf(r['returnAmt']) > 0) _tag(c, 'استرجاع ${_n(numOf(r['returnAmt']))}'),
    if (r['stmt'] == true) _tag(c, 'كشف'),
    if (r['cash'] == true) _tag(c, 'نقدي'),
    if (row.bonusOnly) _tag(c, 'بونص فقط'),
  ];
}

/// تبويب «الفواتير»: قائمة الواردات وتفاصيل الفاتورة والإجراءات (تعديل، تسديد، إلغاء، حذف نهائي للملغاة).
class PurchLogTab extends ConsumerStatefulWidget {
  const PurchLogTab({super.key, required this.onEdit});
  final void Function(Map<String, dynamic> rec) onEdit;
  @override
  ConsumerState<PurchLogTab> createState() => _PurchLogTabState();
}

class _PurchLogTabState extends ConsumerState<PurchLogTab> {
  final _q = TextEditingController();
  String? _sel;
  bool _showCancelled = true;

  @override
  void initState() {
    super.initState();
    if (Platform.environment['DIWAN_PURCHSEL'] == '1') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await Future.delayed(const Duration(seconds: 3));
        final d = ref.read(purchProvider).value;
        if (mounted && d != null && d.purchases.isNotEmpty) setState(() => _sel = '${d.purchases.first['id']}');
      });
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(purchProvider);
    final d = async.value;
    if (d == null) return const Center(child: Text('جارٍ التحميل…'));
    final t = _q.text.trim().toLowerCase();
    final rows = [
      for (final r in d.purchases)
        if ((_showCancelled || r['cancelled'] != true) &&
            (t.isEmpty ||
                '${r['supplier']}'.toLowerCase().contains(t) ||
                '${r['no']}'.toLowerCase().contains(t) ||
                '${r['date']}'.contains(t) ||
                ((r['items'] as List?) ?? const []).any((i) => '${(i as Map)['name']}'.toLowerCase().contains(t))))
          r
    ];
    Map<String, dynamic>? cur;
    for (final r in d.purchases) {
      if (r['id'] == _sel) cur = r;
    }
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 5,
          child: Column(children: [
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _q,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'بحث بالمذخر أو رقم الفاتورة أو المادة', isDense: true, prefixIcon: Icon(LucideIcons.search, size: 18)),
                ),
              ),
              const SizedBox(width: 12),
              Switch(value: _showCancelled, onChanged: (v) => setState(() => _showCancelled = v), activeThumbColor: DiwanColors.navy, activeTrackColor: DiwanColors.gold),
              const Text('إظهار الملغاة', style: TextStyle(fontSize: 13)),
            ]),
            const SizedBox(height: 8),
            Expanded(
              child: rows.isEmpty
                  ? Center(child: Text(d.purchases.isEmpty ? 'لا توجد واردات بعد.' : 'لا نتائج.', style: TextStyle(color: context.cTextSub)))
                  : ListView.separated(
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) {
                        final r = rows[i];
                        return DCard(
                          selected: r['id'] == _sel,
                          onTap: () => setState(() => _sel = '${r['id']}'),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          child: Row(children: [
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                                  Text('${r['supplier']}', style: TextStyle(fontWeight: FontWeight.w800, decoration: r['cancelled'] == true ? TextDecoration.lineThrough : null)),
                                  const SizedBox(width: 8),
                                  Directionality(textDirection: TextDirection.ltr, child: Text('${r['no']}', style: TextStyle(color: context.cTextSub))),
                                  ..._tags(context, d, r),
                                ]),
                                Text('${dmy(r['date'])} • ${((r['items'] as List?) ?? const []).length} مادة', style: TextStyle(color: context.cTextSub, fontSize: 12)),
                              ]),
                            ),
                            Directionality(textDirection: TextDirection.ltr, child: Text('${_n(d.row(r).net)} د.ع', style: const TextStyle(fontWeight: FontWeight.w800))),
                          ]),
                        );
                      },
                    ),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(flex: 4, child: cur == null ? DCard(child: Center(child: Text('اختر فاتورة لعرض تفاصيلها', style: TextStyle(color: context.cTextSub)))) : _Details(rec: cur, data: d, onEdit: widget.onEdit)),
      ]),
    );
  }
}

class _Details extends ConsumerWidget {
  const _Details({required this.rec, required this.data, required this.onEdit});
  final Map<String, dynamic> rec;
  final PurchData data;
  final void Function(Map<String, dynamic> rec) onEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final row = data.row(rec);
    final cancelled = rec['cancelled'] == true;
    final items = ((rec['items'] as List?) ?? const []).cast<Map>();
    final pays = ((rec['payments'] as List?) ?? const []).cast<Map>();
    final act = PurchActions(ref, context);
    Widget kv(String k, String v, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Text(k, style: TextStyle(color: context.cTextSub, fontSize: 13)), const Spacer(), Directionality(textDirection: TextDirection.ltr, child: Text(v, style: TextStyle(fontWeight: FontWeight.w800, color: color)))]),
        );
    return DCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${rec['supplier']}', style: ruqaa(size: 22, color: context.cTitle)),
        Row(children: [
          Directionality(textDirection: TextDirection.ltr, child: Text('${rec['no']}', style: TextStyle(color: context.cTextSub))),
          const SizedBox(width: 8),
          Text(dmy(rec['date']), style: TextStyle(color: context.cTextSub)),
          ..._tags(context, data, rec),
        ]),
        const Divider(height: 18),
        Expanded(
          child: ListView(children: [
            for (final l in items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Directionality(textDirection: TextDirection.ltr, child: Text('${l['name']}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                      Text(
                        [if ('${l['expiry'] ?? ''}'.isNotEmpty) 'انتهاء ${l['expiry']}', if ('${l['batch'] ?? ''}'.isNotEmpty) 'دفعة ${l['batch']}', if (l['applied'] == false) 'لم يُحدَّث المخزن'].join(' • '),
                        style: TextStyle(color: context.cTextSub, fontSize: 11),
                      ),
                    ]),
                  ),
                  Directionality(textDirection: TextDirection.ltr, child: Text('${_n(numOf(l['qty']))}${numOf(l['bonus']) > 0 ? ' +${_n(numOf(l['bonus']))}' : ''} × ${_n(numOf(l['cost']))}', style: const TextStyle(fontSize: 13))),
                ]),
              ),
            if (pays.isNotEmpty) ...[
              const Divider(height: 18),
              Text('الدفعات', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700)),
              for (final p in pays) kv(dmy(p['at']), '${_n(numOf(p['amount']))}${p['adj'] == true ? ' (تسوية)' : ''}'),
            ],
            if ('${rec['notes'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('ملاحظات: ${rec['notes']}', style: TextStyle(color: context.cTextSub))),
          ]),
        ),
        const Divider(height: 18),
        kv('المجموع', _n(row.total)),
        if (numOf(rec['returnAmt']) > 0) kv('المردود', _n(numOf(rec['returnAmt']))),
        kv('الصافي', '${_n(row.net)} د.ع'),
        kv('المدفوع', _n(numOf(rec['paid']))),
        kv('المتبقي', _n(row.rem), color: row.rem > 0 ? DiwanColors.danger : null),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (!cancelled) OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => onEdit(rec), icon: const Icon(LucideIcons.pencil, size: 15), label: const Text('تعديل')),
          if (!cancelled && row.rem > 0)
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)),
              onPressed: () async {
                final v = await askAmount(context, title: 'تسديد للمذخر — ${rec['no']}', hint: 'المتبقي: ${_n(row.rem)} د.ع', initial: row.rem, max: row.rem);
                if (v != null) await act.pay(rec, v);
              },
              icon: const Icon(LucideIcons.banknote, size: 15),
              label: const Text('تسديد'),
            ),
          if (!cancelled) OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger, minimumSize: const Size(0, 40)), onPressed: () => act.cancelPurchase(rec), icon: const Icon(LucideIcons.ban, size: 15), label: const Text('إلغاء الوارد')),
          if (cancelled) OutlinedButton.icon(style: OutlinedButton.styleFrom(foregroundColor: DiwanColors.danger, minimumSize: const Size(0, 40)), onPressed: () => act.deletePermanently(rec), icon: const Icon(LucideIcons.trash2, size: 15), label: const Text('حذف نهائي')),
        ]),
      ]),
    );
  }
}

/// تبويب «المستحقات»: ما بذمة الصيدلية للمذاخر، مجمّعاً بالمذخر، مع تسديد لمذخر أو لفاتورة.
class PurchDebtTab extends ConsumerWidget {
  const PurchDebtTab({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(purchProvider).value;
    if (d == null) return const Center(child: Text('جارٍ التحميل…'));
    final groups = <String, List<Map<String, dynamic>>>{};
    final names = <String, String>{};
    for (final r in d.purchases) {
      if (d.row(r).rem > 0) {
        final k = keyOf(r['supplier']);
        names.putIfAbsent(k, () => '${r['supplier']}');
        (groups[k] ??= []).add(r);
      }
    }
    final entries = groups.entries.map((e) => (names[e.key]!, e.value, e.value.fold<num>(0, (s, r) => s + d.row(r).rem))).toList()..sort((a, b) => b.$3.compareTo(a.$3));
    final total = entries.fold<num>(0, (s, e) => s + e.$3);
    final act = PurchActions(ref, context);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        DCard(
          child: Row(children: [
            Text('إجمالي مستحقات المذاخر', style: TextStyle(color: context.cTextSub)),
            const Spacer(),
            Directionality(textDirection: TextDirection.ltr, child: Text('${_n(total)} د.ع', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: DiwanColors.danger))),
            const SizedBox(width: 14),
            Text('${entries.length} مذخر', style: TextStyle(color: context.cTextSub, fontSize: 12)),
          ]),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: entries.isEmpty
              ? Center(child: Text('لا توجد مستحقات للمذاخر', style: TextStyle(color: context.cTextSub)))
              : ListView(children: [
                  for (final g in entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: DCard(
                        child: Column(children: [
                          Row(children: [
                            Expanded(child: Text(g.$1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                            Directionality(textDirection: TextDirection.ltr, child: Text('${_n(g.$3)} د.ع', style: const TextStyle(fontWeight: FontWeight.w800))),
                            const SizedBox(width: 12),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)),
                              onPressed: () async {
                                final v = await askAmount(context, title: 'تسديد للمذخر ${g.$1}', hint: 'إجمالي المستحق: ${_n(g.$3)} د.ع. يُوزَّع المبلغ على الفواتير الأقدم أولاً.', initial: g.$3, max: g.$3);
                                if (v != null) await act.paySupplier(g.$1, v);
                              },
                              icon: const Icon(LucideIcons.banknote, size: 15),
                              label: const Text('تسديد للمذخر'),
                            ),
                          ]),
                          const Divider(height: 16),
                          for (final r in (g.$2..sort((a, b) => '${a['date']}'.compareTo('${b['date']}'))))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: Row(children: [
                                Directionality(textDirection: TextDirection.ltr, child: Text('${r['no']}', style: const TextStyle(fontWeight: FontWeight.w700))),
                                const SizedBox(width: 10),
                                Text(dmy(r['date']), style: TextStyle(color: context.cTextSub, fontSize: 12)),
                                const Spacer(),
                                Directionality(textDirection: TextDirection.ltr, child: Text(_n(d.row(r).rem), style: const TextStyle(fontWeight: FontWeight.w700, color: DiwanColors.danger))),
                                const SizedBox(width: 10),
                                OutlinedButton(
                                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36)),
                                  onPressed: () async {
                                    final v = await askAmount(context, title: 'تسديد للمذخر — ${r['no']}', hint: 'المتبقي: ${_n(d.row(r).rem)} د.ع', initial: d.row(r).rem, max: d.row(r).rem);
                                    if (v != null) await act.pay(r, v);
                                  },
                                  child: const Text('تسديد'),
                                ),
                              ]),
                            ),
                        ]),
                      ),
                    ),
                ]),
        ),
      ]),
    );
  }
}

/// تبويب «المذاخر»: القائمة مع المستحق، إضافة وتعديل (الاسم، الهاتف، الإغلاق).
class PurchSuppliersTab extends ConsumerWidget {
  const PurchSuppliersTab({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, PurchData d, String? name) async {
    final old = name == null ? null : d.supplierRec(name);
    final nameC = TextEditingController(text: name ?? '');
    final phoneC = TextEditingController(text: '${old?['phone'] ?? ''}');
    var closed = old?['closed'] == true;
    String? err;
    final act = PurchActions(ref, context);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            backgroundColor: ctx.cSurface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(name == null ? 'إضافة مذخر' : 'تعديل المذخر', style: ruqaa(size: 20, color: ctx.cTitle)),
            content: SizedBox(
              width: 380,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                TextField(controller: nameC, autofocus: true, decoration: InputDecoration(labelText: 'اسم المذخر', isDense: true, errorText: err)),
                const SizedBox(height: 10),
                TextField(controller: phoneC, textDirection: TextDirection.ltr, decoration: const InputDecoration(labelText: 'الهاتف (اختياري)', isDense: true)),
                const SizedBox(height: 8),
                Row(children: [
                  Switch(value: closed, onChanged: (v) => set(() => closed = v), activeThumbColor: DiwanColors.navy, activeTrackColor: DiwanColors.gold),
                  const Expanded(child: Text('مذخر مغلق (يُخفى من اقتراحات الوارد الجديد ويبقى سجله)', style: TextStyle(fontSize: 12))),
                ]),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء', style: TextStyle(color: ctx.cTextSub))),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(96, 44), backgroundColor: DiwanColors.navy),
                onPressed: () {
                  final n = nameC.text.trim();
                  if (n.isEmpty) {
                    set(() => err = 'اكتب اسم المذخر');
                    return;
                  }
                  final clash = d.supplierNames.any((x) => keyOf(x) == keyOf(n) && keyOf(x) != keyOf(name ?? ''));
                  if (clash) {
                    set(() => err = 'هذا الاسم مسجّل لمذخر آخر');
                    return;
                  }
                  Navigator.pop(ctx, 'save');
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    if (res == 'save') await act.saveSupplier(old: old, name: nameC.text.trim(), phone: phoneC.text.trim(), closed: closed);
    nameC.dispose();
    phoneC.dispose();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(purchProvider).value;
    if (d == null) return const Center(child: Text('جارٍ التحميل…'));
    final names = d.supplierNames;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(children: [
        Row(children: [
          Text('${names.length} مذخر', style: TextStyle(color: context.cTextSub)),
          const Spacer(),
          FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: DiwanColors.navy, minimumSize: const Size(0, 40)), onPressed: () => _edit(context, ref, d, null), icon: const Icon(LucideIcons.plus, size: 16), label: const Text('إضافة مذخر')),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: names.isEmpty
              ? Center(child: Text('لا توجد مذاخر بعد — تُضاف تلقائياً عند أول وارد.', style: TextStyle(color: context.cTextSub)))
              : ListView.separated(
                  itemCount: names.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final n = names[i];
                    final list = d.purchases.where((r) => r['cancelled'] != true && keyOf(r['supplier']) == keyOf(n));
                    final net = list.fold<num>(0, (s, r) => s + d.row(r).net);
                    final owed = d.owedOf(n);
                    final rec = d.supplierRec(n);
                    return DCard(
                      onTap: () => _edit(context, ref, d, n),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(children: [
                        Expanded(
                          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                            Text(n, style: const TextStyle(fontWeight: FontWeight.w800)),
                            if (rec?['closed'] == true) _tag(context, 'مغلق'),
                            if (owed > 0) _tag(context, 'مستحق ${_n(owed)}', color: DiwanColors.goldDark, bg: DiwanColors.goldSoft),
                            if ('${rec?['phone'] ?? ''}'.isNotEmpty) Padding(padding: const EdgeInsetsDirectional.only(start: 10), child: Directionality(textDirection: TextDirection.ltr, child: Text('${rec!['phone']}', style: TextStyle(color: context.cTextSub, fontSize: 12)))),
                          ]),
                        ),
                        Directionality(textDirection: TextDirection.ltr, child: Text('${_n(net)} د.ع', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700))),
                      ]),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
