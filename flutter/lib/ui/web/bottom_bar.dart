import 'package:flutter/material.dart';

import 'css.dart';

/// A page's tabs moved to a bar at the bottom (Saad's design for the phone):
/// an icon over its name, the open one in navy and bold.
class BottomTabBar<T> extends StatelessWidget {
  const BottomTabBar({super.key, required this.tabs, required this.on, required this.onTap});

  /// (value, key, icon, name), right to left.
  final List<(T, String, String, String)> tabs;
  final T on;
  final ValueChanged<T> onTap;

  static const _off = Color(0xFF7C8AA0);

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Colors.white, border: const Border(top: BorderSide(color: wLine)), boxShadow: [cssShadow(const Color(0x0F0F1C38), 0, -2, 8)]),
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: SizedBox(
          height: 66,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (value, key, icon, name) in tabs)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: value == on,
                  child: GestureDetector(
                    key: Key(key),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onTap(value),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      WebIc(icon, size: 24, color: value == on ? wNavy : _off),
                      const SizedBox(height: 3),
                      // two words may take two lines; one word never breaks: it shrinks to fit
                      if (name.contains(' '))
                        Text(name, maxLines: 2, textAlign: TextAlign.center, style: css(12, value == on ? FontWeight.w800 : FontWeight.w600, value == on ? wNavy : _off, 14))
                      else
                        FittedBox(fit: BoxFit.scaleDown, child: Text(name, maxLines: 1, softWrap: false, textAlign: TextAlign.center, style: css(12, value == on ? FontWeight.w800 : FontWeight.w600, value == on ? wNavy : _off, 14))),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      );
}
