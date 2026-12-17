import 'dart:convert';
import 'dart:io';

import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'purch_actions.dart';
import 'purch_data.dart';

/// حقل نصي/رقمي صغير بارتفاع موحّد؛ يتزامن مع المسودة دون أن يقفز المؤشر أثناء الكتابة.
class PField extends StatefulWidget {
  const PField({super.key, required this.label, required this.value, required this.onChanged, this.number = false, this.ltr = false, this.hint, this.width, this.enabled = true});
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final bool number, ltr, enabled;
  final String? hint;
  final double? width;
  @override
  State<PField> createState() => _PFieldState();
}

class _PFieldState extends State<PField> {
  late final TextEditingController _c = TextEditingController(text: widget.value);
  final _f = FocusNode();
  @override
  void didUpdateWidget(PField old) {
    super.didUpdateWidget(old);
    if (widget.value != _c.text && !_f.hasFocus) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = TextField(
      controller: _c,
      focusNode: _f,
      enabled: widget.enabled,
      textDirection: widget.ltr || widget.number ? TextDirection.ltr : null,
      keyboardType: widget.number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
      inputFormatters: widget.number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
      onChanged: widget.onChanged,
      decoration: InputDecoration(labelText: widget.label, hintText: widget.hint, isDense: true),
    );
    return widget.width == null ? w : SizedBox(width: widget.width, child: w);
  }
}

String _s(dynamic v) => v == null ? '' : (v is num && v == v.roundToDouble() ? '${v.toInt()}' : '$v');

const _pmLabels = {
  'manual': 'تسعيرة وزارة الصحة (الملصق)',
  'free': 'يدوي',
  'syndicate': 'حسب كتاب نقابة الصيادلة',
  'percent': 'بنسبة مئوية أدخلها (سعر الشراء + %)',
};

/// تبويب «وارد جديد»: فاتورة المذخر بمواد قابلة للطي، بحث المواد في اليسار، المجاميع والحفظ.
class PurchNewTab extends ConsumerStatefulWidget {
  const PurchNewTab({super.key, required this.onSaved});
  final VoidCallback onSaved;
  @override
  ConsumerState<PurchNewTab> createState() => _PurchNewTabState();
}

class _PurchNewTabState extends ConsumerState<PurchNewTab> {
  final _q = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await ref.read(purchDraftProvider.notifier).restore();
      if (Platform.environment['DIWAN_PURCHDEMO'] == '1') {
        final cat = await ref.read(catalogProvider.future);
        if (cat == null || !mounted) return;
        for (final r in cat.summary.rows.take(3)) {
          _add(r.id);
        }
        _n.edit((d) {
          d['supplier'] = 'مذخر الشرق';
          d['no'] = '4471';
          final its = d['items'] as List;
          for (var i = 0; i < its.length; i++) {
            (its[i] as Map)['cost'] = 8500 - i * 2000;
            (its[i] as Map)['qty'] = 12 - i * 4;
            (its[i] as Map)['expiry'] = '2028-06';
            (its[i] as Map)['open'] = i == 0;
          }
          d['paid'] = '50000';
        });
      }
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  PurchDraft get _n => ref.read(purchDraftProvider.notifier);

  void _add(int pid) {
    final cat = ref.read(catalogProvider).value;
    if (cat == null) return;
    final gift = ref.read(purchDraftProvider)['gift'] == true;
    _n.edit((d) {
      final items = d['items'] as List;
      for (final it in items) {
        (it as Map)['open'] = false;
      }
      final ex = items.cast<Map<String, dynamic>>().where((it) => it['pid'] == pid).firstOrNull;
      if (ex != null) {
        if (gift) {
          ex['bonus'] = (int.tryParse(_s(ex['bonus'])) ?? 0) + 1;
        } else if ((ex['xb'] as List?)?.isNotEmpty == true) {
          ex['q0'] = (int.tryParse(_s(ex['q0'])) ?? 0) + 1;
          ex['qty'] = (int.tryParse(_s(ex['q0'])) ?? 0) + (ex['xb'] as List).fold<int>(0, (s, b) => s + (int.tryParse(_s((b as Map)['q'])) ?? 0));
        } else {
          ex['qty'] = (int.tryParse(_s(ex['qty'])) ?? 0) + 1;
        }
        ex['open'] = true;
      } else {
        final it = jsonDecode(cat.engine.m3NewItem(pid, gift)) as Map<String, dynamic>;
        it['_k'] = _n.newKey();
        items.add(it);
      }
    });
    setState(() {
      _q.clear();
      _query = '';
    });
  }

  Future<void> _save() async {
    final ok = await PurchActions(ref, context).save();
    if (ok && mounted) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(const SnackBar(content: Text('حُفظ الوارد وأُضيفت الكميات للمخزن'), behavior: SnackBarBehavior.floating, width: 380, duration: Duration(milliseconds: 2400)));
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(purchDraftProvider);
    final cat = ref.watch(catalogProvider).value;
    final data = ref.watch(purchProvider).value;
    if (cat == null) return const Center(child: Text('جارٍ تحميل المخزن…'));
    final items = (d['items'] as List).cast<Map<String, dynamic>>();
    final gift = d['gift'] == true;
    final editing = d['editId'] != null;
    Map<String, dynamic> calc = {'total': 0, 'net': 0, 'rem': 0, 'items': const []};
    try {
      calc = jsonDecode(cat.engine.m3Calc(jsonEncode(d))) as Map<String, dynamic>;
    } catch (_) {}
    final lines = (calc['items'] as List).cast<Map<String, dynamic>>();
    final names = data?.supplierNames ?? const <String>[];
    final closed = {for (final s in (data?.suppliers ?? const [])) if (s['closed'] == true) keyOf(s['name'])};
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 11,
          child: Column(children: [
            if (editing)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: DiwanColors.goldSoft, borderRadius: BorderRadius.circular(12), border: Border.all(color: DiwanColors.gold)),
                child: Row(children: [
                  const Icon(LucideIcons.pencil, size: 16, color: DiwanColors.goldDark),
                  const SizedBox(width: 8),
                  Expanded(child: Text('تعديل وارد ${d['no']} — ${d['supplier']}', style: const TextStyle(color: DiwanColors.goldDark, fontWeight: FontWeight.w700))),
                  TextButton(
                    onPressed: () async {
                      if (await showDiwanConfirm(context, title: 'إلغاء التعديل؟', message: 'ستضيع كل التغييرات غير المحفوظة على هذه الفاتورة.', confirmLabel: 'إلغاء التعديل', cancelLabel: 'رجوع')) _n.clear();
                    },
                    child: const Text('إلغاء التعديل'),
                  ),
                ]),
              ),
            DCard(
              child: Column(children: [
                Row(children: [
                  Expanded(
                    flex: 3,
                    child: Row(children: [
                      Expanded(child: PField(label: gift ? 'اسم المذخر أو المندوب' : 'المذخر', value: _s(d['supplier']), onChanged: (v) => _n.edit((x) => x['supplier'] = v))),
                      PopupMenuButton<String>(
                        tooltip: 'اختيار مذخر',
                        icon: const Icon(LucideIcons.chevronDown, size: 18),
                        enabled: names.isNotEmpty,
                        onSelected: (v) => _n.edit((x) => x['supplier'] = v),
                        itemBuilder: (_) => [for (final n in names) if (!closed.contains(keyOf(n))) PopupMenuItem(value: n, child: Text(n))],
                      ),
                    ]),
                  ),
                  const SizedBox(width: 10),
                  Expanded(flex: 3, child: PField(label: gift ? 'رقم الفاتورة (اختياري)' : 'رقم الفاتورة', value: _s(d['no']), ltr: true, onChanged: (v) => _n.edit((x) => x['no'] = v))),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: PField(label: 'التاريخ', value: _s(d['date']), ltr: true, hint: 'YYYY-MM-DD', onChanged: (v) => _n.edit((x) => x['date'] = v)),
                  ),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 0, runSpacing: 0, children: [
                  _sw('بونص فقط', gift, editing ? null : (v) => _n.edit((x) {
                    if (v) {
                      x['gift'] = true;
                    } else {
                      x.remove('gift');
                    }
                  })),
                  _sw('شراء نقدي', d['cash'] == true, gift ? null : (v) => _n.edit((x) => x['cash'] = v)),
                  _sw('وصل كشف', d['stmt'] == true, (v) => _n.edit((x) => x['stmt'] = v)),
                  _sw('حسب تاريخ الإدخال', d['useEntry'] == true, (v) => _n.edit((x) => x['useEntry'] = v)),
                  _sw('تحديث المخزن', d['updStock'] != false, (v) => _n.edit((x) => x['updStock'] = v)),
                ]),
              ]),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? Center(child: Text(gift ? 'ابحث عن مادة وأضفها مع عدد البونص.' : 'ابحث عن مادة من اللوحة اليسرى لإضافتها إلى الوارد.', style: TextStyle(color: context.cTextSub)))
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (_, i) => _ItemCard(
                        key: ValueKey(items[i]['_k'] ?? 'i$i'),
                        index: i,
                        item: items[i],
                        calc: i < lines.length ? lines[i] : const {},
                        gift: gift,
                      ),
                    ),
            ),
            const SizedBox(height: 8),
            DCard(
              child: Column(children: [
                Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _stat(context, 'المجموع', fmtNum(numOf(calc['total']))),
                  if (!gift) SizedBox(width: 100, child: PField(label: 'المردود', value: _s(d['returnAmt']), number: true, onChanged: (v) => _n.edit((x) => x['returnAmt'] = v))),
                  _stat(context, 'الصافي', '${fmtNum(numOf(calc['net']))} د.ع', big: true),
                  if (!gift) SizedBox(width: 110, child: PField(label: 'المدفوع', value: d['cash'] == true ? _s(calc['net']) : _s(d['paid']), number: true, enabled: d['cash'] != true, onChanged: (v) => _n.edit((x) => x['paid'] = v))),
                  if (!gift) _stat(context, 'المتبقي (دين)', fmtNum(d['cash'] == true ? 0 : numOf(calc['rem'])), color: numOf(calc['rem']) > 0 && d['cash'] != true ? DiwanColors.danger : null),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(flex: 2, child: PField(label: 'ملاحظات', value: _s(d['notes']), onChanged: (v) => _n.edit((x) => x['notes'] = v))),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 3,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(minimumSize: const Size(0, 44), backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy),
                      onPressed: items.isEmpty ? null : _save,
                      icon: const Icon(LucideIcons.packageCheck, size: 18),
                      label: Text(editing ? 'حفظ التعديل وتصحيح المخزن' : gift ? 'حفظ البونص وإضافته للمخزن' : 'حفظ الوارد وتحديث المخزن', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(100, 44)),
                    onPressed: items.isEmpty && '${d['supplier']}'.isEmpty
                        ? null
                        : () async {
                            if (await showDiwanConfirm(context, title: 'تفريغ الوارد؟', message: 'ستُمسح كل المواد والبيانات المكتوبة في هذه الفاتورة.', confirmLabel: 'تفريغ', cancelLabel: 'رجوع', danger: true)) _n.clear();
                          },
                    child: const Text('تفريغ'),
                  ),
                ]),
              ]),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        SizedBox(width: 280, child: _searchPanel(context, cat)),
      ]),
    );
  }

  Widget _sw(String label, bool v, ValueChanged<bool>? on) => Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(width: 34, height: 22, child: FittedBox(child: Switch(value: v, onChanged: on, activeThumbColor: DiwanColors.navy, activeTrackColor: DiwanColors.gold))),
        const SizedBox(width: 2),
        Text(label, style: TextStyle(fontSize: 12, color: on == null ? context.cTextSub : context.cText)),
      ]));

  Widget _stat(BuildContext c, String label, String value, {bool big = false, Color? color}) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: TextStyle(color: c.cTextSub, fontSize: 11)),
        Directionality(textDirection: TextDirection.ltr, child: Text(value, style: TextStyle(fontSize: big ? 18 : 15, fontWeight: FontWeight.w800, color: color ?? c.cText))),
      ]);

  Widget _searchPanel(BuildContext context, CatalogState cat) {
    final ids = _query.trim().isEmpty ? const <int>[] : cat.engine.search(_query).take(40).toList();
    return DCard(
      child: Column(children: [
        TextField(
          controller: _q,
          autofocus: true,
          onChanged: (v) => setState(() => _query = v),
          decoration: InputDecoration(labelText: 'بحث بالاسم أو الباركود', isDense: true, prefixIcon: const Icon(LucideIcons.search, size: 18), suffixIcon: _query.isEmpty ? null : IconButton(icon: const Icon(LucideIcons.x, size: 16), onPressed: () => setState(() { _q.clear(); _query = ''; }))),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ids.isEmpty
              ? Center(child: Text(_query.trim().isEmpty ? 'اكتب اسم المادة' : 'لا نتائج', style: TextStyle(color: context.cTextSub)))
              : ListView.separated(
                  itemCount: ids.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final id = ids[i];
                    final row = cat.rowById[id];
                    final p = cat.byId[id];
                    if (row == null) return const SizedBox.shrink();
                    final cost = numOf(p?['costPrice']);
                    return InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => _add(id),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(border: Border.all(color: context.cBorder), borderRadius: BorderRadius.circular(10)),
                        child: Row(children: [
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Directionality(textDirection: TextDirection.ltr, child: Text(row.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
                              Text('بالمخزن ${row.qtyLabel}', style: TextStyle(color: context.cTextSub, fontSize: 11)),
                            ]),
                          ),
                          if (cost > 0) Directionality(textDirection: TextDirection.ltr, child: Text(fmtNum(cost), style: TextStyle(color: context.cTextSub, fontSize: 12))),
                          const SizedBox(width: 6),
                          const Icon(LucideIcons.plus, size: 16, color: DiwanColors.goldDark),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

/// بطاقة مادة في الوارد: العدد، البونص، السعر، الانتهاء، الدفعة، التسعير، ودفعات إضافية.
class _ItemCard extends ConsumerWidget {
  const _ItemCard({super.key, required this.index, required this.item, required this.calc, required this.gift});
  final int index;
  final Map<String, dynamic> item;
  final Map<String, dynamic> calc;
  final bool gift;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = ref.read(purchDraftProvider.notifier);
    final open = item['open'] == true;
    final hasX = (item['xb'] as List?)?.isNotEmpty == true;
    final xb = ((item['xb'] as List?) ?? const []).cast<Map<String, dynamic>>();
    void ed(void Function(Map<String, dynamic> it) fn) => n.edit((d) => fn((d['items'] as List)[index] as Map<String, dynamic>));
    final pm = '${calc['pm'] ?? 'manual'}';
    final sell = numOf(calc['sell']), ecost = numOf(calc['ecost']);
    final margin = sell > 0 && ecost > 0 ? ((sell - ecost) / ecost * 100) : null;
    final line = numOf(calc['line']);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(14), border: Border.all(color: open ? DiwanColors.gold : context.cBorder, width: open ? 1.6 : 1)),
      child: Column(children: [
        InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => ed((it) => it['open'] = !open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronLeft, size: 16, color: context.cTextSub),
              const SizedBox(width: 8),
              Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: Directionality(textDirection: TextDirection.ltr, child: Text('${item['name']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))))),
              const SizedBox(width: 12),
              if (!gift)
                Text('${_s(item['qty'])} × ${fmtNum(numOf(item['cost']))} = ${fmtNum(line)}', style: TextStyle(color: context.cTextSub, fontSize: 13))
              else
                Text('بونص ${_s(item['bonus'])}', style: TextStyle(color: context.cTextSub, fontSize: 13)),
              IconButton(
                tooltip: 'حذف المادة',
                icon: const Icon(LucideIcons.trash2, size: 16),
                onPressed: () async {
                  if (await showDiwanConfirm(context, title: 'حذف المادة من الوارد؟', message: '${item['name']}', confirmLabel: 'حذف', cancelLabel: 'رجوع', danger: true)) {
                    n.edit((d) => (d['items'] as List).removeAt(index));
                  }
                },
              ),
            ]),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: 10, runSpacing: 10, children: [
                if (!gift)
                  PField(
                    label: 'العدد (عبوة)',
                    width: 110,
                    number: true,
                    value: _s(hasX ? item['q0'] : item['qty']),
                    onChanged: (v) => ed((it) {
                      if (hasX) {
                        it['q0'] = v;
                        it['qty'] = (int.tryParse(v) ?? 0) + xb.fold<int>(0, (s, b) => s + (int.tryParse(_s(b['q'])) ?? 0));
                      } else {
                        it['qty'] = v;
                      }
                    }),
                  ),
                PField(label: gift ? 'عدد البونص (مجاني)' : 'بونص مجاني', width: gift ? 170 : 130, number: true, value: _s(item['bonus']), onChanged: (v) => ed((it) => it['bonus'] = v)),
                if (!gift) PField(label: 'سعر الشراء', width: 130, number: true, value: _s(item['cost']), onChanged: (v) => ed((it) => it['cost'] = v)),
                PField(label: 'تاريخ الانتهاء', width: 130, ltr: true, hint: 'YYYY-MM', value: _s(item['expiry']), onChanged: (v) => ed((it) => it['expiry'] = v)),
                PField(label: 'رقم الدفعة', width: 150, ltr: true, value: _s(item['batch']), onChanged: (v) => ed((it) => it['batch'] = v)),
              ]),
              if (!gift) ...[
                const SizedBox(height: 4),
                Row(children: [
                  Switch(value: item['bc'] == true, onChanged: (v) => ed((it) => it['bc'] = v), activeThumbColor: DiwanColors.navy, activeTrackColor: DiwanColors.gold),
                  const Text('احتساب البونص من الكلفة (يخفّض سعر القطعة)', style: TextStyle(fontSize: 13)),
                ]),
              ],
              const SizedBox(height: 6),
              Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (!gift)
                  SizedBox(
                    width: 300,
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _pmLabels.containsKey(pm) ? pm : 'manual',
                      decoration: const InputDecoration(labelText: 'طريقة تسعير البيع', isDense: true),
                      items: [for (final e in _pmLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => ed((it) => it['pmode'] = v),
                    ),
                  ),
                if (!gift && pm == 'percent') PField(label: 'نسبة الإضافة على سعر الشراء (%)', width: 220, number: true, value: _s(item['pmarkup'] ?? calc['mk']), onChanged: (v) => ed((it) => it['pmarkup'] = v)),
                if (gift || pm == 'manual' || pm == 'free')
                  PField(label: 'سعر البيع الجديد (فارغ = إبقاء ${fmtNum(numOf(calc['cur']))})', width: 260, number: true, value: _s(item['pprice']), onChanged: (v) => ed((it) => it['pprice'] = v)),
                if (!gift && sell > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: (margin ?? 0) < 0 ? const Color(0xFFFDECEC) : const Color(0xFFE6F6F0), borderRadius: BorderRadius.circular(10)),
                    child: Text('سعر البيع ${fmtNum(sell)}${margin == null ? '' : '  •  هامش ${margin.toStringAsFixed(0)}%'}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: (margin ?? 0) < 0 ? DiwanColors.danger : DiwanColors.success)),
                  ),
              ]),
              if (!gift) ...[
                for (var j = 0; j < xb.length; j++)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(border: Border.all(color: context.cBorder), borderRadius: BorderRadius.circular(12)),
                    child: Row(children: [
                      Text('دفعة ${j + 2}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(width: 12),
                      PField(label: 'العدد', width: 100, number: true, value: _s(xb[j]['q']), onChanged: (v) => ed((it) => _xbSet(it, j, 'q', v))),
                      const SizedBox(width: 10),
                      PField(label: 'الانتهاء', width: 130, ltr: true, hint: 'YYYY-MM', value: _s(xb[j]['expiry']), onChanged: (v) => ed((it) => _xbSet(it, j, 'expiry', v))),
                      const SizedBox(width: 10),
                      PField(label: 'رقم الدفعة', width: 150, ltr: true, value: _s(xb[j]['batch']), onChanged: (v) => ed((it) => _xbSet(it, j, 'batch', v))),
                      const Spacer(),
                      IconButton(
                        tooltip: 'حذف الدفعة',
                        icon: const Icon(LucideIcons.x, size: 16),
                        onPressed: () => ed((it) {
                          (it['xb'] as List).removeAt(j);
                          _xbSync(it);
                        }),
                      ),
                    ]),
                  ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => ed((it) {
                      if (it['xb'] == null || (it['xb'] as List).isEmpty) {
                        it['q0'] = it['qty'];
                        it['xb'] = <dynamic>[];
                      }
                      (it['xb'] as List).add({'q': '', 'expiry': '', 'batch': ''});
                      _xbSync(it);
                    }),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: const Text('دفعة إضافية بتاريخ انتهاء آخر'),
                  ),
                ),
              ],
            ]),
          ),
      ]),
    );
  }

  static void _xbSet(Map<String, dynamic> it, int j, String f, String v) {
    final b = Map<String, dynamic>.from((it['xb'] as List)[j] as Map);
    b[f] = v;
    (it['xb'] as List)[j] = b;
    _xbSync(it);
  }

  /// puSyncQty: بلا دفعات إضافية يعود العدد للحقل الرئيسي؛ وإلا العدد = الرئيسي + مجموع الإضافية.
  static void _xbSync(Map<String, dynamic> it) {
    final xb = it['xb'] as List?;
    if (xb == null || xb.isEmpty) {
      if (it['q0'] != null) {
        it['qty'] = it['q0'];
        it.remove('q0');
      }
      it.remove('xb');
      return;
    }
    it['qty'] = (int.tryParse(_s(it['q0'])) ?? 0) + xb.fold<int>(0, (s, b) => s + (int.tryParse(_s((b as Map)['q'])) ?? 0));
  }
}
