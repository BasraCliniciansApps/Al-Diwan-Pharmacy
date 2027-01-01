// The web's look in Flutter: the same numbers as the computed styles recorded
// in parity/spec (1 CSS px = 1 logical px, as Chrome on the same phone).
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme.dart';
import 'bar_icons.dart';
import 'drop_list.dart';
import 'web_icons.g.dart';

/// style.css variables used by the sales screen.
const wNavy = Color(0xFF0F1C38);
const wPop = Color(0xFF0A1428);
const wBg = Color(0xFFF1F5F9);
const wBarBg = Color(0xFFF2F4F8);
const wText = Color(0xFF0F172A);
const wMute = Color(0xFF5B6B82);
const wSub = Color(0xFF5B6578);
const wLabel = Color(0xFF334155);
const wSec = Color(0xFF475569);
const wControl = Color(0xFF718096);
const wLine = Color(0xFFE2E8F0);
const wSoftLine = Color(0xFFCBD5E1);
const wPillLine = Color(0xFFDFE4EE);
const wGold = Color(0xFFF9A825);
const wGoldLine = Color(0xFFF5B83D);
const wGreen = Color(0xFF15803D);
const wRed = Color(0xFFB91C1C);
const wRedSoft = Color(0xFFFEE2E2);
const wAmber = Color(0xFF92400E);
const wAmberSoft = Color(0xFFFEF3C7);
const wOkSoft = Color(0xFFDCFCE7);
const wOkText = Color(0xFF166534);
const wTitle = Color(0xFFCBD5E1);

/// Text with a CSS line box: [line] is the computed line-height in px, null is
/// «normal».
TextStyle css(double size, FontWeight weight, Color color, [double? line, double spacing = 0]) => ts(size, weight, color).copyWith(
      height: line == null ? null : line / size,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: spacing,
    );

TextStyle cssRuqaa(double size, Color color, double line) => rq(size, color, line / size).copyWith(leadingDistribution: TextLeadingDistribution.even, letterSpacing: 0);

/// One of the web's own SVG icons.
class WebIc extends StatelessWidget {
  const WebIc(this.name, {super.key, required this.size, this.color = wNavy});
  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.string(webSvg[name] ?? barSvg[name]!, width: size, height: size, colorFilter: ColorFilter.mode(color, BlendMode.srcIn));
}

/// A tappable box: background, radius, border, fixed size.
class Box extends StatelessWidget {
  const Box({super.key, this.width, this.height, this.color, this.radius = 0, this.border, this.borderWidth = 1, this.shadow, this.padding, this.alignment = Alignment.center, this.onTap, this.label, this.child});
  final double? width, height;
  final Color? color, border;
  final double radius, borderWidth;
  final List<BoxShadow>? shadow;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry? alignment;
  final VoidCallback? onTap;

  /// Spoken name of a button that shows only an icon.
  final String? label;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    Widget box = Container(
      width: width,
      height: height,
      alignment: alignment,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(radius),
        border: border == null ? null : Border.all(color: border!, width: borderWidth),
        boxShadow: shadow,
      ),
      child: child,
    );
    final tap = onTap == null
        ? null
        : () {
            dropFrom(context); // a list it opens drops from here
            onTap!();
          };
    if (tap != null) box = GestureDetector(behavior: HitTestBehavior.opaque, onTap: tap, child: box);
    return label == null ? box : Semantics(button: true, label: label, enabled: onTap != null, excludeSemantics: true, onTap: tap, child: box);
  }
}

/// CSS box-shadow: the blur radius of CSS is twice Flutter's sigma.
BoxShadow cssShadow(Color color, double dx, double dy, double blur, [double spread = 0]) =>
    BoxShadow(color: color, offset: Offset(dx, dy), blurRadius: blur > 1 ? (blur / 2 - .5) / .57735 : 0, spreadRadius: spread);
