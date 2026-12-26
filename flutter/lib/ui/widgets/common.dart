import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../app_state.dart';
import '../icons.g.dart';
import '../theme.dart';

class Ic extends StatelessWidget {
  const Ic(this.name, {super.key, this.size = 20, this.color = navy});
  final String name;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SvgPicture.string(svgIcons[name] ?? svgIcons['lu_info']!,
      width: size, height: size, colorFilter: ColorFilter.mode(color, BlendMode.srcIn));
}

/// Arabic text-selection menu (no system-default English).
Widget arabicMenu(BuildContext context, EditableTextState state) {
  String label(ContextMenuButtonType t, String? fallback) => switch (t) {
        ContextMenuButtonType.cut => 'قص',
        ContextMenuButtonType.copy => 'نسخ',
        ContextMenuButtonType.paste => 'لصق',
        ContextMenuButtonType.selectAll => 'تحديد الكل',
        _ => fallback ?? '',
      };
  final items = [
    for (final b in state.contextMenuButtonItems)
      if (label(b.type, b.label).isNotEmpty) ContextMenuButtonItem(onPressed: b.onPressed, type: ContextMenuButtonType.custom, label: label(b.type, b.label))
  ];
  return AdaptiveTextSelectionToolbar.buttonItems(anchors: state.contextMenuAnchors, buttonItems: items);
}

/// The one input style of the app: every field is 48 high.
class AppField extends StatelessWidget {
  const AppField({
    super.key,
    this.controller,
    required this.hint,
    this.ltr = false,
    this.obscure = false,
    this.keyboard,
    this.onChanged,
    this.onSubmitted,
    this.autofocus = false,
    this.fill = Colors.white,
    this.prefix,
    this.suffix,
    this.align,
    this.weight = FontWeight.w500,
  });
  final TextEditingController? controller;
  final String hint;
  final bool ltr, obscure, autofocus;
  final TextInputType? keyboard;
  final ValueChanged<String>? onChanged, onSubmitted;
  final Color fill;
  final Widget? prefix, suffix;
  final TextAlign? align;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder b(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c));
    return SizedBox(
      height: 48,
      child: TextField(
        controller: controller,
        obscureText: obscure,
        autofocus: autofocus,
        keyboardType: keyboard,
        textDirection: ltr ? TextDirection.ltr : null,
        textAlign: align ?? (ltr ? TextAlign.left : TextAlign.start),
        textAlignVertical: TextAlignVertical.center,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        style: ts(16, weight),
        contextMenuBuilder: arabicMenu,
        autocorrect: false,
        enableSuggestions: false,
        maxLines: 1,
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: ts(15, FontWeight.w400, textSub),
          filled: true,
          fillColor: fill,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14),
          enabledBorder: b(border),
          focusedBorder: b(navy),
          prefixIcon: prefix,
          suffixIcon: suffix,
        ),
      ),
    );
  }
}

/// Gold ornament of the web header (--orn): two squares and corner diamonds.
class Ornament extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = gold.withValues(alpha: .13);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var x = size.width - 56; x > -56; x -= 56) {
      for (var y = 0.0; y < size.height; y += 56) {
        final c = Offset(x + 28, y + 28);
        final r = Rect.fromCenter(center: c, width: 28, height: 28);
        canvas.drawRect(r, paint);
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(pi / 4);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: 28, height: 28), paint);
        canvas.restore();
        for (final d in [Offset(x, y), Offset(x, y + 56)]) {
          canvas.drawPath(Path()..addPolygon([d + const Offset(0, -7), d + const Offset(7, 0), d + const Offset(0, 7), d + const Offset(-7, 0)], true), paint);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(Ornament oldDelegate) => false;
}

class SyncDot extends StatelessWidget {
  const SyncDot({super.key});

  @override
  Widget build(BuildContext context) {
    final e = AppScope.of(context).engine;
    final color = e.errors.isNotEmpty ? danger : (e.offline ? const Color(0xFF94A3B8) : (e.loading ? amber : const Color(0xFF22C55E)));
    return Container(
      key: const Key('syncDot'),
      width: 12,
      height: 12,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: navy, width: 2)),
    );
  }
}

/// Fixed navy header with the gold line; the progress line sits under it.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key, required this.title, required this.icon, this.brand = true, this.actions = const [], this.below, this.trailing});
  final String title, icon;
  final bool brand;
  final List<Widget> actions;
  final Widget? below, trailing;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final titleRow = SizedBox(
      height: 30,
      child: Row(children: [
        Ic(icon, size: 18, color: titleGrey),
        const SizedBox(width: 6),
        Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rq(17, titleGrey))),
        if (trailing != null) trailing!,
      ]),
    );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Container(
        color: navy,
        child: CustomPaint(
          painter: Ornament(),
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 11, 16, 6),
            child: Column(children: [
              if (brand) ...[
                SizedBox(
                  height: 40,
                  child: Row(children: [
                    SizedBox(
                      width: 40,
                      height: 40,
                      child: Stack(clipBehavior: Clip.none, children: [
                        ClipRRect(borderRadius: BorderRadius.circular(11), child: Image.asset('assets/images/logo.jpg', width: 38, height: 38, fit: BoxFit.cover)),
                        const Positioned(left: -3, bottom: -1, child: SyncDot()),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text('صيدلية الديوان', maxLines: 1, style: rq(21, gold))),
                    ),
                    for (final a in actions) Padding(padding: const EdgeInsetsDirectional.only(start: 5), child: a),
                  ]),
                ),
                const SizedBox(height: 4),
              ],
              titleRow,
              if (below != null) ...[const SizedBox(height: 8), below!],
            ]),
          ),
        ),
      ),
      Container(height: 1.5, color: const Color(0xD9F4B73F)),
      SizedBox(
        height: 3,
        width: double.infinity,
        child: s.showProgress ? const LinearProgressIndicator(key: Key('progress'), color: gold, backgroundColor: navy, minHeight: 3) : const ColoredBox(color: navy),
      ),
    ]);
  }
}

class HeaderButton extends StatelessWidget {
  const HeaderButton({super.key, required this.icon, required this.label, this.onTap, this.badge = 0});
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
          child: Opacity(
            opacity: onTap == null ? .45 : 1,
            child: Stack(clipBehavior: Clip.none, children: [
              Container(
                width: 36,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: gold.withValues(alpha: .5)),
                ),
                child: Ic(icon, color: Colors.white),
              ),
              if (badge > 0)
                Positioned(
                  top: -4,
                  left: -2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    constraints: const BoxConstraints(minWidth: 17),
                    height: 17,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: danger, borderRadius: BorderRadius.circular(9)),
                    child: Text('$badge', style: ts(11, FontWeight.w800, Colors.white, 1.2)),
                  ),
                ),
            ]),
          ),
        ),
      );
}

class Pill extends StatelessWidget {
  const Pill(this.text, this.background, this.color, {super.key, this.size = 12});
  final String text;
  final Color background, color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size, FontWeight.w800, color, 1.4)),
      );
}

class AppButton extends StatelessWidget {
  const AppButton(this.label, {super.key, this.onTap, this.color = navy, this.textColor = Colors.white, this.icon});
  final String label;
  final VoidCallback? onTap;
  final Color color, textColor;
  final String? icon;

  @override
  Widget build(BuildContext context) => Material(
        color: onTap == null ? color.withValues(alpha: .5) : color,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Ic(icon!, size: 18, color: textColor), const SizedBox(width: 8)],
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(15, FontWeight.w800, textColor))),
            ]),
          ),
        ),
      );
}

/// Confirmation dialog in the app's own style.
Future<bool> appConfirm(BuildContext context, {required String title, String? text, required String confirm, String cancel = 'إلغاء'}) async {
  final r = await showDialog<bool>(
    context: context,
    barrierLabel: 'إغلاق',
    builder: (c) => Dialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(title, textAlign: TextAlign.center, style: ts(19, FontWeight.w800, navy)),
          if (text != null) ...[const SizedBox(height: 8), Flexible(child: SingleChildScrollView(child: Text(text, textAlign: TextAlign.center, style: ts(14, FontWeight.w500, textSub))))],
          const SizedBox(height: 18),
          Row(children: [
            Expanded(child: AppButton(confirm, onTap: () => Navigator.pop(c, true))),
            const SizedBox(width: 10),
            Expanded(child: AppButton(cancel, color: soft, textColor: navy, onTap: () => Navigator.pop(c, false))),
          ]),
        ]),
      ),
    ),
  );
  return r == true;
}

void appToast(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text, style: ts(14, FontWeight.w700, Colors.white)), backgroundColor: navy, behavior: SnackBarBehavior.floating));

/// Product picture, downloaded once; a neutral placeholder otherwise.
class ProductImage extends StatelessWidget {
  const ProductImage(this.img, {super.key, this.fit = BoxFit.contain, this.placeholder = 90});
  final Object? img;
  final BoxFit fit;
  final double placeholder;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.read(context).images;
    final ph = Center(child: Ic('lu_image', size: placeholder, color: const Color(0xFF94A3B8)));
    final src = img;
    if (store == null || src is! String || src.isEmpty) return ph;
    return FutureBuilder<Uint8List?>(
      future: store.load(src),
      builder: (c, s) => s.data == null
          ? ph
          : Image.memory(s.data!, fit: fit, gaplessPlayback: true, cacheWidth: 500, errorBuilder: (_, _, _) => ph),
    );
  }
}
