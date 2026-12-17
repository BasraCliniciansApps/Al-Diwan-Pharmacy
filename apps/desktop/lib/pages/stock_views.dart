import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../ui_bits.dart';

int _iv(dynamic v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;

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

/// ألوان شارات الشكل الدوائي (من style.css: badge-*).
(Color, Color) badgeColors(String cls) => switch (cls) {
      'badge-cream' => (const Color(0xFFE0F2FE), const Color(0xFF0369A1)),
      'badge-oint' => (const Color(0xFFFEF3C7), const Color(0xFF92400E)),
      'badge-gel' => (const Color(0xFFCCFBF1), const Color(0xFF0F766E)),
      'badge-oral' => (const Color(0xFFF3E8FF), const Color(0xFF7E22CE)),
      'badge-syrup' => (const Color(0xFFFCE7F3), const Color(0xFFBE185D)),
      'badge-wash' => (const Color(0xFFDCFCE7), const Color(0xFF15803D)),
      'badge-spray' => (const Color(0xFFE0E7FF), const Color(0xFF4338CA)),
      'badge-inj' => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      _ => (const Color(0xFFE5E7EB), const Color(0xFF374151)),
    };

/// بطاقة المادة بنفس تصميم بطاقة الهاتف (bento-card): صورة، شارة الشكل أعلى اليسار، نقطة الحالة أعلى اليمين،
/// الشركة ثم الاسم ثم السعر ثم «العبوة | الشكل»، وشريط الكمية (للمالك/من يملك صلاحية التعديل؛ معطّل في هذه المرحلة).
class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.p, required this.r, required this.selected, required this.onTap, this.showStepper = false});
  final Map<String, dynamic> p;
  final CatalogRow r;
  final bool selected;
  final bool showStepper;
  final VoidCallback onTap;

  static const cardHeight = 344.0;

  @override
  Widget build(BuildContext context) {
    final img = (p['img'] ?? '').toString();
    final dot = !r.inStock ? DiwanColors.danger : (r.low ? const Color(0xFFF59E0B) : DiwanColors.success);
    final (bb, bf) = badgeColors(r.badgeCls);
    final price = _iv(p['price']);
    Widget ph() => const Icon(LucideIcons.pill, size: 40, color: Color(0xFF94A3B8));
    final dark = context.isDark;
    return Material(
      color: context.cSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: selected ? DiwanColors.gold : context.cBorder, width: selected ? 2 : 1)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 140,
            child: Stack(children: [
              Positioned.fill(
                child: Container(
                  color: dark ? const Color(0xFF1B2540) : const Color(0xFFF5F7FB),
                  padding: const EdgeInsets.all(12),
                  child: img.startsWith('http') ? Image.network(img, fit: BoxFit.contain, cacheWidth: 300, errorBuilder: (_, _, _) => ph()) : ph(),
                ),
              ),
              Positioned(
                top: 10,
                right: 10,
                child: Container(width: 10, height: 10, decoration: BoxDecoration(color: dot, shape: BoxShape.circle, boxShadow: [BoxShadow(color: context.cSurface, spreadRadius: 3)])),
              ),
              Positioned(
                top: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(color: bb, borderRadius: BorderRadius.circular(7)),
                  child: Text(r.badgeText, maxLines: 1, style: TextStyle(color: bf, fontSize: 12, fontWeight: FontWeight.w800)),
                ),
              ),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(r.brand, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: DiwanColors.goldDark)),
                const SizedBox(height: 3),
                SizedBox(height: 40, child: Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: TextStyle(fontSize: 14.7, fontWeight: FontWeight.w800, height: 1.35, color: dark ? DiwanColors.darkText : DiwanColors.navy))),
                const SizedBox(height: 10),
                Text(price > 0 ? '${fmtNum(price)} د.ع' : '0 د.ع', style: const TextStyle(fontSize: 14.4, fontWeight: FontWeight.w900, color: Color(0xFFB45309))),
                const SizedBox(height: 5),
                Align(
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(color: dark ? const Color(0xFF22304F) : const Color(0xFFEAEEF6), borderRadius: BorderRadius.circular(7)),
                    child: Directionality(textDirection: TextDirection.ltr, child: Text(r.pack.isEmpty ? '—' : r.pack, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: dark ? DiwanColors.darkTextSub : DiwanColors.navySoft))),
                  ),
                ),
                const Spacer(),
                _Stepper(qty: r.qtyShort, enabled: showStepper),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

/// شريط الكمية كما في الهاتف: [+] الرقم [−]. يظهر لمن يملك صلاحية تعديل المخزون، لكنه للقراءة فقط الآن (يُفعّل في م4).
class _Stepper extends StatelessWidget {
  const _Stepper({required this.qty, required this.enabled});
  final String qty;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    Widget btn(String t) => Opacity(
          opacity: 0.4,
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.cBorder)),
            child: Text(t, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: context.cTitle)),
          ),
        );
    final num = Expanded(child: Directionality(textDirection: TextDirection.ltr, child: Center(child: Text(qty, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16.8, color: context.cTitle)))));
    return SizedBox(
      height: 44,
      child: enabled
          ? Tooltip(message: 'تعديل الكمية يُفعَّل في مرحلة لاحقة', child: Row(children: [btn('−'), num, btn('+')]))
          : Row(children: [const SizedBox(width: 44), num, const SizedBox(width: 44)]),
    );
  }
}
