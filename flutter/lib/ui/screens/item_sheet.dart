// data.js openSheet: the item's sheet as the web draws it (31/12/2026), with
// its pharmacist box (pricingInfoHtml, purchase.js lastPurchaseHtml) and the
// actions: merge, picture, −/+ and the count window, edit, written off,
// transfer, return, delete.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../core/alternatives.dart';
import '../../core/display.dart';
import '../../core/js.dart';
import '../../core/pricing.dart';
import '../../core/purchases.dart';
import '../../core/stock.dart';
import '../app_state.dart';
import '../stock_changes.dart';
import '../theme.dart';
import '../web/css.dart';
import '../widgets/common.dart';
import '../widgets/selling.dart' show appNotice;
import 'item_actions.dart';
import 'purchase_return_new.dart';
import 'purchase_xfer.dart';
import 'stock.dart' show DotsPainter, QuickQty, packsLooseText, packsLooseWords;
import 'stock_forms.dart';

Future<void> showItemSheet(BuildContext context, String id) {
  final s = AppScope.read(context);
  // the last receipts of the item (puLinesOf): the lists, when they may be read
  if (s.can('stockEdit') || s.isOwner) unawaited(s.purchases.open().catchError((Object _) {}));
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'إغلاق',
    barrierColor: const Color(0x800A1428),
    transitionDuration: const Duration(milliseconds: 300),
    transitionBuilder: (c, a, _, child) => BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: 8 * a.value, sigmaY: 8 * a.value),
      child: SlideTransition(position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: const Cubic(.16, 1, .3, 1))), child: child),
    ),
    pageBuilder: (c, _, _) => Align(
      alignment: Alignment.bottomCenter,
      // the shadow sits behind the white sheet (inside it, a shadow with no
      // fill of its own greys the whole sheet)
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [cssShadow(const Color(0x400A1428), 0, -12, 36)],
        ),
        child: Material(
          color: Colors.white,
          clipBehavior: Clip.antiAlias,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          child: ConstrainedBox(constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .9, maxWidth: 650), child: _SheetBody(id)),
        ),
      ),
    ),
  );
}

/// Tapping an alternative shows it in the same sheet, from the top (web).
class _SheetBody extends StatefulWidget {
  const _SheetBody(this.id);
  final String id;
  @override
  State<_SheetBody> createState() => _SheetBodyState();
}

class _SheetBodyState extends State<_SheetBody> {
  late String _id = widget.id;
  final _quick = QuickQty();

  @override
  void dispose() {
    _quick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _quick,
        builder: (c, _) => ItemCard(_id, key: ValueKey(_id), quick: _quick, onOpen: (id) => setState(() => _id = id)),
      );
}

const _sub = Color(0xFF5B6578);
const _mute = Color(0xFF5B6B82);

class ItemCard extends StatelessWidget {
  const ItemCard(this.id, {super.key, required this.onOpen, required this.quick});
  final String id;
  final ValueChanged<String> onOpen;
  final QuickQty quick;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = s.product(id);
    if (p == null) return SizedBox(height: 140, child: Center(child: Text('لم تعد المادة موجودة', style: ts(15, FontWeight.w700, textSub))));
    final badge = s.forms.badge(p);
    final (badgeBg, badgeFg) = badgeColors(badge.cls);
    final inStock = isInStock(p);
    // packs and parts: the packs big, the parts small and light beside them
    // (stock.dart packsLoose, Saad's design); packs alone as the web writes them
    final counted = s.seesStock && inStock && intOf(p['loose']) > 0 && hasRetail(p);
    final tag = !s.seesStock ? (inStock ? 'متوفر' : 'غير متوفر') : (inStock ? (counted ? 'متوفر' : 'متوفر (${truthy(p['qty']) ? jsStr(p['qty']) : '0'})') : 'نافذ (0)');
    final pack = s.forms.packLine(p);
    final alts = getAlternatives(p, s.products);
    final editor = s.isOwner || s.can('stockEdit');
    final hasImg = str(p['img']).trim().isNotEmpty;

    return ListView(
      key: const Key('item-sheet'),
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(20, 14, 20, 30 + MediaQuery.paddingOf(context).bottom),
      children: [
        Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: const Color(0xFFCDD4E2), borderRadius: BorderRadius.circular(10)))),
        const SizedBox(height: 14),
        // .sheet-top: «رجوع», and «ضم لمادة أخرى» for whoever edits the stock
        SizedBox(
          height: editor ? 44 : 31.6,
          child: Row(children: [
            Box(
              key: const Key('sheet-back'),
              height: 31.6,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              color: const Color(0xFFF1F5F9),
              radius: 10,
              onTap: () => Navigator.pop(context),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('›', style: css(17.6, FontWeight.w700, wText, 17.6)),
                const SizedBox(width: 4),
                Text('رجوع', style: css(12.8, FontWeight.w700, wText, 17.6)),
              ]),
            ),
            const Spacer(),
            if (editor)
              Box(
                key: const Key('sheet-merge'),
                width: 44,
                height: 44,
                radius: 12,
                color: Colors.white,
                border: wSoftLine,
                borderWidth: 2,
                label: 'ضم لمادة أخرى',
                onTap: () => mergeStart(context, p),
                child: const WebIc('lu_arrow_left_right', size: 22),
              ),
          ]),
        ),
        const SizedBox(height: 10),
        // .sheet-header
        Row(children: [
          GestureDetector(
            key: const Key('sheet-img'),
            behavior: HitTestBehavior.opaque,
            onTap: () => editor ? sheetImgTap(context, p) : (hasImg ? zoomImage(context, p) : null),
            child: hasImg
                ? Container(
                    width: 112,
                    height: 112,
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(18), border: Border.all(color: border)),
                    child: Stack(children: [
                      Positioned.fill(child: Padding(padding: const EdgeInsets.all(8), child: ProductImage(p['img'], placeholder: 44))),
                      if (editor) const Positioned(left: 6, bottom: 6, child: _ImgTag('lu_search')),
                    ]),
                  )
                : CustomPaint(
                    painter: const _DashedBox(radius: 18),
                    child: SizedBox(
                      width: 96,
                      height: 96,
                      child: Stack(children: [
                        Center(child: Text('بدون صورة', style: css(12, FontWeight.w700, _sub, 18))),
                        if (editor) const Positioned(left: 6, bottom: 6, child: _ImgTag('lu_camera')),
                      ]),
                    ),
                  ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(str(p['brand']), style: css(12.8, FontWeight.w800, goldDark, 19.2)),
              const SizedBox(height: 4),
              Text(str(p['name']), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(20, FontWeight.w800, navy, 26)),
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Text(truthy(p['price']) ? fmtNum(p['price']) : '0', key: const Key('sheetPrice'), style: css(24, FontWeight.w900, navy, 28.8)),
                const SizedBox(width: 6),
                Text('د.ع', style: css(13.6, FontWeight.w800, _sub, 14)),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                _Badge(tag, hex(inStock ? '#dcfce7' : '#fee2e2'), hex(inStock ? '#15803d' : '#b91c1c'), count: counted ? p : null),
                if (badge.txt.isNotEmpty) _Badge(badge.txt, badgeBg, badgeFg),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 18),
        _Section(children: [
          _h('التركيب والاستخدام الطبي'),
          if (truthy(p['activeIngredient'])) ...[
            const SizedBox(height: 6),
            Text(jsStr(p['activeIngredient']), textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(14.4, FontWeight.w800, navy, 24.5)),
          ],
          if (truthy(p['details'])) ...[
            const SizedBox(height: 6),
            Text(jsStr(p['details']), style: css(15.52, FontWeight.w500, wText, 26.4)),
          ],
          const SizedBox(height: 10),
          _h('العبوة | الشكل الدوائي'),
          const SizedBox(height: 6),
          SizedBox(width: double.infinity, child: Text('\u200e$pack', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: css(15.52, FontWeight.w500, wText, 26.4))),
        ]),
        if (s.can('stockEdit') || s.isOwner) ...[const SizedBox(height: 4), _AdminBox(p, quick)],
        if (hasRetail(p)) _Section(children: [
          Text.rich(
            TextSpan(children: [
              const WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 6), child: WebIc('lu_puzzle', size: 16.1, color: wText))),
              const TextSpan(text: 'تُباع بالتجزئة: '),
              TextSpan(text: subTypeOf(p), style: const TextStyle(fontWeight: FontWeight.w900)),
              const TextSpan(text: ' بسعر '),
              TextSpan(text: '${fmtNum(subPriceOf(p))} د.ع', style: const TextStyle(fontWeight: FontWeight.w900)),
              TextSpan(text: ' (العبوة = ${subCountOf(p)} ${subTypeOf(p)})', style: const TextStyle(color: _sub, fontWeight: FontWeight.w600)),
            ]),
            style: css(13.44, FontWeight.w700, wText, 21.5),
          ),
        ]),
        if (alts.isNotEmpty)
          _Section(children: [
            _h('بدائل بنفس المادة الفعالة (${alts.length})'),
            for (final a in alts) Padding(padding: const EdgeInsets.only(top: 8), child: _AltItem(a, onTap: () => onOpen(jsStr(a['id'])))),
          ]),
      ],
    );
  }

  static Widget _h(String t) => Text(t, style: css(12.8, FontWeight.w700, _sub, 19.2));
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.bg, this.fg, {this.count});
  final String text;
  final Color bg, fg;

  /// The item whose count follows the words: «متوفر (3+4)».
  final Map? count;
  @override
  Widget build(BuildContext context) {
    final style = css(12.8, FontWeight.w800, fg, 19.2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: count == null
          ? Text(text, maxLines: 1, style: style)
          : Text.rich(
              key: const Key('stockTag'),
              TextSpan(style: style, children: [
                TextSpan(text: '$text '),
                WidgetSpan(alignment: PlaceholderAlignment.baseline, baseline: TextBaseline.alphabetic, child: packsLooseText(count!, css(13.6, FontWeight.w900, fg, 19.2), brackets: style)),
              ]),
              maxLines: 1,
            ),
    );
  }
}

class _ImgTag extends StatelessWidget {
  const _ImgTag(this.icon);
  final String icon;
  @override
  Widget build(BuildContext context) => Container(
        width: 32,
        height: 32,
        decoration: const BoxDecoration(color: Color(0xD90F1C38), shape: BoxShape.circle),
        child: Center(child: WebIc(icon, size: 17, color: Colors.white)),
      );
}

/// A dashed 1px border (.sheet-img-box.noimg) on the soft background.
class _DashedBox extends CustomPainter {
  const _DashedBox({required this.radius});
  final double radius;
  @override
  void paint(Canvas canvas, Size size) {
    final r = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    canvas.drawRRect(r, Paint()..color = soft);
    final path = Path()..addRRect(r.deflate(.5));
    final paint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final m in path.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 6) {
        canvas.drawPath(m.extractPath(d, d + 3), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBox old) => false;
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

/// .sheet-section: soft, a gold line on its start edge.
class _Section extends StatelessWidget {
  const _Section({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(color: gold, borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsetsDirectional.only(end: 0, start: 4),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 15, 14),
          decoration: const BoxDecoration(
            color: soft,
            borderRadius: BorderRadiusDirectional.horizontal(end: Radius.circular(14), start: Radius.circular(3)),
            border: BorderDirectional(top: BorderSide(color: Color(0xFFE8ECF4)), bottom: BorderSide(color: Color(0xFFE8ECF4)), end: BorderSide(color: Color(0xFFE8ECF4))),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      );
}

/// .sab-line: a key with its icon, the value at the far end; dashed under.
class _Line extends StatelessWidget {
  const _Line(this.icon, this.label, this.value, {this.top = 0, this.firstChip});
  final String icon, label;
  final Widget value;
  final double top;

  /// The words of the first chip: the key sits on that chip's last line (the
  /// web's flex row on baselines takes an inline-block's last line).
  final String? firstChip;

  @override
  Widget build(BuildContext context) => CustomPaint(
        foregroundPainter: const _DashLine(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 9, 2, 10),
          child: LayoutBuilder(builder: (context, box) {
            var drop = 0.0;
            final chip = firstChip;
            if (chip != null) {
              final keyW = 19 + 10.6 + _textW(label, css(14.4, FontWeight.w700, _sub, 23));
              final tp = TextPainter(text: TextSpan(text: chip, style: css(14.4, FontWeight.w800, wText, 23)), textDirection: TextDirection.rtl)..layout(maxWidth: box.maxWidth - keyW - 12 - 18 - 4);
              drop = (tp.computeLineMetrics().length - 1) * 23.0;
              tp.dispose();
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              height: 25.1 + drop,
              padding: EdgeInsets.only(top: drop),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                WebIc(icon, size: 19, color: _sub),
                // the icon's margin and the space after it
                const SizedBox(width: 10.6),
                Text(label, maxLines: 1, style: css(14.4, FontWeight.w700, _sub, 23)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(child: Padding(padding: EdgeInsets.only(top: top), child: Align(alignment: AlignmentDirectional.topEnd, child: value))),
          ]);
          }),
        ),
      );
}

class _DashLine extends CustomPainter {
  const _DashLine({this.color = border});
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawRect(Rect.fromLTWH(x, size.height - 1, 3, 1), paint);
    }
  }

  @override
  bool shouldRepaint(_DashLine old) => false;
}

class _AdminBox extends StatelessWidget {
  const _AdminBox(this.p, this.quick);
  final Json p;
  final QuickQty quick;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final batches = p['bt'] is Map ? getBatches(p).where((b) => truthy(b['e'])).toList() : null;
    final dates = batches != null ? (<String>{for (final b in batches) b['e'] as String, ...btDateOnly(p)}.toList()..sort()) : getProductExpiryDates(p);
    String counts(String date) => (batches ?? []).where((b) => b['e'] == date).map((b) => btFmt(b, p) + (truthy(b['pr']) ? ' (${fmtNum(b['pr'])} د.ع)' : '')).join(' + ');
    final low = isLowStock(p, s.lowThreshold);
    final shown = {...p, 'qty': quick.shown(p)};
    final retail = hasRetail(p);
    final label = stockLabel(shown);
    final pid = intOf(p['id']);

    Widget act(String text, String icon, Key key, VoidCallback onTap, {bool del = false}) => Box(
          key: key,
          height: 48,
          radius: 12,
          color: del ? wRedSoft : Colors.white,
          border: del ? const Color(0xFFFECACA) : border,
          onTap: onTap,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            WebIc(icon, size: 19, color: del ? wRed : navy),
            const SizedBox(width: 8),
            Flexible(child: Text(text, maxLines: 1, style: css(14.4, FontWeight.w800, del ? wRed : navy, 21.6))),
          ]),
        );

    return Container(
      key: const Key('adminBox'),
      decoration: BoxDecoration(color: gold, borderRadius: BorderRadius.circular(14)),
      padding: const EdgeInsets.only(top: 3),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(14), top: Radius.circular(11)),
          border: Border(left: BorderSide(color: border), right: BorderSide(color: border), bottom: BorderSide(color: border)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            height: 22.8,
            child: Row(children: [
              const WebIc('lu_settings', size: 19),
              const SizedBox(width: 14),
              Text('تحكم الصيدلي المباشر', style: css(15.2, FontWeight.w900, navy, 22.8)),
            ]),
          ),
          const SizedBox(height: 12),
          // .sab-qty
          Container(
            padding: const EdgeInsets.only(bottom: 12),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: border))),
            child: Row(children: [
              Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('الكمية', style: css(14.72, FontWeight.w800, wText, 22.1)),
                if (low) ...[
                  const SizedBox(height: 6),
                  Container(
                    key: const Key('sab-low'),
                    height: 29.2,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(color: const Color(0xFFFFEDD5), border: Border.all(color: const Color(0xFFFDBA74)), borderRadius: BorderRadius.circular(8)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const WebIc('lu_triangle_alert', size: 19, color: Color(0xFF9A3412)),
                      const SizedBox(width: 10.6),
                      Text('كمية قليلة', style: css(12.8, FontWeight.w800, const Color(0xFF9A3412), 19.2)),
                    ]),
                  ),
                ],
              ]),
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _QtyControl(
                    label: label,
                    // packs and parts: the packs big, the parts small (Saad's design)
                    parts: retail && intOf(shown['loose']) > 0 ? shown : null,
                    retail: retail,
                    onMinus: () => quick.press(context, p, -1),
                    onPlus: () => quick.press(context, p, 1),
                    onCount: retail ? () => openCountDialog(context, p) : null,
                  ),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 10),
          _Line(
            'lu_calendar_days',
            firstChip: dates.isEmpty ? null : '\u2066${dates.first}\u2069${counts(dates.first).isNotEmpty ? ' × ${counts(dates.first)}' : ''}',
            dates.length > 1 ? 'تواريخ النفاذ' : 'تاريخ النفاذ',
            dates.isEmpty
                ? Text('غير محدد', style: css(14.4, FontWeight.w700, _sub, 23))
                : Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      for (final d in dates)
                        Builder(builder: (c) {
                          final st = getExpiryStatus(d, s.today);
                          final n = counts(d);
                          final fg = hex(st == null ? '#334155' : st['color'] as String);
                          return Container(
                            key: Key('exp-$d'),
                            margin: const EdgeInsetsDirectional.only(bottom: 3, end: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.05),
                            decoration: BoxDecoration(color: hex(st == null ? '#f1f5f9' : st['bg'] as String), borderRadius: BorderRadius.circular(6)),
                            // a long count goes on to a second line, as the web's inline span
                            child: Text.rich(
                              TextSpan(children: [TextSpan(text: '\u2066$d\u2069'), if (n.isNotEmpty) TextSpan(text: ' × $n')]),
                              style: css(14.4, FontWeight.w800, fg, 23),
                            ),
                          );
                        }),
                    ],
                  ),
          ),
          _Pricing(p),
          if (truthy(p['costPrice'])) _Line('lu_wallet', 'سعر الشراء الحالي', Text('${fmtNum(p['costPrice'])} د.ع', style: css(14.4, FontWeight.w800, wText, 23)), top: 2),
          _LastPurchase(p),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: act('تعديل الصنف', 'lu_pencil', const Key('act-edit'), () => _edit(context, pid))),
            const SizedBox(width: 10),
            Expanded(child: act('منتهي / تالف', 'lu_trash', const Key('act-exp'), () => _ledger(context, 'exp', pid))),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: act('مناقلة', 'lu_repeat', const Key('act-xfer'), () => _ledger(context, 'xfer', pid))),
            const SizedBox(width: 10),
            Expanded(child: act('إرجاع لمذخر', 'lu_undo_2', const Key('act-ret'), () => _return(context, pid))),
          ]),
          const SizedBox(height: 18),
          act('حذف الصنف', 'lu_trash', const Key('act-del'), () => deleteItem(context, p), del: true),
        ]),
      ),
    );
  }

  static Future<void> _edit(BuildContext context, int pid) async {
    final s = AppScope.read(context);
    final held = s.stockBlock(pid);
    if (held != null) return appNotice(context, title: 'انتظر', text: held);
    // the web's full form (item_form.dart) takes over once its saves are built
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => EditItemScreen(pid)));
  }

  static Future<void> _ledger(BuildContext context, String kind, int pid) async {
    Navigator.pop(context);
    await showLgxSheet(context, kind: kind, pid: pid);
  }

  static Future<void> _return(BuildContext context, int pid) async {
    Navigator.pop(context);
    await showReturnNew(context, pid: pid);
  }
}

/// .qty-control-lg: −, the count (dotted and «✎» when it opens the count
/// window), +. Its parts shrink as the web's flex row does when the count is long.
class _QtyControl extends StatelessWidget {
  const _QtyControl({required this.label, required this.retail, required this.onMinus, required this.onPlus, this.onCount, this.parts});
  final String label;

  /// The item, when its count is packs and parts: its words with the parts
  /// smaller and lighter ([packsLooseWords]).
  final Map? parts;
  final bool retail;
  final VoidCallback onMinus, onPlus;
  final VoidCallback? onCount;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final style = css(20, FontWeight.w800, navy, 30);
        InlineSpan words0 = parts == null ? TextSpan(text: label) : packsLooseWords(parts!, css(20, FontWeight.w800, navy, 30));
        double widthOf(InlineSpan sp) {
          final t = TextPainter(text: TextSpan(children: [sp], style: style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
          final w = t.width;
          t.dispose();
          return w;
        }

        var textW = widthOf(words0);
        // packs and parts stay on one line with the pencil (Saad, 31/12/2026):
        // on a narrow screen the − and + get narrower, then the words a
        // little smaller, instead of the pencil going under them
        var btnBase = 48.0;
        if (parts != null && onCount != null) {
          double fits() => box.maxWidth - 2 - 8 - 8 - 2 * btnBase - 6 - 24 - 6;
          if (textW > fits()) btnBase = 40;
          if (textW > fits()) {
            final f = (fits() / textW).clamp(.7, 1.0);
            words0 = packsLooseWords(parts!, css(20 * f, FontWeight.w800, navy, 30));
            textW = widthOf(words0);
          }
        }
        final wordsLen = words0.toPlainText().length;
        // the span's own width: the words, a space and the 24px pencil
        final space = onCount == null ? 0.0 : (TextPainter(text: TextSpan(text: ' ', style: style), textDirection: TextDirection.rtl)..layout()).width;
        final want = onCount == null ? (textW < 44 ? 44.0 : textW) : textW + space + 24;
        final room = box.maxWidth - 2 - 8 - 8;
        var btn = btnBase, span = want;
        if (want + 2 * btnBase > room) {
          // flex-shrink weighs each part by its own width
          final over = want + 2 * btnBase - room, total = want + 2 * btnBase;
          btn = btnBase - over * btnBase / total;
          span = want - over * want / total;
        }
        Widget step(String t, String k, VoidCallback onTap) => Box(
              key: Key(k),
              width: btn,
              height: 48,
              radius: 11,
              color: gold,
              label: t == '+' ? 'زيادة الكمية' : 'إنقاص الكمية',
              onTap: onTap,
              child: Text(t == '+' ? '+' : '−', style: css(24, FontWeight.w800, navy, 24)),
            );
        // the count's words wrap like the web's (its pencil follows the words),
        // with the dotted line under every line of the words
        const pencil = PlaceholderDimensions(size: Size(24, 28.9), alignment: PlaceholderAlignment.middle);
        final rich = TextSpan(children: [
          words0,
          if (onCount != null) ...[
            const TextSpan(text: ' '),
            const WidgetSpan(alignment: PlaceholderAlignment.middle, child: SizedBox(width: 24, height: 28.9, child: Align(alignment: Alignment.topCenter, child: WebIc('lu_pencil', size: 24)))),
          ],
        ], style: style);
        final tpw = TextPainter(text: rich, textDirection: TextDirection.rtl, textAlign: TextAlign.center);
        if (onCount != null) tpw.setPlaceholderDimensions(const [pencil]);
        tpw.layout(maxWidth: span);
        final n = tpw.computeLineMetrics().length;
        // the web's lines: 30 px, the last one 31.2 with the pencil in it
        final spanH = n <= 1 ? 30.0 : 30.0 * (n - 1) + 31.2;
        final lines = tpw.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: wordsLen));
        tpw.dispose();
        final words = onCount == null
            ? Text(label, key: const Key('qtyLabel'), textAlign: TextAlign.center, style: style)
            : GestureDetector(
                key: const Key('qty-count'),
                behavior: HitTestBehavior.opaque,
                onTap: onCount,
                child: Stack(clipBehavior: Clip.none, children: [
                  Text.rich(rich, key: const Key('qtyLabel'), textAlign: TextAlign.center),
                  for (final b in lines)
                    // the web draws the dots at the letters' baseline, where Arabic
                  // letters reach below it and seem to strike the words; here
                  // they sit under the lowest letters (Saad, 31/12/2026)
                  Positioned(left: b.left, width: b.right - b.left, top: b.bottom - 3.4, height: 1.9, child: const CustomPaint(painter: DotsPainter())),
                ]),
              );
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(color: soft, border: Border.all(color: border), borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            step('−', 'sheet-minus', onMinus),
            const SizedBox(width: 4),
            // two lines when the pencil goes under the count (the web's span wraps)
            SizedBox(width: span, height: onCount != null ? spanH : 30, child: OverflowBox(maxHeight: double.infinity, alignment: Alignment.topCenter, child: words)),
            const SizedBox(width: 4),
            step('+', 'sheet-plus', onPlus),
          ]),
        );
      });
}

/// The last receipts of the item (purchase.js lastPurchaseHtml).
class _LastPurchase extends StatelessWidget {
  const _LastPurchase(this.p);
  final Json p;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pid = intOf(p['id']);
    final arr = <(Json, Json)>[
      for (final r in s.purchases.data?.purchases ?? const <Json>[])
        if (!truthy(r['cancelled']) && !puIsBonusOnly(r))
          for (final l in (r['items'] is List ? (r['items'] as List) : const []).whereType<Map>())
            if (intOf(l['pid']) == pid) (r, l.cast<String, dynamic>())
    ]..sort((a, b) {
        final d = str(b.$1['date']).compareTo(str(a.$1['date']));
        return d != 0 ? d : str(b.$1['createdTs']).compareTo(str(a.$1['createdTs']));
      });
    final lp = p['lastPurchase'] is Map ? (p['lastPurchase'] as Map).cast<String, dynamic>() : null;
    const green = Color(0xFF065F46), grey = Color(0xFF64748B);
    final first = css(12.48, FontWeight.w800, green, 21.84), rest = css(12, FontWeight.w400, grey, 18);
    String qc(Object? qty, Object? cost) => '${fmtNum(qty)} عبوة${truthy(cost) ? ' × ${fmtNum(cost)}' : ''}';
    InlineSpan restRow((Json, Json) x, {bool full = false}) => TextSpan(children: [
          const TextSpan(text: '• '),
          TextSpan(text: str(x.$1['supplier']), style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: ' — ${dmy(x.$1['date'])} — ${qc(x.$2['qty'], x.$2['cost'])}'),
          if (full) ...[
            const TextSpan(text: ' — فاتورة '),
            TextSpan(text: '\u2066${str(x.$1['no'])}\u2069'),
            if (truthy(x.$2['batch'])) TextSpan(text: ' — دفعة \u2066${str(x.$2['batch'])}\u2069'),
          ],
        ]);
    Widget box(List<Widget> lines) => Container(
          key: const Key('last-purchase'),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(8)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: lines),
        );
    final exp = str(lp?['expiry']).isNotEmpty ? str(lp!['expiry']) : (arr.isEmpty ? '' : str(arr.first.$2['expiry']));
    final has = exp.isNotEmpty && getProductExpiryDates(p).contains(exp);
    final btn = WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      // taller than its line, as the web's inline-block: the line keeps its height
      child: SizedBox(
        height: 21.84,
        width: 4 + 2 + 18 + 16 + 4 + _textW('نفاذ', css(13.33, FontWeight.w400, green, 18)),
        child: OverflowBox(
        maxHeight: 24,
        child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 4),
        child: Box(
          key: const Key('lp-exp'),
          alignment: null,
          height: 24,
          radius: 999,
          color: has ? const Color(0xFFD1FAE5) : Colors.white,
          border: has ? const Color(0xFFA7F3D0) : const Color(0xFF10B981),
          padding: const EdgeInsets.symmetric(horizontal: 9),
          onTap: () => lastExpiry(context, p, exp),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            WebIc(has ? 'lu_check' : 'lu_calendar_days', size: 16, color: has ? green : const Color(0xFF047857)),
            const SizedBox(width: 4),
            Text('نفاذ', style: css(13.33, FontWeight.w400, has ? green : const Color(0xFF047857), 18)),
          ]),
        ),
      ),
      ),
      ),
    );
    const icon = WidgetSpan(alignment: PlaceholderAlignment.middle, child: Padding(padding: EdgeInsetsDirectional.only(end: 4), child: WebIc('lu_package_open', size: 15, color: green)));
    if (lp != null && (arr.isEmpty || str(lp['date']).compareTo(str(arr.first.$1['date'])) >= 0)) {
      return box([
        Text.rich(
            TextSpan(children: [
              icon,
              const TextSpan(text: 'آخر وارد: '),
              TextSpan(text: str(lp['supplier']), style: const TextStyle(fontWeight: FontWeight.w900)),
              TextSpan(text: ' — ${dmy(lp['date'])} — ${qc(lp['qty'], lp['cost'])} — فاتورة \u2066${str(lp['no'])}\u2069'),
              if (truthy(lp['expiry'])) TextSpan(text: ' — نفاذ \u2066${str(lp['expiry'])}\u2069'),
              const TextSpan(text: ' '),
              btn,
            ]),
            style: first),
        for (final x in arr.take(3)) Text.rich(restRow(x), style: rest),
      ]);
    }
    if (arr.isEmpty) return _Line('lu_package_open', 'آخر وارد', Text('لا يوجد وارد مسجّل', style: css(14.4, FontWeight.w700, _sub, 23)), top: 2);
    final top = arr.first;
    return box([
      Text.rich(
          TextSpan(children: [
            icon,
            const TextSpan(text: 'آخر وارد: '),
            TextSpan(text: str(top.$1['supplier']), style: const TextStyle(fontWeight: FontWeight.w900)),
            TextSpan(text: ' — ${dmy(top.$1['date'])} — ${qc(top.$2['qty'], top.$2['cost'])} — فاتورة \u2066${str(top.$1['no'])}\u2069'),
            if (truthy(top.$2['batch'])) TextSpan(text: ' — دفعة \u2066${str(top.$2['batch'])}\u2069'),
            const TextSpan(text: ' '),
            btn,
          ]),
          style: first),
      for (final x in arr.skip(1).take(3)) Text.rich(restRow(x, full: true), style: rest),
    ]);
  }
}

/// Owner only: the last receipt recorded on the item.
class LastPurchaseLine extends StatelessWidget {
  const LastPurchaseLine(this.p, {super.key});
  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final lp = p['lastPurchase'];
    if (lp is! Map) return _Line('lu_package_open', 'آخر وارد', Text('لا يوجد وارد مسجّل', style: css(14.4, FontWeight.w700, _sub, 23)));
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

double _textW(String t, TextStyle style) {
  final tp = TextPainter(text: TextSpan(text: t, style: style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

String dmy(Object? iso) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(str(iso));
  return m == null ? '' : '${m[3]}/${m[2]}/${m[1]}';
}

/// details.pcd: the pricing, folded.
class _Pricing extends StatefulWidget {
  const _Pricing(this.p);
  final Map<String, dynamic> p;
  @override
  State<_Pricing> createState() => _PricingState();
}

class _PricingState extends State<_Pricing> {
  bool open = false;

  Widget _row(String k, String v, [Color color = navy]) => CustomPaint(
        foregroundPainter: const _DashLine(color: Color(0xFFEEF2F7)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 6.6),
          child: LayoutBuilder(builder: (context, box) {
            // the web's row: both sides shrink by their widths, a side no
            // narrower than its longest word
            final ks = css(13.76, FontWeight.w400, wSec, 20.6), vs = css(13.76, FontWeight.w800, color, 20.6);
            double longest(String t, TextStyle st) => t.split(' ').fold(0.0, (m, w) => math.max(m, _textW(w, st)));
            var kw = _textW(k, ks), vw = _textW(v, vs);
            final room = box.maxWidth - 10;
            if (kw + vw > room) {
              final over = kw + vw - room, total = kw + vw;
              final kMin = longest(k, ks), vMin = longest(v, vs);
              var k2 = kw - over * kw / total, v2 = vw - over * vw / total;
              if (k2 < kMin) {
                k2 = kMin;
                v2 = room - k2;
              } else if (v2 < vMin) {
                v2 = vMin;
                k2 = room - v2;
              }
              kw = k2;
              vw = v2;
            }
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: kw + .5, child: Text(k, style: ks)),
              const Spacer(),
              SizedBox(width: vw + .5, child: Text(v, textAlign: TextAlign.end, style: vs)),
            ]);
          }),
        ),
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
    var formula = '';
    if (p['pricing'] == 'syndicate') {
      final r = syndCalc(p['costPrice'], s.pricing);
      if (r != null) formula = 'سعر المذخر ${fmtNum(p['costPrice'])} + ${jsStr(r['pct'])}٪ = ${fmtNum(p['price'])}';
    } else if (p['pricing'] == 'percent') {
      formula = 'سعر الشراء ${fmtNum(p['costPrice'])} + ${jsStr(tidy(num0(p['markupPct'])))}٪ = ${fmtNum(p['price'])}';
    }
    final batches = p['bt'] is Map ? getBatches(p).where((b) => truthy(b['e']) || truthy(b['pr'])).toList() : const [];
    var sp = num0(p['subPrice']);
    if (sp == 0) sp = subPriceCalc(price, subCountOf(p)).toDouble();

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(color: soft, borderRadius: BorderRadius.circular(12), border: Border.all(color: border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          key: const Key('pricing'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => open = !open),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              const WebIc('lu_wallet', size: 19),
              const SizedBox(width: 10.4),
              Padding(padding: const EdgeInsets.only(top: 4.6), child: Text('التسعير', style: css(14.72, FontWeight.w800, navy, 22))),
              const Spacer(),
              Text('${price > 0 ? '${fmtNum(price)} د.ع · ' : ''}$short', maxLines: 1, style: css(13.12, FontWeight.w700, _sub, 19.7)),
              const Spacer(),
              const SizedBox(width: 6),
              Transform.rotate(angle: open ? 3.14159 : 0, child: const WebIc('lu_chevron_down', size: 14.72, color: Color(0xFF94A3B8))),
            ]),
          ),
        ),
        if (open)
          Container(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0xFFEEF2F7)))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _row('طريقة التسعير', mode),
              if (formula.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4, bottom: 6), child: Text(formula, style: css(13.12, FontWeight.w400, _mute, 22.3))),
              _row('سعر البيع', price > 0 ? '${fmtNum(price)} د.ع' : 'غير مسعّر', price > 0 ? navy : const Color(0xFFB91C1C)),
              if (owner) ...[
                _row('سعر الشراء', cost > 0 ? '${fmtNum(cost)} د.ع' : 'غير مسجّل'),
                if (price > 0 && cost > 0)
                  _row('الربح', '${fmtNum(price - cost)} د.ع (${((price - cost) / price * 100).toStringAsFixed(1)}٪)', price < cost ? const Color(0xFFB91C1C) : const Color(0xFF047857)),
              ],
              if (hasRetail(p)) _row('البيع بالتجزئة', '${fmtNum(subCountOf(p))} ${subTypeOf(p)} بالعبوة · سعر الجزء ${sp > 0 ? fmtNum(sp) : '—'}'),
              if (batches.any((b) => truthy(b['pr']))) ...[
                Padding(padding: const EdgeInsets.only(top: 8), child: Text('أسعار الدفعات', style: css(13.12, FontWeight.w800, const Color(0xFF0F766E), 20))),
                for (final b in batches)
                  _row('${truthy(b['e']) ? b['e'] : 'بدون تاريخ'} · ${btFmt(b as Map, p)}', truthy(b['pr']) ? '${fmtNum(b['pr'])} د.ع' : 'سعر المادة', truthy(b['pr']) ? const Color(0xFF047857) : navy),
              ],
            ]),
          ),
      ]),
    );
  }
}

