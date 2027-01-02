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

/// «سجل البدائل»: the other items of [pid]'s group.
List<int> altMembers(int pid, List<Json> products) {
  final self = products.where((p) => intOf(p['id']) == pid).firstOrNull;
  if (self == null || !truthy(self['subGid'])) return const [];
  return [for (final p in products) if (p['subGid'] == self['subGid'] && intOf(p['id']) != pid) intOf(p['id'])];
}

/// linkpick.js altFormApply and datahub.js dhAltLinkIds: what leaving [cur] as
/// the alternatives of [pid] changes. The group id of every item that gets
/// another one, null for an item left with none. [newGid] is for a group that
/// does not exist yet.
Map<int, String?> altChanges({required int pid, required List<int> base, required List<int> cur, required List<Json> products, required String newGid}) {
  final was = <int, String>{for (final p in products) intOf(p['id']): truthy(p['subGid']) ? jsStr(p['subGid']) : ''};
  final now = Map.of(was);
  final removed = [for (final id in base) if (!cur.contains(id)) id];
  if (removed.isNotEmpty) {
    final gid = was[removed.first] ?? '';
    for (final id in removed) {
      now[id] = '';
    }
    // a group of one is no group
    final rest = [for (final e in was.entries) if (gid.isNotEmpty && e.value == gid && !removed.contains(e.key)) e.key];
    if (rest.length < 2) {
      for (final id in rest) {
        now[id] = '';
      }
    }
  }
  if (cur.any((id) => !base.contains(id))) {
    final ids = [pid, ...cur];
    final old = {for (final id in ids) if ((now[id] ?? '').isNotEmpty) now[id]!};
    final gid = (now[pid] ?? '').isNotEmpty ? now[pid]! : (old.isEmpty ? newGid : old.first);
    // joining an item of another group brings its whole group
    for (final id in [for (final e in now.entries) if (old.contains(e.value)) e.key, ...ids]) {
      if (now.containsKey(id)) now[id] = gid;
    }
  }
  return {for (final e in now.entries) if (e.value != was[e.key]) e.key: e.value.isEmpty ? null : e.value};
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
