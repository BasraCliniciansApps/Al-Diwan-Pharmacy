// «سجل توحيد الوارد» (unify.js): every item of the incoming lists by its name
// and company, made one under an item of the stock (or a new one), the name
// and link carried to the lists, the returns and the imported bonus; the
// prices of the lists never change.
import 'dart:convert';

import 'js.dart';
import 'ledger.dart';
import 'list_edits.dart' show listPath;
import 'purchases.dart';

/// unNorm: lower case, letters and digits (Latin and Arabic) only.
String unNorm(Object? s) => jsStr(s ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9\u0600-\u06FF]'), '');

/// unSkip: no name, or the importer's placeholders.
bool unSkip(String n) => n.isEmpty || n == 'المواد مفقودة' || n.startsWith('مواد القائمة');

/// The key of a line: its name and company.
String unKey(Json l) => '${unNorm(l['name'])}|${unNorm(l['company'])}';

/// «الحالة»: بحاجة لربط أو توحيد / مربوطة / الكل.
const unifyStates = [('todo', 'بحاجة لربط أو توحيد'), ('done', 'مربوطة'), ('all', 'الكل')];

/// One name of the lists (unRows' g).
class UnGroup {
  UnGroup(this.key, this.company);
  final String key, company;
  final names = <String, int>{};
  final refs = <(Json, int)>[];
  final pids = <String>{};
  int unlinked = 0, uni = 0;
  String last = '';
  double lastCost = 0;
  late String name;
  Json? prod;

  /// ok: one item of the stock; none: none; part: some lines not linked;
  /// multi: two items or more.
  late String state;
  int get n => refs.length;
}

List<Json> _items(Json r) => [for (final l in r['items'] is List ? r['items'] as List : const []) if (l is Map) l.cast<String, dynamic>()];

bool _has(Object? pid) => pid != null && pid != '';

/// unRows: the lists not cancelled, their lines by name and company; the name
/// written most, the cost of the latest, by name.
List<UnGroup> unifyRows(PurData d, List<Json> products) {
  final map = <String, UnGroup>{}, byId = {for (final p in products) jsStr(p['id']): p};
  for (final r in d.purchases) {
    if (truthy(r['cancelled'])) continue;
    final items = _items(r);
    for (var i = 0; i < items.length; i++) {
      final l = items[i], nm = jsStr(l['name'] ?? '');
      if (unSkip(str(l['name']).isEmpty ? '' : nm)) continue;
      final k = unKey(l);
      final g = map.putIfAbsent(k, () => UnGroup(k, str(l['company'])));
      g.names[nm] = (g.names[nm] ?? 0) + 1;
      g.refs.add((r, i));
      final pr = _has(l['pid']) ? byId[jsStr(l['pid'])] : null;
      if (pr != null) {
        g.pids.add(jsStr(pr['id']));
      } else {
        g.unlinked++;
      }
      final date = str(r['date']), cost = puNum(l['cost']);
      if (date.compareTo(g.last) >= 0) {
        g.last = date;
        if (cost > 0) g.lastCost = cost;
      }
      if (truthy(l['uni'])) g.uni++;
    }
  }
  final out = map.values.toList();
  for (final g in out) {
    var best = g.names.entries.first;
    for (final e in g.names.entries) {
      if (e.value > best.value) best = e;
    }
    g.name = best.key;
    g.prod = g.pids.length == 1 && g.unlinked == 0 ? byId[g.pids.first] : null;
    g.state = g.unlinked > 0 || g.pids.isEmpty ? (g.pids.isNotEmpty ? 'part' : 'none') : (g.pids.length > 1 ? 'multi' : 'ok');
  }
  final at = List.generate(out.length, (i) => i)
    ..sort((a, b) {
      final c = arCompare(out[a].name.toLowerCase(), out[b].name.toLowerCase());
      return c != 0 ? c : a - b;
    });
  return [for (final i in at) out[i]];
}

/// The rows shown: by the state and the words typed (name or company).
List<UnGroup> unifyShown(List<UnGroup> all, {String st = 'todo', String q = ''}) {
  final s = q.trim().toLowerCase();
  return [
    for (final g in all)
      if ((st == 'all' || (st == 'todo' ? g.state != 'ok' : g.state == 'ok')) && (s.isEmpty || g.name.toLowerCase().contains(s) || g.company.toLowerCase().contains(s))) g
  ];
}

/// What [plan] does to the documents it read: the lists' lines and the
/// ledger's returns and imported bonus of [keys] (and of [names]) take the
/// target's name and link; a line already put in the stock of another item
/// stays as it is (its cancel would take it from an item it never went to).
typedef UnOutcome = ({List<Map<String, dynamic>> writes, int skipped, int lists});

/// The paths [planUnify] reads for these groups: the target item, the items
/// the lines are linked to now (the server says which are still items), and
/// the lists and the ledger events that hold them.
({List<String> items, List<String> docs}) unifyReads(PurData d, List<UnGroup> sel, int pid) {
  final names = {for (final g in sel) for (final n in g.names.keys) unNorm(n)};
  final lists = <String>{for (final g in sel) for (final (r, _) in g.refs) listPath(jsStr(r['id']))};
  final events = <Json>[
    for (final e in d.ledger)
      if ((e['kind'] == 'ret' && _items(e).any((it) => names.contains(unNorm(it['name'])))) || (e['kind'] == 'bimp' && names.contains(unNorm(e['name'])))) e
  ];
  final olds = <String>{
    for (final g in sel)
      for (final (r, i) in g.refs)
        if (_items(r).length > i && _has(_items(r)[i]['pid'])) jsStr(_items(r)[i]['pid']),
    for (final e in events)
      if (e['kind'] == 'ret' && truthy(e['stockOut']))
        for (final it in _items(e))
          if (names.contains(unNorm(it['name'])) && _has(it['pid'])) jsStr(it['pid'])
  }..remove('$pid');
  return (
    items: ['pharmacy_products/$pid', for (final o in olds) if (RegExp(r'^\d+$').hasMatch(o)) 'pharmacy_products/$o'],
    docs: [...lists, for (final e in events) ledgerPath(jsStr(e['id']))],
  );
}

/// unApply's writes on the server's copy: [keys] the groups, [names] their
/// names (unNorm), [isItem] whether an id is an item of the stock where the
/// server's copy of it was not read. The item's name and maker as the server has them.
UnOutcome planUnify(Map<String, Json?> docs, {required Set<String> keys, required Set<String> names, required int pid, required bool Function(Object? pid) isItem, required String upd}) {
  final item = docs['pharmacy_products/$pid'];
  if (item == null) throw StateError('gone');
  final name = str(item['name']), brand = str(item['brand']);
  bool other(Object? p) {
    if (!_has(p) || jsStr(p) == '$pid') return false;
    final path = 'pharmacy_products/${jsStr(p)}';
    return docs.containsKey(path) ? docs[path] != null : isItem(p);
  }

  List<Object?> raw(Json doc) => doc['items'] is List ? doc['items'] as List : const [];
  final writes = <Map<String, dynamic>>[];
  var skipped = 0, lists = 0;
  for (final MapEntry(key: path, value: doc) in docs.entries) {
    if (doc == null) continue;
    if (path.startsWith('pharmacy_purchases/')) {
      if (truthy(doc['cancelled'])) continue;
      var ch = false;
      final next = [
        for (final x in raw(doc))
          () {
            if (x is! Map) return x;
            final l = x.cast<String, dynamic>();
            if (unSkip(str(l['name']).isEmpty ? '' : jsStr(l['name'])) || !keys.contains(unKey(l))) return l;
            if (other(l['pid']) && l['applied'] != false) {
              skipped++;
              return l;
            }
            ch = true;
            return <String, dynamic>{...l, 'name': name, 'pid': pid, if (!truthy(l['company']) && brand.isNotEmpty) 'company': brand, 'uni': 1};
          }()
      ];
      if (ch) {
        lists++;
        writes.add({'m': 'update', 'path': path, 'data': {'items': next, '_u': upd}});
      }
    } else if (path.startsWith('pharmacy_ledger/')) {
      if (doc['kind'] == 'ret') {
        var ch = false;
        final next = [
          for (final x in raw(doc))
            () {
              if (x is! Map) return x;
              final it = x.cast<String, dynamic>();
              if (!names.contains(unNorm(it['name']))) return it;
              if (truthy(doc['stockOut']) && other(it['pid'])) {
                skipped++;
                return it;
              }
              ch = true;
              return <String, dynamic>{...it, 'name': name, 'pid': pid};
            }()
        ];
        if (ch) writes.add({'m': 'setMerge', 'path': path, 'data': {'items': next, 'upd': upd, '_u': upd}});
      } else if (doc['kind'] == 'bimp' && names.contains(unNorm(doc['name']))) {
        writes.add({'m': 'setMerge', 'path': path, 'data': {'name': name, 'pid': pid, 'upd': upd, '_u': upd}});
      }
    }
  }
  return (writes: writes, skipped: skipped, lists: lists);
}

/// What a unification may write (checked on every save): lines taking one
/// item's name and link, nothing else of them; the lists by their lines, the
/// ledger's returns by their lines and its imported bonus by their name. A
/// line in the stock of another item (a list's line not marked unapplied, a
/// return's that took it out) keeps it: its item must have been read, and be
/// gone.
String? unifyRefusal(List<Map<String, dynamic>> writes, Map<String, Json?> docs) {
  // every line already the item's, or kept: nothing to write
  if (writes.isEmpty) return null;
  final changedPids = <Object?>{};
  Json? item(int p) => docs['pharmacy_products/$p'];
  String js(Object? x) => jsonEncode(x);
  bool gone(Object? p) {
    final path = 'pharmacy_products/${jsStr(p)}';
    return docs.containsKey(path) && docs[path] == null;
  }

  // a line the same, or with the item's name and link (and its company when it had none)
  bool line(Object? wasRaw, Object? now, {required bool list, required bool stockOut}) {
    if (wasRaw is! Map || now is! Map) return js(wasRaw) == js(now);
    final was = wasRaw.cast<String, dynamic>(), n = now.cast<String, dynamic>();
    if (js(n) == js(was)) return true;
    final allowed = list ? const {'name', 'pid', 'company', 'uni'} : const {'name', 'pid'};
    for (final k in {...was.keys, ...n.keys}) {
      if (allowed.contains(k)) continue;
      if (js(was[k]) != js(n[k])) return false;
    }
    if (n['pid'] is! int || (n['pid'] as int) <= 0) return false;
    final it = item(n['pid'] as int);
    if (it == null || n['name'] != str(it['name'])) return false;
    changedPids.add(n['pid']);
    if (list && n['uni'] != 1) return false;
    if (list && js(n['company']) != js(was['company']) && (truthy(was['company']) || n['company'] is! String)) return false;
    // its old item: the same, or read and gone, unless it never went in the stock
    final old = was['pid'];
    final kept = list ? was['applied'] != false : stockOut;
    if (_has(old) && jsStr(old) != jsStr(n['pid']) && kept && !gone(old)) return false;
    return true;
  }

  final seen = <String>{};
  for (final w in writes) {
    final path = '${w['path']}', data = (w['data'] as Map).cast<String, dynamic>(), was = docs[path];
    if (!seen.add(path) || was == null) return path;
    List<Object?> raw(Json d) => d['items'] is List ? d['items'] as List : const [];
    if (path.startsWith('pharmacy_purchases/')) {
      if (w['m'] != 'update' || truthy(was['cancelled']) || !data.keys.every(const {'items', '_u'}.contains) || data['_u'] is! String || data['items'] is! List) return path;
      final old = raw(was), now = data['items'] as List;
      if (old.length != now.length) return path;
      for (var i = 0; i < old.length; i++) {
        if (!line(old[i], now[i], list: true, stockOut: false)) return path;
      }
    } else if (path.startsWith('pharmacy_ledger/')) {
      if (w['m'] != 'setMerge' || data['upd'] is! String || data['_u'] != data['upd']) return path;
      if (was['kind'] == 'ret') {
        if (!data.keys.every(const {'items', 'upd', '_u'}.contains) || data['items'] is! List) return path;
        final old = raw(was), now = data['items'] as List;
        if (old.length != now.length) return path;
        for (var i = 0; i < old.length; i++) {
          if (!line(old[i], now[i], list: false, stockOut: truthy(was['stockOut']))) return path;
        }
      } else if (was['kind'] == 'bimp') {
        if (!data.keys.every(const {'name', 'pid', 'upd', '_u'}.contains) || data['pid'] is! int) return path;
        final it = item(data['pid'] as int);
        if (it == null || data['name'] != str(it['name'])) return path;
        changedPids.add(data['pid']);
      } else {
        return path;
      }
    } else {
      return path;
    }
  }
  // one item for all
  if (changedPids.length > 1) return 'two items';
  return null;
}
