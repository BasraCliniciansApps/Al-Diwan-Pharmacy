// data.js ingredientKey / getAlternatives.
import 'js.dart';
import 'stock.dart';

final _strength = RegExp(r'\d+(?:[.,]\d+)?\s*(?:mg|mcg|g|ml|iu|%)');
final _separators = RegExp(r'[+,/،&]|\band\b');
final _spaces = RegExp(r'\s+');

String ingredientKey(Object? str) {
  if (!truthy(str)) return '';
  final parts = jsStr(str)
      .toLowerCase()
      .replaceAll(_strength, ' ')
      .split(_separators)
      .map((s) => s.replaceAll(_spaces, ' ').trim())
      .where((s) => s.isNotEmpty)
      .toList()
    ..sort();
  return parts.join('+');
}

/// Same active ingredient: in stock first, then cheapest.
List<Json> getAlternatives(Json p, List<Json> products) {
  final key = ingredientKey(p['activeIngredient']);
  if (key.isEmpty) return const [];
  double price(Json x) {
    final n = num0(x['price']);
    return n == 0 ? 1e12 : n;
  }

  return stableSorted([
    for (final x in products)
      if (x['id'] != p['id'] && ingredientKey(x['activeIngredient']) == key) x
  ], (a, b) {
    final sa = isInStock(a) ? 0 : 1, sb = isInStock(b) ? 0 : 1;
    if (sa != sb) return sa - sb;
    return price(a).compareTo(price(b));
  });
}
