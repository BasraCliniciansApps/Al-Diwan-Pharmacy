// In-page tabs (Saad 2/1/2027, never oval pills): one strip, the choices side
// by side with a line between them; the chosen one tinted, bold, gold under it.
import 'dart:math';

import 'package:flutter/material.dart';

import 'css.dart';

const _navy = Color(0xFF0F1C38), _line = Color(0xFFE2E8F0), _gold = Color(0xFFF9A825), _tint = Color(0xFFFFF4DC), _mute = Color(0xFF64748B);

class TabStrip extends StatelessWidget {
  const TabStrip({super.key, required this.tabs, required this.on, required this.onTap, this.icons});

  /// (value, key, label).
  final List<(String, String, String)> tabs;
  final String on;

  /// An icon before each word, in the tabs' order.
  final List<String>? icons;
  final ValueChanged<String> onTap;

  TextStyle _style(bool chosen) => css(12, chosen ? FontWeight.w800 : FontWeight.w700, chosen ? _navy : _mute, 18);

  @override
  Widget build(BuildContext context) {
    // each tab its word's share of the width
    final widths = [
      for (final t in tabs) (TextPainter(text: TextSpan(text: t.$3, style: _style(true)), textDirection: TextDirection.rtl, textScaler: MediaQuery.textScalerOf(context))..layout()).width + (icons == null ? 16 : 38)
    ];
    return Container(
      height: 44,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), border: Border.all(color: _line)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (i, t) in tabs.indexed) ...[
          if (i > 0) const VerticalDivider(width: 1, thickness: 1, indent: 9, endIndent: 9, color: Color(0xFFCBD5E1)),
          Expanded(
            flex: max(1, (widths[i] * 10).round()),
            child: GestureDetector(
              key: Key(t.$2),
              behavior: HitTestBehavior.opaque,
              onTap: () => onTap(t.$1),
              child: Container(
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: on == t.$1 ? const BoxDecoration(color: _tint, border: Border(bottom: BorderSide(color: _gold, width: 3))) : null,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (icons != null) ...[WebIc(icons![i], size: 16, color: on == t.$1 ? _navy : _mute), const SizedBox(width: 6)],
                    Text(t.$3, maxLines: 1, style: _style(on == t.$1)),
                  ]),
                ),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
