import 'package:flutter/material.dart';

import 'css.dart';

/// .setup-sw: 52x32, the knob at the start when off.
class WebSwitch extends StatelessWidget {
  const WebSwitch({super.key, required this.on, required this.onTap, this.enabled = true});
  final bool on, enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        toggled: on,
        child: GestureDetector(
          onTap: enabled ? onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 52,
            height: 32,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: !enabled ? const Color(0xFFE2E8F0) : (on ? const Color(0xFF0B7A5A) : wControl), borderRadius: BorderRadius.circular(999)),
            alignment: on ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [cssShadow(const Color(0x59000000), 0, 1, 3)]),
              child: on ? const Center(child: WebIc('lu_check', size: 14, color: Color(0xFF0B7A5A))) : null,
            ),
          ),
        ),
      );
}
