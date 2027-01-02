// «سجل الأدوية»'s rules (catalog.js renderCatalog): every item in the order it
// was entered, and the filters over it.
import 'js.dart';
import 'barcode.dart';

/// datahub.js dhNormKey: a name without its sizes, pack words and punctuation.
String similarKey(String name) => name
    .toLowerCase()
    .replaceAll(RegExp(r'\d+(\.\d+)?\s*(mg|mcg|g|ml|iu|%|gm|l)\b'), ' ')
    .replaceAll(RegExp(r'\bx\s*\d+\b'), ' ')
    .replaceAll(RegExp(r'\b(tablets?|tabs?|capsules?|caps|cap|syp|susp|amp|supp\w*|syrup|cream|ointment|gel|drops?|eye|ear|nasal|spray|lotion|shampoo|solution|suspension|ampoules?|vials?|vial|inj\w*|sachets?|soap|forte|plus|film|coated|effervescent|oral|strip|strips|pcs|count)\b'), ' ')
    .replaceAll(RegExp('[^a-z؀-ۿ]+'), '');

/// The items that share a name key with another: id to (key, how many share it).
Map<int, (String, int)> similarNames(Iterable<Json> items) {
  final pool = <String, List<int>>{};
  for (final p in items) {
    final k = similarKey(str(p['name']));
    if (k.length >= 4) pool.putIfAbsent(k, () => []).add(intOf(p['id']));
  }
  return {
    for (final e in pool.entries)
      if (e.value.length > 1)
        for (final id in e.value) id: (e.key, e.value.length)
  };
}

const registerFilters = {
  'nobc': 'بلا باركود',
  'bc': 'بباركود',
  'npr': 'غير مسعّرة',
  'pr': 'مسعّرة',
  'nocost': 'بلا سعر شراء',
  'sim': 'أسماء متشابهة',
  'todo': 'غير المكتملة',
  'inc': 'ناقصة التفاصيل',
  'cnt': 'مجرودة',
  'unc': 'لم تُجرد',
  'arch': 'الأرشيف',
};

/// Filters that cannot stand together.
const _opposites = {'nobc': 'bc', 'bc': 'nobc', 'pr': 'npr', 'npr': 'pr', 'cnt': 'unc', 'unc': 'cnt'};

/// catFToggle.
Set<String> toggleFilter(Set<String> on, String k) => on.contains(k) ? ({...on}..remove(k)) : ({...on, k}..remove(_opposites[k]));

bool registerMatches(Json p, String k, Map<int, (String, int)> similar) {
  final priced = num0(p['price']) > 0, coded = barcodesOf(p).isNotEmpty;
  return switch (k) {
    'nobc' => !coded,
    'bc' => coded,
    'npr' => !priced,
    'pr' => priced,
    'nocost' => !(num0(p['costPrice']) > 0),
    'sim' => similar.containsKey(intOf(p['id'])),
    'todo' => !(priced && coded),
    'inc' => truthy(p['incomplete']),
    'cnt' => p['counted'] == true,
    'unc' => p['counted'] != true,
    'arch' => truthy(p['arch']),
    _ => true,
  };
}
