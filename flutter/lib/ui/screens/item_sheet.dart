// data.js openSheet + pricingInfoHtml, without the edit/action buttons.
import 'package:flutter/material.dart';

import '../../core/alternatives.dart';
import '../../core/display.dart';
import '../../core/js.dart';
import '../../core/pricing.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'stock_forms.dart';

Future<void> showItemSheet(BuildContext context, String id) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      barrierLabel: 'إغلاق',
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (c) => ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .9), child: _SheetBody(id)),
    );

/// Tapping an alternative shows it in the same sheet, from the top (web).
class _SheetBody extends StatefulWidget {
  const _SheetBody(this.id);
  final String id;
  @override
  State<_SheetBody> createState() => _SheetBodyState();
}

class _SheetBodyState extends State<_SheetBody> {
  late String _id = widget.id;

  @override
  Widget build(BuildContext context) => ItemCard(_id, key: ValueKey(_id), onOpen: (id) => setState(() => _id = id));
}

class ItemCard extends StatelessWidget {
  const ItemCard(this.id, {super.key, required this.onOpen});
  final String id;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.product(id);
    if (p == null) return SizedBox(height: 140, child: Center(child: Text('لم تعد المادة موجودة', style: ts(15, FontWeight.w700, textSub))));
    final badge = s.forms.badge(p);
    final (badgeBg, badgeFg) = badgeColors(badge.cls);
    final inStock = isInStock(p);
    final count = intOf(p['loose']) > 0 && hasRetail(p) ? '${intOf(p['qty'])} + ${intOf(p['loose'])}' : (truthy(p['qty']) ? jsStr(p['qty']) : '0');
    final tag = !s.seesStock ? (inStock ? 'متوفر' : 'غير متوفر') : (inStock ? 'متوفر ($count)' : 'نافذ (0)');
    final pack = s.forms.packLine(p);
    final alts = getAlternatives(p, s.products);

    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(20, 10, 20, 30 + MediaQuery.paddingOf(context).bottom),
      children: [
        Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0xFFCBD5E1), borderRadius: BorderRadius.circular(3)))),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: GestureDetector(
            onTap: () => Navigator.pop(context),
            child: Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.center,
              width: 80,
              decoration: BoxDecoration(color: const Color(0xFFF1F4F9), borderRadius: BorderRadius.circular(10)),
              child: Text('‹ رجوع', style: ts(13, FontWeight.w700, navy)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 112,
            height: 112,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
            child: truthy(p['img']) ? ProductImage(p['img'], placeholder: 44) : Center(child: Text('بدون صورة', style: ts(13, FontWeight.w700, textSub))),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(str(p['brand']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12.8, FontWeight.w800, goldDark)),
              SizedBox(
                width: double.infinity,
                child: Text(str(p['name']), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(20, FontWeight.w800, navy, 1.3)),
              ),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(truthy(p['price']) ? fmtNum(p['price']) : '0', key: const Key('sheetPrice'), style: ts(24, FontWeight.w800, navy)),
                const SizedBox(width: 4),
                Text('د.ع', style: ts(13, FontWeight.w700, textSub)),
              ]),
              const SizedBox(height: 4),
              Wrap(spacing: 6, runSpacing: 4, children: [
                Pill(tag, hex(inStock ? '#dcfce7' : '#fee2e2'), hex(inStock ? '#15803d' : '#b91c1c'), size: 12.8),
                if (badge.txt.isNotEmpty) Pill(badge.txt, badgeBg, badgeFg, size: 12.8),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        _Section(children: [
          _h('التركيب والاستخدام الطبي'),
          if (truthy(p['activeIngredient'])) _ltr(jsStr(p['activeIngredient'])),
          if (truthy(p['details'])) Text(jsStr(p['details']), style: ts(15.5, FontWeight.w500, textMain, 1.6)),
          const SizedBox(height: 10),
          _h('العبوة | الشكل الدوائي'),
          _ltr(pack),
        ]),
        // As on the web, quantity and expiry are shown here to editors only.
        if (s.can('stockEdit') && s.seesStock) ...[const SizedBox(height: 14), _AdminBox(p)],
        StockButtons(p),
        if (hasRetail(p)) ...[
          const SizedBox(height: 14),
          _Section(children: [
            Text.rich(
              TextSpan(children: [
                const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 6), child: Ic('lu_puzzle', size: 16, color: textMain))),
                const TextSpan(text: 'تُباع بالتجزئة: '),
                TextSpan(text: subTypeOf(p), style: const TextStyle(fontWeight: FontWeight.w800)),
                const TextSpan(text: ' بسعر '),
                TextSpan(text: '${fmtNum(subPriceOf(p))} د.ع', style: const TextStyle(fontWeight: FontWeight.w800)),
                TextSpan(text: ' (العبوة = ${subCountOf(p)} ${subTypeOf(p)})', style: const TextStyle(color: textSub)),
              ]),
              style: ts(13.5, FontWeight.w700, textMain, 1.5),
            ),
          ]),
        ],
        if (alts.isNotEmpty) ...[
          const SizedBox(height: 14),
          _Section(children: [
            _h('بدائل بنفس المادة الفعالة (${alts.length})'),
            for (final a in alts) Padding(padding: const EdgeInsets.only(top: 8), child: _AltItem(a, onTap: () => onOpen(jsStr(a['id'])))),
          ]),
        ],
      ],
    );
  }

  static Widget _h(String t) => Align(alignment: AlignmentDirectional.centerStart, child: Text(t, style: ts(12.8, FontWeight.w700, textSub, 1.8)));
  static Widget _ltr(String t) => SizedBox(width: double.infinity, child: Text(t, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(15, FontWeight.w500, textMain, 1.6)));
}

class _AltItem extends StatelessWidget {
  const _AltItem(this.a, {required this.onTap});
  final Json a;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final inStock = isInStock(a);
    final price = truthy(a['price']) ? '${fmtNum(a['price'])} د.ع' : '';
    final sub = '${str(a['brand'])}${price.isNotEmpty ? ' | $price' : ''}${inStock ? '' : ' | نافذ'}';
    final meta = fixMetaOrder(a['meta']);
    return GestureDetector(
      key: Key('alt-${jsStr(a['id'])}'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Opacity(
        opacity: inStock ? 1 : .6,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
          child: LayoutBuilder(
            builder: (context, box) => Row(children: [
              Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: hex(inStock ? '#10b981' : '#ef4444'))),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(str(a['name']), maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: ts(13.8, FontWeight.w800, navy)),
                  const SizedBox(height: 2),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(12, FontWeight.w700, textSub)),
                ]),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(width: 10),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .4),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: const Color(0xFFEAEEF6), borderRadius: BorderRadius.circular(6)),
                    child: Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: ts(12, FontWeight.w700, navy)),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: const BoxDecoration(color: soft, border: BorderDirectional(start: BorderSide(color: gold, width: 3))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      );
}

class _Line extends StatelessWidget {
  const _Line(this.icon, this.label, this.value);
  final String icon, label;
  final Widget value;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: border))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Ic(icon, size: 18, color: textSub),
          const SizedBox(width: 6),
          Text(label, maxLines: 1, style: ts(14.4, FontWeight.w700, textSub)),
          const SizedBox(width: 12),
          Expanded(child: Align(alignment: AlignmentDirectional.centerEnd, child: value)),
        ]),
      );
}

class _AdminBox extends StatelessWidget {
  const _AdminBox(this.p);
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final batches = p['bt'] is Map ? getBatches(p).where((b) => truthy(b['e'])).toList() : null;
    final dates = batches != null
        ? (<String>{for (final b in batches) b['e'] as String, ...btDateOnly(p)}.toList()..sort())
        : getProductExpiryDates(p);
    String counts(String date) => (batches ?? [])
        .where((b) => b['e'] == date)
        .map((b) => btFmt(b, p) + (truthy(b['pr']) ? ' (${fmtNum(b['pr'])} د.ع)' : ''))
        .join(' + ');

    return Container(
      key: const Key('adminBox'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [const Ic('lu_settings', size: 18), const SizedBox(width: 8), Text('تحكم الصيدلي المباشر', style: ts(15.2, FontWeight.w800, navy))]),
        const SizedBox(height: 10),
        Row(children: [
          Text('الكمية', style: ts(14, FontWeight.w800, navy)),
          const SizedBox(width: 8),
          if (isLowStock(p, s.lowThreshold)) Pill('كمية قليلة', const Color(0xFFFFEDD5), const Color(0xFF9A3412)),
          const Spacer(),
          Opacity(opacity: .45, child: _step('−')),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, maxWidth: 140),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text(stockLabel(p), key: const Key('qtyLabel'), maxLines: 1, style: ts(17, FontWeight.w800, navy))),
            ),
          ),
          Opacity(opacity: .45, child: _step('+')),
        ]),
        const SizedBox(height: 6),
        _Line(
          'lu_calendar_days',
          dates.length > 1 ? 'تواريخ النفاذ' : 'تاريخ النفاذ',
          dates.isEmpty
              ? Text('غير محدد', style: ts(14, FontWeight.w700, textSub))
              : Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final d in dates)
                      Builder(builder: (c) {
                        final st = getExpiryStatus(d, s.today);
                        final n = counts(d);
                        return Container(
                          key: Key('exp-$d'),
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                          decoration: BoxDecoration(color: hex(st == null ? '#f1f5f9' : st['bg'] as String), borderRadius: BorderRadius.circular(6)),
                          child: Text.rich(
                            TextSpan(children: [TextSpan(text: '\u2066$d\u2069'), if (n.isNotEmpty) TextSpan(text: ' × $n')]),
                            style: ts(14, FontWeight.w800, hex(st == null ? '#334155' : st['color'] as String), 1.5),
                          ),
                        );
                      }),
                  ],
                ),
        ),
        const SizedBox(height: 10),
        _Pricing(p),
        if (s.isOwner) ...[
          if (truthy(p['costPrice'])) _Line('lu_wallet', 'سعر الشراء الحالي', Text('${fmtNum(p['costPrice'])} د.ع', style: ts(14.4, FontWeight.w800, navy))),
          LastPurchaseLine(p),
        ],
      ]),
    );
  }

  Widget _step(String t) => Container(
        width: 44,
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: gold, borderRadius: BorderRadius.circular(11)),
        child: Text(t, style: ts(22, FontWeight.w800, navy, 1.1)),
      );
}

String dmy(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? '' : '${m[3]}/${m[2]}/${m[1]}';
}

/// Owner only: the last receipt recorded on the item.
class LastPurchaseLine extends StatelessWidget {
  const LastPurchaseLine(this.p, {super.key});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final lp = p['lastPurchase'];
    if (lp is! Map) return _Line('lu_package_open', 'آخر وارد', Text('لا يوجد وارد مسجّل', style: ts(14, FontWeight.w700, textSub)));
    final text = '${str(lp['supplier'])} — ${dmy(lp['date'])} — ${fmtNum(lp['qty'])} عبوة'
        '${truthy(lp['cost']) ? ' × ${fmtNum(lp['cost'])}' : ''}'
        '${truthy(lp['no']) ? ' — فاتورة \u2066${jsStr(lp['no'])}\u2069' : ''}'
        '${truthy(lp['expiry']) ? ' — نفاذ \u2066${jsStr(lp['expiry'])}\u2069' : ''}';
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(8)),
      child: Text('آخر وارد: $text', style: ts(12.5, FontWeight.w800, const Color(0xFF065F46), 1.6)),
    );
  }
}

class _Pricing extends StatefulWidget {
  const _Pricing(this.p);
  final Map<String, dynamic> p;
  @override
  State<_Pricing> createState() => _PricingState();
}

class _PricingState extends State<_Pricing> {
  bool open = false;

  Widget _row(String k, String v, [Color color = navy]) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: ts(13.8, FontWeight.w400, const Color(0xFF475569))),
          const SizedBox(width: 10),
          Expanded(child: Text(v, textAlign: TextAlign.end, style: ts(13.8, FontWeight.w800, color))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = widget.p;
    final owner = s.isOwner;
    final price = num0(p['price']);
    final cost = num0(p['costPrice']);
    final mode = switch (p['pricing']) {
      'syndicate' => 'كتاب النقابة',
      'percent' => 'نسبة إضافة',
      'free' => 'يدوي',
      _ => 'تسعيرة وزارة الصحة (الملصق)',
    };
    final short = switch (p['pricing']) { 'syndicate' => 'النقابة', 'percent' => 'نسبة', 'free' => 'يدوي', _ => 'وزارة الصحة' };
    // Cost formulas are for the owner only.
    var formula = '';
    if (owner && p['pricing'] == 'syndicate') {
      final r = syndCalc(p['costPrice'], s.pricing);
      if (r != null) formula = 'سعر المذخر ${fmtNum(p['costPrice'])} + ${jsStr(r['pct'])}٪ = ${fmtNum(p['price'])}';
    } else if (owner && p['pricing'] == 'percent') {
      formula = 'سعر الشراء ${fmtNum(p['costPrice'])} + ${jsStr(tidy(num0(p['markupPct'])))}٪ = ${fmtNum(p['price'])}';
    }
    final batches = p['bt'] is Map ? getBatches(p).where((b) => truthy(b['e']) || truthy(b['pr'])).toList() : const [];
    var sp = num0(p['subPrice']);
    if (sp == 0) sp = subPriceCalc(price, subCountOf(p)).toDouble();

    return Container(
      decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
      child: Column(children: [
        GestureDetector(
          key: const Key('pricing'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => open = !open),
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                const Ic('lu_wallet', size: 18),
                const SizedBox(width: 8),
                Text('التسعير', style: ts(14.7, FontWeight.w800, navy)),
                const SizedBox(width: 8),
                Expanded(child: Text('${price > 0 ? '${fmtNum(price)} د.ع · ' : ''}$short', maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.end, style: ts(12.5, FontWeight.w700, textSub))),
                const SizedBox(width: 8),
                Ic(open ? 'lu_chevron_up' : 'lu_chevron_down', size: 16, color: textSub),
              ]),
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _row('طريقة التسعير', mode),
              if (formula.isNotEmpty) Text(formula, style: ts(12.5, FontWeight.w700, textSub)),
              _row('سعر البيع', price > 0 ? '${fmtNum(price)} د.ع' : 'غير مسعّر', price > 0 ? navy : const Color(0xFFB91C1C)),
              if (owner) ...[
                _row('سعر الشراء', cost > 0 ? '${fmtNum(cost)} د.ع' : 'غير مسجّل'),
                if (price > 0 && cost > 0)
                  _row('الربح', '${fmtNum(price - cost)} د.ع (${((price - cost) / price * 100).toStringAsFixed(1)}٪)', price < cost ? const Color(0xFFB91C1C) : const Color(0xFF047857)),
              ],
              if (hasRetail(p)) _row('البيع بالتجزئة', '${fmtNum(subCountOf(p))} ${subTypeOf(p)} بالعبوة · سعر الجزء ${sp > 0 ? fmtNum(sp) : '—'}'),
              if (batches.any((b) => truthy(b['pr']))) ...[
                Align(alignment: AlignmentDirectional.centerStart, child: Text('أسعار الدفعات', style: ts(13, FontWeight.w800, navy))),
                for (final b in batches)
                  _row('${truthy(b['e']) ? b['e'] : 'بدون تاريخ'} · ${btFmt(b as Map, p)}', truthy(b['pr']) ? '${fmtNum(b['pr'])} د.ع' : 'سعر المادة'),
              ],
            ]),
          ),
      ]),
    );
  }
}
