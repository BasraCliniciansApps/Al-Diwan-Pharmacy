// The web's header: the brand bar (logo with the sync dot, name, bell, «⋯»)
// and the page title bar with the gold line (style.css .brand-bar, .page-title,
// hdtools.js).
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../theme.dart';
import 'css.dart';
import 'progress.dart';

/// style.css --orn: a 56px tile, a square, the same turned 45°, and diamonds on
/// the tile corners. [shift] moves the pattern down (CSS background-position).
class WebOrnament extends CustomPainter {
  const WebOrnament({this.shift = 0, this.fromLeft = false});
  final double shift;

  /// The web's full pages tile from the left (their `background` shorthand
  /// resets `right top`); the other headers from the right.
  final bool fromLeft;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = wGold.withValues(alpha: .13);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final top = shift % 56 - 56;
    for (var x = fromLeft ? 0.0 : size.width - 56; fromLeft ? x < size.width : x > -56; x += fromLeft ? 56 : -56) {
      for (var y = top; y < size.height; y += 56) {
        final c = Offset(x + 28, y + 28);
        final r = Rect.fromCenter(center: c, width: 28, height: 28);
        canvas.drawRect(r, paint);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(pi / 4);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 28, height: 28), paint);
        canvas.restore();
      }
    }
    for (var x = fromLeft ? 0.0 : size.width; fromLeft ? x < size.width + 56 : x > -56; x += fromLeft ? 56 : -56) {
      for (var y = top; y < size.height + 56; y += 56) {
        canvas.drawPath(Path()..addPolygon([Offset(x, y - 7), Offset(x + 7, y), Offset(x, y + 7), Offset(x - 7, y)], true), paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(WebOrnament old) => old.shift != shift;
}

/// .sync-dot: 12px, navy ring.
class WebSyncDot extends StatelessWidget {
  const WebSyncDot({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final e = s.engine;
    final ops = s.outbox.ops;
    final failed = e.errors.isNotEmpty || ops.any((o) => o.failed);
    final pending = ops.any((o) => !o.failed);
    final busy = !failed && !e.offline && (pending || e.loading);
    final color = failed
        ? const Color(0xFFEF4444)
        : (e.offline ? (pending ? const Color(0xFFF59E0B) : const Color(0xFF94A3B8)) : (busy ? const Color(0xFFF59E0B) : const Color(0xFF22C55E)));
    return SyncDot(color: color, pulse: busy, waiting: e.offline && pending);
  }
}

/// The logo with its ring and dot. The dot and ring hang over its edges.
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return SizedBox(
      width: 38,
      height: 38,
      child: Stack(clipBehavior: Clip.none, children: [
        ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.asset('assets/images/logo.jpg', width: 38, height: 38, fit: BoxFit.cover, filterQuality: FilterQuality.medium)),
        Positioned(left: -6, top: -6, child: LogoRing(running: s.showProgress, offline: s.engine.offline)),
        const Positioned(left: -3, bottom: -3, child: WebSyncDot()),
      ]),
    );
  }
}

/// .hdt: the square header button.
class WebHeaderButton extends StatelessWidget {
  const WebHeaderButton({super.key, required this.icon, required this.label, this.onTap, this.badge = 0});
  final String icon, label;
  final VoidCallback? onTap;
  final int badge;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        enabled: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 34,
            height: 34,
            child: Stack(clipBehavior: Clip.none, children: [
              Box(width: 34, height: 34, color: Colors.white.withValues(alpha: .14), radius: 10, border: const Color(0x8CF4B73F), child: WebIc(icon, size: 20, color: Colors.white)),
              if (badge > 0)
                Positioned(
                  top: -3,
                  right: -5,
                  child: Container(
                    height: 16,
                    constraints: const BoxConstraints(minWidth: 16),
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(color: const Color(0xFFE5484D), borderRadius: BorderRadius.circular(8), boxShadow: const [BoxShadow(color: wNavy, spreadRadius: 2)]),
                    child: Center(widthFactor: 1, child: Text('$badge', style: css(12, FontWeight.w700, Colors.white, 16))),
                  ),
                ),
            ]),
          ),
        ),
      );
}

/// Height of the header without the status bar: 50 brand bar + 45.19 title.
const webBrandHeight = 50.0;
const webTitleHeight = 45.19;

class WebHeader extends StatelessWidget {
  const WebHeader({super.key, required this.title, required this.icon, this.brand = true, this.actions = const [], this.below, this.trailing, this.close, this.brandExtra = 0, this.gap = 5, this.belowSide = 18, this.belowTop = 0, this.belowBottom = 0});
  final String title;

  /// A web icon name (web_icons.g.dart), or a widget given by the screen.
  final Widget icon;
  final bool brand;
  final List<Widget> actions;
  final Widget? below, trailing;

  /// The ✕, «←» or «‹ رجوع» of a page that has one, over the left of the title bar.
  final HeaderClose? close;

  /// A brand row made taller by its buttons (the stock bar's «+» is 40 px).
  final double brandExtra;

  /// Between the brand row's buttons.
  final double gap;

  /// Where [below] sits: its side margins, and more room over and under it
  /// (the stock bar's search row is 16 px from the edges).
  final double belowSide, belowTop, belowBottom;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final barHeight = top + (brand ? webBrandHeight + brandExtra : 0.0);
    final bar = Container(
      color: wNavy,
      height: barHeight,
      child: CustomPaint(
        painter: const WebOrnament(),
        child: !brand
            ? null
            : Padding(
                padding: EdgeInsets.fromLTRB(16, top + 12, 16, 0),
                // right to left: logo, name, …, bell, menu
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const _Logo(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3.41),
                      child: Text('صيدلية الديوان', maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: cssRuqaa(20.8, wGold, 31.2)),
                    ),
                  ),
                  for (var i = 0; i < actions.length; i++) Padding(padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : gap, top: 2), child: actions[i]),
                ]),
              ),
      ),
    );
    final titleBar = CustomPaint(
      // box-shadow 0 8px 14px -10px under the bar
      painter: const _DropShadow(),
      child: Container(
        color: wNavy,
        child: CustomPaint(
          painter: WebOrnament(shift: -(brand ? barHeight : 62.0)),
          foregroundPainter: const _GoldLine(),
          child: DecoratedBox(
            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000F1C38), Color(0x990F1C38)])),
            child: Padding(
              padding: EdgeInsets.only(top: 6, bottom: below == null ? 14 : 10 + belowBottom),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: SizedBox(
                    height: 25.19,
                    child: Row(children: [
                      Padding(padding: const EdgeInsets.symmetric(horizontal: 1.344), child: icon),
                      Expanded(child: Text(' $title', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: cssRuqaa(16.8, wTitle, 25.2))),
                      if (trailing != null) trailing!,
                    ]),
                  ),
                ),
                if (below != null) ...[SizedBox(height: 8 + belowTop), Padding(padding: EdgeInsets.symmetric(horizontal: belowSide), child: below!), const SizedBox(height: 4)],
              ]),
            ),
          ),
        ),
      ),
    );
    return Stack(clipBehavior: Clip.none, children: [
      // painted bottom up: the ring and dot hang below the brand row
      Column(mainAxisSize: MainAxisSize.min, verticalDirection: VerticalDirection.up, children: [titleBar, bar]),
      if (close != null) Positioned(left: close == HeaderClose.x ? 12 : 18, top: barHeight + (close == HeaderClose.x ? 5 : 4), child: _CloseButton(close!)),
      // the progress line lies over the bottom edge: it moves nothing
      Positioned(left: 0, right: 0, bottom: 0, height: 4, child: HdProgress(running: s.showProgress, offline: s.engine.offline)),
    ]);
  }
}

enum HeaderClose { x, arrow, ret, back }

/// It goes back like the phone's Back, so a page that asks first still asks.
class _CloseButton extends StatelessWidget {
  const _CloseButton(this.kind);
  final HeaderClose kind;

  @override
  Widget build(BuildContext context) {
    void back() => Navigator.maybePop(context);
    const key = Key('header-close');
    return switch (kind) {
      HeaderClose.x => Box(key: key, width: 44, height: 44, color: const Color(0x24FFFFFF), radius: 12, label: 'إغلاق', onTap: back, child: const WebIc('lu_x', size: 22, color: Colors.white)),
      HeaderClose.arrow => Box(key: key, width: 40, height: 40, color: const Color(0x26FFFFFF), radius: 10, label: 'رجوع', onTap: back, child: Text('←', style: css(19.2, FontWeight.w700, Colors.white))),
      // the count pages' «→» (count.js .cn-back)
      HeaderClose.back => Box(key: key, width: 40, height: 40, color: const Color(0x26FFFFFF), radius: 10, label: 'رجوع', onTap: back, child: Text('→', style: css(19.2, FontWeight.w700, Colors.white))),
      HeaderClose.ret => Box(key: key, width: 56.91, height: 44, color: const Color(0x26FFFFFF), radius: 10, onTap: back, child: Text('‹ رجوع', style: css(12.8, FontWeight.w800, Colors.white))),
    };
  }
}

/// inset 0 -3px navy, inset 0 -4.5px gold.
class _GoldLine extends CustomPainter {
  const _GoldLine();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Rect.fromLTWH(0, size.height - 4.5, size.width, 1.5), Paint()..color = const Color(0xD9F4B73F));
    canvas.drawRect(Rect.fromLTWH(0, size.height - 3, size.width, 3), Paint()..color = wNavy);
  }

  @override
  bool shouldRepaint(_GoldLine old) => false;
}

/// The head of a full page of the web (swal-skin.js .dw-page): 97px, the brand
/// row with the header buttons, then the title and ✕.
class WebPageHeader extends StatelessWidget {
  const WebPageHeader({super.key, required this.title, required this.onClose, this.actions = const [], this.titleTop = 60, this.icon});
  final String title;

  /// The title's icon (the item form's ✏️); a page with none has only words.
  final Widget? icon;

  /// Where the title's line starts under the brand row (a swal's h2 sits a little higher).
  final double titleTop;
  /// Null: a page with no ✕ (the item form closes from its own «إلغاء»).
  final VoidCallback? onClose;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      height: top + 97,
      color: wNavy,
      child: CustomPaint(
        painter: const WebOrnament(fromLeft: true),
        foregroundPainter: const _GoldLine(),
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000F1C38), Color(0x800F1C38)])),
          child: Stack(children: [
            Positioned(
              left: 22,
              right: 16,
              top: top + 11.23,
              height: 38,
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const _Logo(),
                const SizedBox(width: 10),
                Expanded(child: Padding(padding: const EdgeInsets.only(top: 3.44), child: Text('صيدلية الديوان', maxLines: 1, softWrap: false, overflow: TextOverflow.fade, style: cssRuqaa(20.8, wGold, 29.11)))),
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 5), actions[i]],
                  ]),
                ),
              ]),
            ),
            Positioned(
              right: 19,
              left: onClose == null ? 19 : 60,
              top: top + titleTop,
              child: Row(children: [
                if (icon != null) ...[icon!, const SizedBox(width: 6)],
                Flexible(child: Text(title, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: cssRuqaa(16.8, wTitle, 23.52))),
              ]),
            ),
            if (onClose != null) Positioned(
              left: 12,
              top: top + 55,
              child: Box(width: 44, height: 44, color: const Color(0x24FFFFFF), radius: 12, label: 'إغلاق', onTap: onClose, child: const WebIc('lu_x', size: 22, color: Colors.white)),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DropShadow extends CustomPainter {
  const _DropShadow();

  @override
  void paint(Canvas canvas, Size size) {
    // drawn outside the bar only, so it never tints the bar itself
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, size.height, size.width, 16));
    canvas.drawRect(
      Rect.fromLTRB(10, 10, size.width - 10, size.height - 2),
      Paint()
        ..color = const Color(0x8C0F1C38)
        ..maskFilter = const ui.MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DropShadow old) => false;
}
