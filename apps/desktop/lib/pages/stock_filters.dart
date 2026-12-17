import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// قائمة منسدلة لاختيار القسم بجانب مربع البحث: «كل الأقسام» ثم أقسام الصيدلية (deptList في الويب).
class DeptDropdown extends StatelessWidget {
  const DeptDropdown({super.key, required this.depts, required this.active, required this.onSelect});
  final List<String> depts;
  final String? active; // null = كل الأقسام
  final ValueChanged<String?> onSelect;
  @override
  Widget build(BuildContext context) {
    final on = active != null;
    return PopupMenuButton<String>(
      tooltip: 'اختيار القسم',
      position: PopupMenuPosition.under,
      offset: const Offset(0, 6),
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 360),
      onSelected: (v) => onSelect(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        for (final d in ['', ...depts])
          PopupMenuItem<String>(
            value: d,
            child: Row(children: [
              Expanded(child: Text(d.isEmpty ? 'كل الأقسام' : d, style: TextStyle(fontWeight: (active ?? '') == d ? FontWeight.w800 : FontWeight.w600))),
              if ((active ?? '') == d) const Icon(LucideIcons.check, size: 16, color: DiwanColors.goldDark),
            ]),
          ),
      ],
      child: Container(
        height: 44,
        width: 230,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: on ? DiwanColors.navy : context.cSurface, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? DiwanColors.navy : context.cBorder)),
        child: Row(children: [
          Icon(LucideIcons.layers, size: 17, color: on ? DiwanColors.gold : context.cTextSub),
          const SizedBox(width: 8),
          Expanded(child: Text(active ?? 'كل الأقسام', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: on ? DiwanColors.gold : context.cTitle))),
          Icon(LucideIcons.chevronDown, size: 17, color: on ? DiwanColors.gold : context.cTextSub),
        ]),
      ),
    );
  }
}

/// زر مربّع بأيقونة (الفرز / التصفية) مع شارة عدّاد اختيارية.
class IconSquare extends StatelessWidget {
  const IconSquare({super.key, required this.icon, required this.tip, required this.onTap, this.on = false, this.badge = 0, this.accent = false});
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool on, accent;
  final int badge;
  @override
  Widget build(BuildContext context) {
    final fg = accent && on ? DiwanColors.navy : (on ? DiwanColors.gold : context.cTextSub);
    final bg = accent && on ? DiwanColors.gold : (on ? DiwanColors.navy : context.cSurface);
    return Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(child: Container(decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? bg : context.cBorder)), child: Icon(icon, size: 19, color: fg))),
            if (badge > 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(constraints: const BoxConstraints(minWidth: 18), height: 18, padding: const EdgeInsets.symmetric(horizontal: 5), alignment: Alignment.center, decoration: BoxDecoration(color: DiwanColors.danger, borderRadius: BorderRadius.circular(9)), child: Text('$badge', style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800))),
              ),
          ]),
        ),
      ),
    );
  }
}

/// الفلاتر المفعّلة كشرائح قابلة للإزالة + «مسح الكل» (كما renderFilterChips في الويب).
class ActiveFilters extends StatelessWidget {
  const ActiveFilters({super.key, required this.q, required this.onChanged});
  final StockQuery q;
  final ValueChanged<StockQuery> onChanged;
  @override
  Widget build(BuildContext context) {
    final chips = <Widget>[];
    Widget chip(String t, VoidCallback rm) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: rm,
            child: Container(
              height: 30,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: DiwanColors.goldSoft.withValues(alpha: context.isDark ? 0.2 : 1), borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Directionality(textDirection: TextDirection.ltr, child: Text(t, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: context.cTitle))),
                const SizedBox(width: 6),
                Icon(LucideIcons.x, size: 14, color: context.cTextSub),
              ]),
            ),
          ),
        );
    for (final b in q.brands) {
      chips.add(chip(b, () => onChanged(q.copyWith(brands: {...q.brands}..remove(b)))));
    }
    for (final f in q.forms) {
      chips.add(chip(f, () => onChanged(q.copyWith(forms: {...q.forms}..remove(f)))));
    }
    for (final d in q.depts) {
      chips.add(chip(d, () => onChanged(q.copyWith(depts: {...q.depts}..remove(d)))));
    }
    for (final c in q.cats) {
      chips.add(chip(c, () => onChanged(q.copyWith(cats: {...q.cats}..remove(c)))));
    }
    if (q.inStock) chips.add(chip('متوفر فقط', () => onChanged(q.copyWith(inStock: false))));
    if (q.noCost) chips.add(chip('بلا سعر شراء', () => onChanged(q.copyWith(noCost: false))));
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
      child: Wrap(runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        ...chips,
        TextButton(onPressed: () => onChanged(q.copyWith(cats: {}, depts: {}, brands: {}, forms: {}, inStock: false, noCost: false)), child: const Text('مسح الكل')),
      ]),
    );
  }
}

/// نافذة الترتيب (SORT_GROUPS في الويب): صف واحد مختار، و«إلغاء الترتيب» يعيد الافتراضي.
Future<void> showSortDialog(BuildContext context, {required StockFacets f, required String current, required ValueChanged<String> onPick}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 620),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
            child: Row(children: [
              Expanded(child: Text('ترتيب المواد', style: ruqaa(size: 20, color: ctx.cTitle))),
              IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(LucideIcons.x, size: 18)),
            ]),
          ),
          Flexible(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), shrinkWrap: true, children: [
              for (final (g, ks) in f.sortGroups) ...[
                Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 6), child: Text(g, style: TextStyle(color: ctx.cTextSub, fontWeight: FontWeight.w800, fontSize: 12.5))),
                Container(
                  decoration: BoxDecoration(color: ctx.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: ctx.cBorder)),
                  child: Column(children: [
                    for (final k in ks)
                      InkWell(
                        onTap: () {
                          onPick(k);
                          Navigator.pop(ctx);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(children: [
                            Expanded(child: Text(f.sorts[k] ?? k, style: TextStyle(fontWeight: current == k ? FontWeight.w800 : FontWeight.w600))),
                            if (current == k) const Icon(LucideIcons.check, size: 18, color: DiwanColors.goldDark),
                          ]),
                        ),
                      ),
                  ]),
                ),
              ],
              if (current.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton(
                    onPressed: () {
                      onPick('');
                      Navigator.pop(ctx);
                    },
                    child: const Text('إلغاء الترتيب (الافتراضي)'),
                  ),
                ),
            ]),
          ),
        ]),
      ),
    ),
  );
}

/// نافذة التصفية الموحّدة (renderFilterSheet في الويب): مفاتيح تشغيل، الشكل الدوائي، الأقسام والتصنيفات، الشركة.
/// كل تغيير يُطبَّق فوراً، والزر السفلي يعرض عدد النتائج الحيّ.
Future<void> showFilterDialog(BuildContext context, {required CatalogEngine engine, required StockQuery initial, required bool owner, required ValueChanged<StockQuery> onChanged}) {
  final f = engine.facets(initial);
  return showDialog<void>(
    context: context,
    builder: (ctx) {
      var q = initial;
      final brandQ = TextEditingController();
      final formQ = TextEditingController();
      return StatefulBuilder(builder: (ctx, set) {
        void apply(StockQuery n) {
          set(() => q = n);
          onChanged(n);
        }

        Set<String> tog(Set<String> s, String v) => s.contains(v) ? ({...s}..remove(v)) : {...s, v};
        Widget sw(String t, bool v, ValueChanged<bool> on) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700))), Switch(value: v, onChanged: on)]),
            );
        Widget multi(String title, List<(String, int)> items, Set<String> sel, ValueChanged<String> toggle, {TextEditingController? search, bool ltr = false}) {
          if (items.isEmpty) return const SizedBox.shrink();
          final s = (search?.text ?? '').trim().toLowerCase();
          final shown = s.isEmpty ? items : [for (final i in items) if (i.$1.toLowerCase().contains(s)) i];
          final summary = sel.isEmpty ? 'الكل' : (sel.length == 1 ? sel.first : '${sel.length} مختارة');
          return Container(
            margin: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(color: ctx.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: sel.isEmpty ? ctx.cBorder : DiwanColors.gold)),
            child: Theme(
              data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(summary, style: TextStyle(color: ctx.cTextSub, fontSize: 12.5)),
                children: [
                  if (items.length > 8 && search != null)
                    Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 6), child: TextField(controller: search, decoration: const InputDecoration(hintText: 'ابحث...', isDense: true), onChanged: (_) => set(() {}))),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 240),
                    child: ListView(shrinkWrap: true, children: [
                      for (final (name, n) in shown)
                        CheckboxListTile(
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: sel.contains(name),
                          onChanged: (_) => toggle(name),
                          title: ltr ? Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(name))) : Text(name),
                          secondary: Text('$n', style: TextStyle(color: ctx.cTextSub, fontWeight: FontWeight.w700)),
                        ),
                    ]),
                  ),
                ],
              ),
            ),
          );
        }

        final treeCount = q.depts.length + q.cats.length;
        final total = engine.query(q).length;
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 700),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
                child: Row(children: [
                  Expanded(child: Text('تصفية الأصناف', style: ruqaa(size: 20, color: ctx.cTitle))),
                  IconButton(onPressed: () => Navigator.pop(ctx), icon: const Icon(LucideIcons.x, size: 18)),
                ]),
              ),
              Flexible(
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), shrinkWrap: true, children: [
                  sw('المتوفر فقط', q.inStock, (v) => apply(q.copyWith(inStock: v))),
                  if (owner) sw('بلا سعر شراء', q.noCost, (v) => apply(q.copyWith(noCost: v))),
                  multi('الشكل الدوائي', f.forms, q.forms, (v) => apply(q.copyWith(forms: tog(q.forms, v))), search: formQ, ltr: true),
                  Container(
                    margin: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(color: ctx.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: treeCount == 0 ? ctx.cBorder : DiwanColors.gold)),
                    child: Theme(
                      data: Theme.of(ctx).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        title: const Text('الأقسام والتصنيفات', style: TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text(treeCount == 0 ? 'الكل' : '$treeCount مختارة', style: TextStyle(color: ctx.cTextSub, fontSize: 12.5)),
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 300),
                            child: ListView(shrinkWrap: true, children: [
                              for (final d in f.tree) ...[
                                if (d.k != '__other')
                                  CheckboxListTile(dense: true, controlAffinity: ListTileControlAffinity.leading, value: q.depts.contains(d.k), onChanged: (_) => apply(q.copyWith(depts: tog(q.depts, d.k))), title: Text(d.n, style: const TextStyle(fontWeight: FontWeight.w800)), secondary: Text('${d.count}', style: TextStyle(color: ctx.cTextSub, fontWeight: FontWeight.w700)))
                                else
                                  Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 2), child: Text(d.n, style: TextStyle(color: ctx.cTextSub, fontWeight: FontWeight.w800, fontSize: 12.5))),
                                for (final c in d.cats)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(start: 22),
                                    child: CheckboxListTile(dense: true, controlAffinity: ListTileControlAffinity.leading, value: q.cats.contains(c.k), onChanged: (_) => apply(q.copyWith(cats: tog(q.cats, c.k))), title: Text(c.n), secondary: Text('${c.count}', style: TextStyle(color: ctx.cTextSub, fontWeight: FontWeight.w700))),
                                  ),
                              ],
                            ]),
                          ),
                        ],
                      ),
                    ),
                  ),
                  multi('الشركة', f.brands, q.brands, (v) => apply(q.copyWith(brands: tog(q.brands, v))), search: brandQ, ltr: true),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: Row(children: [
                  OutlinedButton(onPressed: q.filterCount == 0 ? null : () => apply(q.copyWith(cats: {}, depts: {}, brands: {}, forms: {}, inStock: false, noCost: false)), child: const Text('مسح الكل')),
                  const SizedBox(width: 12),
                  Expanded(child: FilledButton(onPressed: () => Navigator.pop(ctx), child: Text('عرض $total صنف'))),
                ]),
              ),
            ]),
          ),
        );
      });
    },
  );
}
