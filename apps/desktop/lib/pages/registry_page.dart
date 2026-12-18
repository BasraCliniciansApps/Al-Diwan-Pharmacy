import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import '../ui_bits.dart';
import 'purch_data.dart';
import 'labels_dialog.dart';
import 'product_dialogs.dart';
import 'registry_actions.dart';
import 'registry_forms.dart';

num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

/// سجل الأدوية: كل الأصناف بتسلسل الإدخال، مع التصفية والتعديل والضم والباركود والأرشفة (دوال الويب عبر `_m9.js`).
class RegistryPage extends ConsumerStatefulWidget {
  const RegistryPage({super.key, this.edit, this.labels = false});

  /// فتح نموذج مادة عند الدخول (0 = جديدة) عبر /registry?edit=<معرّف>.
  final int? edit;

  /// فتح نافذة الملصقات لأول ست مواد (/registry?labels=1).
  final bool labels;
  @override
  ConsumerState<RegistryPage> createState() => _RegistryPageState();
}

class _RegistryPageState extends ConsumerState<RegistryPage> {
  String _q = '';
  final Set<String> _filters = {};
  final Set<int> _sel = {};
  int _limit = 200;
  bool _busy = false, _opened = false;

  static const _chips = [
    ('nobc', 'بلا باركود'),
    ('bc', 'بباركود'),
    ('npr', 'غير مسعّرة'),
    ('pr', 'مسعّرة'),
    ('nocost', 'بلا سعر شراء'),
    ('sim', 'أسماء متشابهة'),
    ('todo', 'غير المكتملة'),
    ('inc', 'ناقصة التفاصيل'),
    ('arch', 'الأرشيف'),
  ];

  Future<void> _guard(Future<void> Function() job) async {
    if (_busy) return;
    _busy = true;
    try {
      await job();
    } finally {
      _busy = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _edit(RegistryActions act, int id, bool owner) => _guard(() async {
        await editProduct(context, ref, id);
      });

  Future<void> _count(RegistryActions act, Map<String, dynamic> row) => _guard(() async {
        final v = await showDialog<Map<String, int>>(context: context, builder: (_) => CountDialog(row: row));
        if (v != null) await act.act({'kind': 'qty', 'id': row['id']}, val: v);
      });

  Future<void> _barcode(RegistryActions act, Map<String, dynamic> row) => _guard(() => barcodeDialog(context, act, row));

  Future<void> _merge(RegistryActions act, Map<String, dynamic> row) => _guard(() async {
        if (await mergeDialog(context, ref, act, row)) _sel.clear();
      });

  Future<void> _archive(RegistryActions act, Map<String, dynamic> row) => _guard(() async {
        await act.act({'kind': row['arch'] == true ? 'unarch' : 'arch', 'id': row['id']});
      });

  Future<void> _delete(RegistryActions act, Map<String, dynamic> row) => _guard(() async {
        if (!await showDiwanConfirm(context, title: 'حذف المادة؟', message: '«${row['name']}» ستنتقل إلى سلة المحذوفات.', confirmLabel: 'حذف', danger: true)) return;
        await act.act({'kind': 'delete', 'id': row['id']});
        _sel.remove(row['id']);
      });

  Future<void> _bulk(RegistryActions act, bool unarch) => _guard(() async {
        await act.act({'kind': unarch ? 'bulkUnarch' : 'bulkArch', 'ids': _sel.toList()});
        _sel.clear();
      });

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider).value;
    final cat = ref.watch(catalogProvider).value;
    final pd = ref.watch(purchProvider).value;
    if (user != null && !user.can('stockEdit')) return const Center(child: Text('لا تملك صلاحية تعديل المخزن.'));
    if (user == null || cat == null || pd == null) return const Center(child: CircularProgressIndicator());
    final act = RegistryActions(ref, context);
    final res = act.list({'q': _q, 'filters': _filters.toList(), 'limit': _limit});
    if (res == null) return const SizedBox.shrink();
    final counts = res['counts'] as Map;
    final rows = [for (final r in res['rows'] as List) r as Map<String, dynamic>];
    final total = _n(res['total']).toInt();
    final owner = user.isOwner;
    if (widget.edit != null && !_opened) {
      _opened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _edit(act, widget.edit == 1 && rows.isNotEmpty ? rows.first['id'] as int : widget.edit!, owner));
    }
    if (widget.labels && !_opened && rows.isNotEmpty) {
      _opened = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => showDialog<void>(context: context, builder: (_) => LabelsDialog(ids: [for (final r in rows.take(6)) r['id'] as int])));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
        child: Row(children: [
          Expanded(child: TextField(decoration: const InputDecoration(hintText: 'بحث بالاسم أو الباركود', prefixIcon: Icon(LucideIcons.search, size: 18), isDense: true), onChanged: (v) => setState(() {
                _q = v;
                _limit = 200;
              }))),
          const SizedBox(width: 10),
          OutlinedButton.icon(onPressed: () => showDialog<void>(context: context, builder: (_) => TaxonomyDialog(act: act)).then((_) => mounted ? setState(() {}) : null), icon: const Icon(LucideIcons.folderTree, size: 18), label: const Text('الأقسام')),
          const SizedBox(width: 10),
          FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: DiwanColors.gold, foregroundColor: DiwanColors.navy, minimumSize: const Size(0, 44)), onPressed: () => _edit(act, 0, owner), icon: const Icon(LucideIcons.plus, size: 18), label: const Text('مادة جديدة', style: TextStyle(fontWeight: FontWeight.w800))),
        ]),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ChoiceChip(label: Text('الكل (${fmtNum(_n(counts['all']))})'), selected: _filters.isEmpty, onSelected: (_) => setState(_filters.clear)),
          for (final (k, label) in _chips)
            if (_n(counts[k]) > 0 || _filters.contains(k))
              FilterChip(
                label: Text('$label (${fmtNum(_n(counts[k]))})'),
                selected: _filters.contains(k),
                onSelected: (v) => setState(() {
                  v ? _filters.add(k) : _filters.remove(k);
                  _sel.clear();
                }),
              ),
          if (_sel.isNotEmpty) ...[
            Text('المحدّد: ${fmtNum(_sel.length)}', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextButton(onPressed: () => _bulk(act, _filters.contains('arch')), child: Text(_filters.contains('arch') ? 'استرجاع' : 'أرشفة')),
            TextButton(onPressed: () => showDialog<void>(context: context, builder: (_) => LabelsDialog(ids: _sel.toList())).then((_) => mounted ? setState(() {}) : null), child: const Text('ملصقات الباركود')),
            TextButton(onPressed: () => setState(_sel.clear), child: const Text('إلغاء التحديد')),
          ],
        ]),
      ),
      const SizedBox(height: 6),
      Expanded(
        child: rows.isEmpty
            ? const Center(child: Text('لا توجد مواد مطابقة.'))
            : ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: rows.length + (total > rows.length ? 1 : 0),
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  if (i >= rows.length) return TextButton(onPressed: () => setState(() => _limit += 200), child: Text('عرض المزيد (${fmtNum(rows.length)} من ${fmtNum(total)})'));
                  return _tile(context, act, rows[i], owner);
                },
              ),
      ),
    ]);
  }

  Widget _tile(BuildContext context, RegistryActions act, Map<String, dynamic> r, bool owner) {
    final id = r['id'] as int;
    final price = _n(r['price']);
    final bc = (r['bc'] as List).length;
    Widget icon(IconData i, String tip, VoidCallback on) => IconButton(tooltip: tip, visualDensity: VisualDensity.compact, icon: Icon(i, size: 17), onPressed: on);
    return SizedBox(
      height: 52,
      child: Row(children: [
        SizedBox(width: 36, child: Checkbox(value: _sel.contains(id), onChanged: (v) => setState(() => v == true ? _sel.add(id) : _sel.remove(id)))),
        SizedBox(width: 52, child: Text('${r['n']}', textAlign: TextAlign.center, style: TextStyle(color: context.cTextSub, fontSize: 12))),
        Expanded(
          child: InkWell(
            onTap: () => _edit(act, id, owner),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['name']}', textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text([if ('${r['dept']}'.isNotEmpty) '${r['dept']}', if (r['inc'] == true) 'ناقصة التفاصيل', if (_n(r['sim']) > 0) 'تشابه: ${r['sim']}'].join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.cTextSub, fontSize: 11)),
            ]),
          ),
        ),
        SizedBox(width: 160, child: TextButton(onPressed: () => _count(act, r), child: Text('${r['stock']}', maxLines: 1, overflow: TextOverflow.ellipsis))),
        SizedBox(width: 120, child: TextButton(onPressed: () => _edit(act, id, owner), child: Text(price > 0 ? fmtNum(price) : 'بلا سعر', style: TextStyle(fontWeight: FontWeight.w800, color: price > 0 ? null : Colors.orange)))),
        icon(LucideIcons.pencil, 'تعديل', () => _edit(act, id, owner)),
        icon(LucideIcons.gitMerge, 'ضم لمادة أخرى', () => _merge(act, r)),
        Badge(isLabelVisible: bc > 0, label: Text('$bc'), child: icon(LucideIcons.barcode, bc > 0 ? 'الباركود' : 'ربط باركود', () => _barcode(act, r))),
        icon(r['arch'] == true ? LucideIcons.archiveRestore : LucideIcons.archive, r['arch'] == true ? 'استرجاع من الأرشيف' : 'أرشفة', () => _archive(act, r)),
        icon(LucideIcons.trash2, 'حذف', () => _delete(act, r)),
      ]),
    );
  }
}
