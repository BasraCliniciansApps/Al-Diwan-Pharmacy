import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../ui_bits.dart';

int _iv(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

String _qty(Map<String, dynamic> p) {
  final q = _iv(p['qty']), l = _iv(p['loose']);
  final st = (p['subType'] ?? '').toString();
  return l > 0 ? '$q + $l ${st.isEmpty ? 'جزء' : st}' : '$q';
}

/// مفتاح التبديل بين عرض الجدول وعرض البطاقات.
class ViewToggle extends StatelessWidget {
  const ViewToggle({super.key, required this.cards, required this.onChanged});
  final bool cards;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget b(bool isCards, IconData ic, String tip) {
      final on = cards == isCards;
      return Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onChanged(isCards),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: on ? DiwanColors.navy : context.cSurface, borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? DiwanColors.navy : context.cBorder)),
            child: Icon(ic, size: 19, color: on ? DiwanColors.gold : context.cTextSub),
          ),
        ),
      );
    }

    return Row(mainAxisSize: MainAxisSize.min, children: [b(false, LucideIcons.table, 'عرض جدول'), const SizedBox(width: 6), b(true, LucideIcons.layoutGrid, 'عرض بطاقات')]);
  }
}

/// بطاقة مادة: صورة، الاسم بصيغة الويب، السعر بموضع ثابت، الكمية والحالة.
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.p, required this.r, required this.selected, required this.onTap});
  final Map<String, dynamic> p;
  final CatalogRow r;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final img = (p['img'] ?? '').toString();
    Widget chip(String t, Color c) => Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: c.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)), child: Text(t, style: TextStyle(color: c, fontSize: 11, fontWeight: FontWeight.w700)));
    final status = r.arch ? chip('مؤرشفة', context.cTextSub) : !r.inStock ? chip('غير متوفر', DiwanColors.danger) : r.expired ? chip('منتهية', DiwanColors.danger) : r.low ? chip('قليلة', DiwanColors.goldDark) : r.m6 ? chip('تنتهي قريباً', DiwanColors.goldDark) : chip('متوفر', DiwanColors.success);
    Widget ph() => Icon(LucideIcons.pill, size: 34, color: context.cTextSub);
    return DCard(
      onTap: onTap,
      selected: selected,
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          height: 104,
          decoration: BoxDecoration(color: DiwanColors.bg.withValues(alpha: context.isDark ? 0.1 : 1), borderRadius: BorderRadius.circular(10)),
          clipBehavior: Clip.antiAlias,
          child: img.startsWith('http') ? Image.network(img, fit: BoxFit.contain, cacheWidth: 260, errorBuilder: (_, _, _) => ph()) : ph(),
        ),
        const SizedBox(height: 8),
        SizedBox(height: 38, child: Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, height: 1.3))),
        const Spacer(),
        Row(children: [
          Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text(fmtNum(_iv(p['price'])), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))))),
          status,
        ]),
        const SizedBox(height: 4),
        Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('الكمية: ${_qty(p)}', style: TextStyle(color: context.cTextSub, fontSize: 12)))),
      ]),
    );
  }
}
