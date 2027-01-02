// The count on a medicine's card: the packs in a large number, the parts in a
// smaller one, each over its own name (the owner's choice over «1 + 94»).
import 'package:flutter/widgets.dart';

import '../../core/js.dart';
import '../../core/stock.dart';
import 'css.dart';

/// A batch in words: «1 عبوة + 94 جزء». The web writes the part's size here
/// («94 1») when the item holds no name for its part.
String batchWords(Map b, Map p) {
  final q = intOf(b['q']), l = intOf(b['l']);
  if (l == 0) return '$q عبوة';
  return '${q != 0 ? '$q عبوة + ' : ''}$l جزء';
}

class CardCount extends StatelessWidget {
  const CardCount(this.p, {super.key, required this.packs, required this.parts, this.big = false});
  final Map p;
  final int packs, parts;

  /// A card without the −/+ buttons has room for larger numbers.
  final bool big;

  Widget _unit(String n, String word, bool small) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text(n, style: css(big ? (small ? 22 : 30) : (small ? 16 : 20), FontWeight.w900, small ? const Color(0xFFB45309) : const Color(0xFF0F1C38), big ? 32 : 22)),
        Text(word, style: css(12, FontWeight.w400, const Color(0xFF64748B), 16)),
      ]);

  @override
  Widget build(BuildContext context) {
    final loose = hasRetail(p) ? parts : 0;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.rtl, children: [
        if (packs != 0 || loose == 0) _unit('$packs', 'عبوة', false),
        if (packs != 0 && loose != 0) Container(width: 1, height: big ? 32 : 24, margin: EdgeInsets.symmetric(horizontal: big ? 16 : 7), color: const Color(0xFFD9DEE8)),
        if (loose != 0) _unit('$loose', 'جزء', true),
      ]),
    );
  }
}
