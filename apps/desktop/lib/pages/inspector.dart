import 'package:diwan_ui/diwan_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'stock_views.dart' show badgeColors;

/// فاحص المادة بتصميم ورقة المادة في الهاتف (openSheet). كل البيانات تأتي جاهزة من دوال الويب عبر CatalogEngine.sheet.
/// أزرار الكتابة تظهر في مواضعها لمن يملك الصلاحية لكنها معطّلة حتى مراحلها (لا كتابة قبل م2).
class Inspector extends StatelessWidget {
  const Inspector({super.key, required this.s, required this.canEdit, required this.onClose, required this.onOpen});
  final Map<String, dynamic> s;
  final bool canEdit;
  final VoidCallback onClose;
  final ValueChanged<int> onOpen;

  String _s(String k) => (s[k] ?? '').toString();

  @override
  Widget build(BuildContext context) {
    final inStock = s['inStock'] == true;
    final (bb, bf) = badgeColors(_s('badgeCls'));
    final img = _s('img');
    final priceNum = (s['priceNum'] as num?) ?? 0;
    final alts = (s['alts'] as List? ?? const []).cast<Map<String, dynamic>>();
    final dark = context.isDark;

    Widget chip(String t, Color bg, Color fg) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3), decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)), child: Text(t, style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w800)));
    Widget card({required Widget child, bool accent = false}) => Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(color: dark ? const Color(0xFF1B2540) : const Color(0xFFF7F8FC), borderRadius: BorderRadius.circular(14), border: Border.all(color: context.cBorder)),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(14), child: child)),
              if (accent) Container(width: 3, color: DiwanColors.gold),
            ]),
          ),
        );
    Widget label(String t) => Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t, style: TextStyle(color: context.cTextSub, fontSize: 12.5, fontWeight: FontWeight.w700)));
    Widget ltr(String t, {TextStyle? st}) => Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: SelectableText(t, style: st)));

    final qtyStepper = Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.cBorder)),
      child: Row(children: [
        _sq(context, '−'),
        Expanded(child: Center(child: Text('${_s('qtyLabel')}${s['retail'] == true ? '  ✎' : ''}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: context.cTitle, decoration: s['retail'] == true ? TextDecoration.underline : null, decorationStyle: TextDecorationStyle.dotted)))),
        _sq(context, '+'),
      ]),
    );

    final exp = (s['expiry'] as List? ?? const []).cast<Map<String, dynamic>>();
    final pricing = (s['pricing'] as List? ?? const []).cast<List>();
    final batchPrices = (s['batchPrices'] as List? ?? const []).cast<List>();
    final lp = s['lastPurchase'] as Map<String, dynamic>?;

    Color tone(String c) => c == 'bad' ? DiwanColors.danger : c == 'good' ? DiwanColors.success : context.cTitle;
    Widget prow(List r) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${r[0]}', style: TextStyle(color: context.cTextSub, fontSize: 13)),
            const SizedBox(width: 10),
            Expanded(child: Text('${r[1]}', textAlign: TextAlign.left, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: tone('${r[2]}')))),
          ]),
        );

    Widget actBtn(IconData ic, String t, String tip, {bool danger = false}) => Tooltip(
          message: tip,
          child: Opacity(
            opacity: 0.5,
            child: Container(
              height: 46,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: danger ? const Color(0xFFFEE2E2) : context.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: danger ? const Color(0xFFFECACA) : context.cBorder)),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(ic, size: 16, color: danger ? const Color(0xFFB91C1C) : context.cTitle),
                const SizedBox(width: 8),
                Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: danger ? const Color(0xFFB91C1C) : context.cTitle))),
              ]),
            ),
          ),
        );

    return Container(
      margin: const EdgeInsets.fromLTRB(0, 14, 16, 16),
      decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.cBorder)),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 0),
          child: Row(children: [
            Expanded(child: Text('فاحص المادة', style: ruqaa(size: 18, color: context.cTitle))),
            IconButton(onPressed: onClose, icon: const Icon(LucideIcons.x, size: 18)),
          ]),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
            // الترويسة: الصورة + الشركة + الاسم + السعر + الشارات
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              InkWell(
                onTap: img.startsWith('http') ? () => showDialog<void>(context: context, builder: (c) => Dialog(child: InteractiveViewer(child: Padding(padding: const EdgeInsets.all(16), child: Image.network(img, fit: BoxFit.contain))))) : null,
                child: Container(
                  width: 112,
                  height: 112,
                  decoration: BoxDecoration(color: dark ? const Color(0xFF1B2540) : const Color(0xFFF5F7FB), borderRadius: BorderRadius.circular(14), border: Border.all(color: context.cBorder)),
                  clipBehavior: Clip.antiAlias,
                  padding: const EdgeInsets.all(8),
                  child: img.startsWith('http') ? Image.network(img, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Icon(LucideIcons.pill, size: 34, color: Color(0xFF94A3B8))) : const Icon(LucideIcons.pill, size: 34, color: Color(0xFF94A3B8)),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(_s('brand'), style: const TextStyle(color: DiwanColors.goldDark, fontWeight: FontWeight.w800, fontSize: 13)),
                  const SizedBox(height: 2),
                  ltr(_s('name'), st: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.3, color: context.cTitle)),
                  const SizedBox(height: 4),
                  Text('${_s('price')} د.ع', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 22, color: context.cTitle)),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    inStock ? chip('متوفر (${_s('qtyBadge')})', const Color(0xFFDCFCE7), const Color(0xFF15803D)) : chip('نافذ (0)', const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
                    chip(_s('badge'), bb, bf),
                  ]),
                ]),
              ),
            ]),
            card(
              accent: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                label('التركيب والاستخدام الطبي'),
                if (_s('active').isNotEmpty) ltr(_s('active'), st: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                if (_s('details').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: SelectableText(_s('details'))),
                const SizedBox(height: 10),
                label('العبوة | الشكل الدوائي'),
                ltr(_s('pack'), st: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
              ]),
            ),
            if (canEdit)
              Container(
                margin: const EdgeInsets.only(top: 12),
                decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.cBorder)),
                clipBehavior: Clip.antiAlias,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(height: 3, color: DiwanColors.gold),
                  Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [const Icon(LucideIcons.settings, size: 17), const SizedBox(width: 8), Text('تحكم الصيدلي المباشر', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: context.cTitle))]),
                  const SizedBox(height: 12),
                  Row(children: [
                    Text('الكمية', style: TextStyle(fontWeight: FontWeight.w800, color: context.cTitle)),
                    const SizedBox(width: 10),
                    if (s['low'] == true) Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xFFFFF1DC), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0xFFF4B73F))), child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(LucideIcons.triangleAlert, size: 14, color: Color(0xFFB45309)), SizedBox(width: 6), Text('كمية قليلة', style: TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.w800, fontSize: 12.5))])),
                  ]),
                  const SizedBox(height: 8),
                  Tooltip(message: 'تعديل الكمية يُفعَّل في م2 عبر حركات المخزون', child: qtyStepper),
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(LucideIcons.calendar, size: 16, color: context.cTextSub),
                    const SizedBox(width: 8),
                    Text(exp.length > 1 ? 'تواريخ النفاذ' : 'تاريخ النفاذ', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700, fontSize: 13)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: exp.isEmpty
                          ? Text('غير محدد', style: TextStyle(color: context.cTextSub))
                          : Wrap(spacing: 6, runSpacing: 6, children: [
                              for (final e in exp)
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                  decoration: BoxDecoration(color: _hex(e['bg'] as String), borderRadius: BorderRadius.circular(6)),
                                  child: Text('\u2066${e['d']}\u2069${(e['n'] as String).isNotEmpty ? ' × \u2067${e['n']}\u2069' : ''}', style: TextStyle(color: _hex(e['fg'] as String), fontSize: 12.5, fontWeight: FontWeight.w700)),
                                ),
                            ]),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: context.cBorder)),
                    child: Theme(
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        leading: const Icon(LucideIcons.wallet, size: 18),
                        title: Text('التسعير', style: TextStyle(fontWeight: FontWeight.w800, color: context.cTitle)),
                        trailing: Text('${priceNum > 0 ? '${_s('price')} د.ع · ' : ''}${_s('pricingShort')}', style: TextStyle(color: context.cTextSub, fontSize: 12.5, fontWeight: FontWeight.w700)),
                        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        children: [
                          for (final r in pricing) prow(r),
                          if (_s('formula').isNotEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(_s('formula'), style: TextStyle(color: context.cTextSub, fontSize: 12.5))),
                          if (batchPrices.isNotEmpty) ...[
                            Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: Text('أسعار الدفعات', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w800, fontSize: 12.5))),
                            for (final r in batchPrices) prow(r),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_s('curCost').isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(children: [
                      Icon(LucideIcons.wallet, size: 16, color: context.cTextSub),
                      const SizedBox(width: 8),
                      Text('سعر الشراء الحالي', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700, fontSize: 13)),
                      const Spacer(),
                      Text('${_s('curCost')} د.ع', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ]),
                  ],
                  const SizedBox(height: 10),
                  if (lp != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: dark ? const Color(0xFF12301F) : const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(10)),
                      child: Text('آخر وارد: ${lp['supplier']} — ${lp['date']} — ${lp['qty']} عبوة${(lp['cost'] as String).isNotEmpty ? ' × ${lp['cost']}' : ''}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: dark ? const Color(0xFF86EFAC) : const Color(0xFF065F46))),
                    )
                  else
                    Row(children: [Icon(LucideIcons.packageOpen, size: 16, color: context.cTextSub), const SizedBox(width: 8), Text('آخر وارد', style: TextStyle(color: context.cTextSub, fontWeight: FontWeight.w700, fontSize: 13)), const SizedBox(width: 10), Text('لا يوجد وارد مسجّل', style: TextStyle(color: context.cTextSub))]),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisExtent: 46,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    children: [
                      actBtn(LucideIcons.pencil, 'تعديل الصنف', 'يُفعَّل في م4'),
                      actBtn(LucideIcons.trash2, 'منتهي / تالف', 'يُفعَّل في م3'),
                      actBtn(LucideIcons.arrowLeftRight, 'مناقلة', 'يُفعَّل في م3'),
                      actBtn(LucideIcons.undo2, 'إرجاع لمذخر', 'يُفعَّل في م3'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  actBtn(LucideIcons.trash2, 'حذف الصنف', 'يُفعَّل في م4', danger: true),
                  ])),
                ]),
              ),
            if (s['retail'] == true)
              card(
                accent: true,
                child: Row(children: [
                  const Icon(LucideIcons.puzzle, size: 17),
                  const SizedBox(width: 8),
                  Expanded(child: Text('تُباع بالتجزئة: ${_s('subType')} بسعر ${_s('subPrice')} د.ع (العبوة = ${s['subCount']} ${_s('subType')})', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
                ]),
              ),
            if (alts.isNotEmpty)
              card(
                accent: true,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  label('بدائل بنفس المادة الفعالة (${alts.length})'),
                  for (final a in alts)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => onOpen((a['id'] as num).toInt()),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(color: context.cSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.cBorder)),
                          child: Row(children: [
                            Container(width: 9, height: 9, decoration: BoxDecoration(color: a['inStock'] == true ? DiwanColors.success : DiwanColors.danger, shape: BoxShape.circle)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${a['name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)))),
                                Directionality(textDirection: TextDirection.ltr, child: Align(alignment: Alignment.centerRight, child: Text('${a['brand']}${(a['price'] as String).isNotEmpty ? ' | ${a['price']} د.ع' : ''}${a['inStock'] == true ? '' : ' | نافذ'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.cTextSub, fontSize: 12.5)))),
                              ]),
                            ),
                            const SizedBox(width: 8),
                            Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: dark ? const Color(0xFF22304F) : const Color(0xFFEAEEF6), borderRadius: BorderRadius.circular(7)), child: Directionality(textDirection: TextDirection.ltr, child: Text('${a['meta']}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)))),
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _sq(BuildContext context, String t) => Opacity(
        opacity: 0.45,
        child: Container(width: 38, height: 38, alignment: Alignment.center, decoration: BoxDecoration(color: DiwanColors.gold, borderRadius: BorderRadius.circular(10)), child: Text(t, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: DiwanColors.navy))),
      );

  static Color _hex(String h) => Color(int.parse('FF${h.replaceFirst('#', '')}', radix: 16));
}
