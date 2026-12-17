import 'package:diwan_ui/diwan_ui.dart';
import 'package:material_ui/material_ui.dart';

/// أرقام بفواصل آلاف لاتينية (كالويب).
String fmtNum(num n, {int frac = 0}) {
  final neg = n < 0;
  final s = n.abs().toStringAsFixed(frac);
  final parts = s.split('.');
  final b = StringBuffer();
  for (var i = 0; i < parts[0].length; i++) {
    if (i > 0 && (parts[0].length - i) % 3 == 0) b.write(',');
    b.write(parts[0][i]);
  }
  return '${neg ? '-' : ''}$b${parts.length > 1 ? '.${parts[1]}' : ''}';
}

/// بطاقة بيضاء بحدّ ناعم (نمط الحقول الموحّدة).
class DCard extends StatelessWidget {
  const DCard({super.key, required this.child, this.padding = const EdgeInsets.all(14), this.onTap, this.selected = false});
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    return Material(
      color: context.cSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? DiwanColors.gold : context.cBorder, width: selected ? 2 : 1),
      ),
      child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

class Kpi extends StatelessWidget {
  const Kpi({super.key, required this.label, required this.value, this.color, this.onTap, this.hint});
  final String label, value;
  final String? hint;
  final Color? color;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: TextStyle(color: context.cTextSub, fontSize: 13)),
        const SizedBox(height: 4),
        Directionality(textDirection: TextDirection.ltr, child: Text(value, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: color ?? context.cText))),
        if (hint != null) Text(hint!, style: TextStyle(color: context.cTextSub, fontSize: 11)),
      ]),
    );
  }
}
