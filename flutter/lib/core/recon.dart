// recon.js openRecon: the chain of recorded stock movements of each item, and
// where the balance changed between two of them without a movement.
import 'js.dart';

class StockGap {
  StockGap(this.pid, this.diff, this.diffLoose, this.kind, this.no, this.by);
  final String pid, kind, no, by;
  final int diff, diffLoose;
}

class Recon {
  Recon(this.moves, this.sales, this.cancels, this.edits, this.gaps);
  final int moves, sales, cancels, edits;
  final List<StockGap> gaps;
}

Recon recon(List<Json> moves) {
  final sorted = [...moves]..sort((a, b) => str(a['ts']).compareTo(str(b['ts'])));
  final by = <String, List<(Json, Map)>>{};
  var sales = 0, cancels = 0, edits = 0;
  for (final m in sorted) {
    final kind = m['kind'];
    if (kind == 'sale') {
      sales++;
    } else if (kind == 'cancel') {
      cancels++;
    } else if (kind == 'edit') {
      edits++;
    }
    for (final l in (m['lines'] is List ? m['lines'] as List : const [])) {
      if (l is Map) (by[str(l['p'])] ??= []).add((m, l));
    }
  }
  final gaps = <StockGap>[];
  for (final MapEntry(key: id, value: chain) in by.entries) {
    for (var i = 1; i < chain.length; i++) {
      final a = chain[i - 1].$2;
      final (m, b) = chain[i];
      final expected = intOf(a['q']) * 1000 + intOf(a['l']);
      final got = (intOf(b['q']) - intOf(b['dq'])) * 1000 + (intOf(b['l']) - intOf(b['dl']));
      if (expected != got) gaps.add(StockGap(id, intOf(b['q']) - intOf(b['dq']) - intOf(a['q']), intOf(b['l']) - intOf(b['dl']) - intOf(a['l']), str(m['kind']), str(m['no']), str(m['by'])));
    }
  }
  return Recon(sorted.length, sales, cancels, edits, gaps);
}
