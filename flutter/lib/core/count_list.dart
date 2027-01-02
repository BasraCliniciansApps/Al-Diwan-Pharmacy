// A count list (web count.js): what may be done to it. Pure: every function
// changes the map it is given, as the web changes its own object.
import 'dart:math';

import 'js.dart';
import 'pricing.dart';
import 'stock.dart';

List<Json> countRows(Json l) => [for (final x in l['rows'] is List ? l['rows'] as List : const []) (x as Map).cast<String, dynamic>()];
List<Json> countGroups(Json l) => [for (final x in l['groups'] is List ? l['groups'] as List : const []) (x as Map).cast<String, dynamic>()];

/// cnNum, cnInt.
num countNum(Object? v) {
  final n = double.tryParse(str(v)) ?? 0;
  return n < 0 ? 0 : (n == n.roundToDouble() ? n.round() : n);
}

int countInt(Object? v) => countNum(v).floor();

final _random = Random();

/// cnId.
String countId() {
  const abc = '0123456789abcdefghijklmnopqrstuvwxyz';
  return 'c${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${[for (var i = 0; i < 3; i++) abc[_random.nextInt(36)]].join()}';
}

/// cnUnits: the lines a product has, the one sold first on top.
List<String> countUnits(Map p) {
  if (!hasRetail(p)) return const ['pack'];
  var m = str(p['sellPri']);
  if (!const ['pack', 'part', 'packOnly', 'partOnly'].contains(m)) m = 'pack';
  if (m == 'partOnly') return const ['part'];
  if (m == 'packOnly') return const ['pack'];
  final auto = m == 'pack' && intOf(p['qty']) <= 0 && intOf(p['loose']) > 0;
  return m == 'part' || auto ? const ['part', 'pack'] : const ['pack', 'part'];
}

/// cnSysOf.
int countStock(Map p, Object? unit) => unit == 'part' ? intOf(p['loose']) : intOf(p['qty']);

/// cnDefPrice.
String _defPrice(Map p, Object? unit) {
  final v = countNum(unit == 'part' ? subPriceOf(p) : p['price']);
  return v == 0 ? '' : '$v';
}

/// cnSyncParts, cnNormalize and cnFollow: the lines as the screen shows them.
/// A line of parts beside each pack that has them, prices and counts that follow
/// the stock, the oldest product first.
/// [hold]: lines whose typed price has not reached the product yet.
void countRefresh(Json l, Map<int, Json> items, {Set<Object?> hold = const {}}) {
  final rows = countRows(l);
  final follows = l['apply'] != false, frozen = l['frozen'] == true;
  final byPid = <int, List<Json>>{};
  for (final r in rows) {
    final p = items[intOf(r['pid'])];
    (byPid[intOf(r['pid'])] ??= []).add(r);
    if (p == null || frozen || hold.contains(r['id']) || (r['pe'] == true && !follows)) continue;
    final v = _defPrice(p, r['unit']);
    if (str(r['price']) != v) r['price'] = v;
  }
  for (final e in byPid.entries) {
    final p = items[e.key];
    if (p == null) continue;
    final mine = e.value, want = countUnits(p);
    for (final r in mine) {
      r['nm'] = p['name'];
    }
    final ts = mine.map((r) => countNum(r['ts'])).reduce(min);
    final seed = follows && mine.any((r) => str(r['cnt']).isNotEmpty);
    for (final u in want) {
      if (mine.any((r) => r['unit'] == u)) continue;
      rows.insert(rows.indexOf(mine.last) + 1, <String, dynamic>{
        'id': '${mine.first['id']}-$u',
        'gid': mine.first['gid'],
        'pid': e.key,
        'unit': u,
        'cnt': seed ? '${countStock(p, u)}' : '',
        'price': _defPrice(p, u),
        'ts': ts,
        'auto': 1,
        if (seed) 'sq': countStock(p, u),
      });
    }
    // a unit the product no longer has, never counted
    for (final r in [...mine]) {
      if (!want.contains(r['unit']) && str(r['cnt']).isEmpty) {
        _trash(l, [r]);
        rows.remove(r);
      }
    }
  }
  if (!frozen) {
    for (final r in rows) {
      final p = items[intOf(r['pid'])];
      if (p == null || str(r['cnt']).isEmpty) continue;
      final now = countStock(p, r['unit']);
      if (follows) {
        if (truthy(r['ov']) && countInt(r['cnt']) == now) r['ov'] = 0;
        if (!truthy(r['ov'])) {
          if (countInt(r['cnt']) != now) r['cnt'] = '$now';
          r['sq'] = now;
          continue;
        }
      }
      if (r['sq'] == null) {
        if (!truthy(r['applied']) && countInt(r['cnt']) != now) continue;
        r['sq'] = truthy(r['applied']) ? countInt(r['cnt']) : now;
      }
      if (now == intOf(r['sq'])) continue;
      if (countInt(r['cnt']) == intOf(r['sq'])) r['cnt'] = '$now';
      r['sq'] = now;
    }
  }
  final first = <int, num>{};
  for (final r in rows) {
    final pid = intOf(r['pid']), t = countNum(r['ts']);
    if (!first.containsKey(pid) || t < first[pid]!) first[pid] = t;
  }
  int top(Json r) {
    final p = items[intOf(r['pid'])];
    return r['unit'] == (p == null ? 'pack' : countUnits(p).first) ? 0 : 1;
  }

  final order = [for (var i = 0; i < rows.length; i++) i]
    ..sort((a, b) {
      final x = rows[a], y = rows[b];
      var d = first[intOf(x['pid'])]!.compareTo(first[intOf(y['pid'])]!);
      if (d == 0) d = intOf(x['pid']) - intOf(y['pid']);
      if (d == 0) d = top(x) - top(y);
      return d == 0 ? a - b : d;
    });
  l['rows'] = [for (final i in order) rows[i]];
}

void _trash(Json l, List<Json> gone) {
  final all = [
    ...(l['trash'] is List ? l['trash'] as List : const []),
    for (final r in gone) <String, dynamic>{...r, '_at': DateTime.now().millisecondsSinceEpoch},
  ];
  l['trash'] = all.length > 300 ? all.sublist(all.length - 300) : all;
}

/// cnAddProduct: the new product's lines, or the line it already has.
({Json row, bool added}) countAdd(Json l, Map p, String gid, int now) {
  final rows = countRows(l), pid = intOf(p['id']);
  final have = rows.where((r) => intOf(r['pid']) == pid).toList();
  if (have.isNotEmpty) return (row: have.firstWhere((r) => r['unit'] == 'pack', orElse: () => have.first), added: false);
  final mine = [
    for (final u in countUnits(p)) <String, dynamic>{'id': countId(), 'gid': gid, 'pid': pid, 'unit': u, 'cnt': '', 'price': _defPrice(p, u), 'ts': now, 'nm': p['name']},
  ];
  l['rows'] = [...rows, ...mine];
  return (row: mine.first, added: true);
}

Json? countRow(Json l, String id) => countRows(l).where((r) => r['id'] == id).firstOrNull;

/// cnSetCnt: typed by hand, so it no longer follows the stock until they agree.
void countSetCount(Json l, String id, String v) {
  final r = countRow(l, id);
  if (r == null) return;
  r['ov'] = 1;
  r['cnt'] = v.trim().isEmpty ? '' : '${countInt(v)}';
}

/// cnSetPrice.
void countSetPrice(Json l, String id, String v) {
  final r = countRow(l, id);
  if (r == null) return;
  r['pe'] = true;
  r['price'] = v.trim().isEmpty ? '' : '${countNum(v)}';
}

/// cnDelRow: both lines of a product go, and are kept in the list's trash.
void countRemove(Json l, int pid) {
  final rows = countRows(l);
  _trash(l, [for (final r in rows) if (intOf(r['pid']) == pid) r]);
  l['rows'] = [for (final r in rows) if (intOf(r['pid']) != pid) r];
}

/// cnRestoreRows: the deleted products that are not back in the list, the last
/// deleted first.
List<({int pid, String name})> countDeleted(Json l) {
  final units = {for (final r in countRows(l)) '${r['pid']}|${r['unit']}'};
  final at = <int, num>{}, names = <int, String>{};
  for (final x in l['trash'] is List ? l['trash'] as List : const []) {
    final r = x as Map, pid = intOf(r['pid']);
    if (units.contains('$pid|${r['unit']}')) continue;
    at[pid] = max(at[pid] ?? 0, countNum(r['_at']));
    names[pid] = str(r['nm']);
  }
  return [for (final pid in at.keys.toList()..sort((a, b) => at[b]!.compareTo(at[a]!))) (pid: pid, name: names[pid]!)];
}

/// The chosen products go back where they were.
void countRestore(Json l, Set<int> pids) {
  final rows = countRows(l);
  final units = {for (final r in rows) '${r['pid']}|${r['unit']}'};
  final trash = [for (final x in l['trash'] is List ? l['trash'] as List : const []) (x as Map).cast<String, dynamic>()];
  for (final r in trash) {
    if (!pids.contains(intOf(r['pid'])) || !units.add('${r['pid']}|${r['unit']}')) continue;
    rows.add({...r}..remove('_at'));
  }
  l['rows'] = rows;
  l['trash'] = [for (final r in trash) if (!pids.contains(intOf(r['pid']))) r];
}

/// cnRepoint: [from] was merged into [to]; one line per unit stays, with the
/// count when one of the two had it. False: the list never named it.
bool countRepoint(Json l, int from, int to) {
  final rows = countRows(l);
  if (!rows.any((r) => intOf(r['pid']) == from)) return false;
  for (final r in rows) {
    if (intOf(r['pid']) == from) r['pid'] = to;
  }
  final seen = <Object?, Json>{}, gone = <Object?>[];
  rows.removeWhere((r) {
    if (intOf(r['pid']) != to) return false;
    final was = seen[r['unit']];
    if (was == null) {
      seen[r['unit']] = r;
      return false;
    }
    if (str(was['cnt']).isEmpty && str(r['cnt']).isNotEmpty) {
      was['cnt'] = r['cnt'];
      if (str(r['price']).isNotEmpty) was['price'] = r['price'];
    }
    gone.add(r['id']);
    return true;
  });
  l['rows'] = rows;
  // so merging with an older copy does not bring these lines back
  if (gone.isNotEmpty) l['gone'] = [...(l['gone'] is List ? l['gone'] as List : const []), ...gone];
  return true;
}

String countAddGroup(Json l, String name) {
  final id = countId();
  l['groups'] = [...countGroups(l), <String, dynamic>{'id': id, 'name': name.trim()}];
  return id;
}

void countRenameGroup(Json l, String id, String name) {
  l['groups'] = [for (final g in countGroups(l)) g['id'] == id ? <String, dynamic>{...g, 'name': name.trim()} : g];
}

/// cnGroupDel: its lines stay, with no group.
void countDeleteGroup(Json l, String id) {
  l['groups'] = [for (final g in countGroups(l)) if (g['id'] != id) g];
  final rows = countRows(l);
  for (final r in rows) {
    if (r['gid'] == id) r['gid'] = '';
  }
  l['rows'] = rows;
}

/// cnMovePick.
void countMove(Json l, Set<int> pids, String gid) {
  final rows = countRows(l);
  for (final r in rows) {
    if (pids.contains(intOf(r['pid']))) r['gid'] = gid;
  }
  l['rows'] = rows;
}

/// cnMoveApply: the product's place inside its group, from 0. The lines' times
/// are what orders them, so the times are dealt out again.
bool countReorder(Json l, int pid, int to) {
  final rows = countRows(l);
  final mine = rows.where((r) => intOf(r['pid']) == pid).firstOrNull;
  if (mine == null) return false;
  final order = <int>[];
  for (final r in rows) {
    if (r['gid'] == mine['gid'] && !order.contains(intOf(r['pid']))) order.add(intOf(r['pid']));
  }
  final i = order.indexOf(pid);
  to = to.clamp(0, order.length - 1);
  if (i == to) return false;
  final times = [for (final id in order) rows.where((r) => intOf(r['pid']) == id).map((r) => countNum(r['ts'])).reduce(min)]..sort();
  for (var k = 1; k < times.length; k++) {
    if (times[k] <= times[k - 1]) times[k] = times[k - 1] + 0.001;
  }
  order.removeAt(i);
  order.insert(to, pid);
  for (var k = 0; k < order.length; k++) {
    for (final r in rows) {
      if (intOf(r['pid']) == order[k]) r['ts'] = times[k];
    }
  }
  l['rows'] = [for (final id in order) ...rows.where((r) => intOf(r['pid']) == id), ...rows.where((r) => !order.contains(intOf(r['pid'])))];
  return true;
}

/// cnMergeList: the same list changed on two devices. The newer is the base and
/// gets the other's lines it lacks and has not deleted.
Json countMerge(Json mine, Json theirs) {
  final newer = str(theirs['upd']).compareTo(str(mine['upd'])) > 0;
  final base = newer ? theirs : mine, other = newer ? mine : theirs;
  final rows = countRows(base);
  final have = {for (final r in rows) r['id']};
  final trash = {for (final r in base['trash'] is List ? base['trash'] as List : const []) (r as Map)['id']};
  final units = {for (final r in rows) '${r['pid']}|${r['unit']}'};
  final gone = {...(mine['gone'] is List ? mine['gone'] as List : const []), ...(theirs['gone'] is List ? theirs['gone'] as List : const [])};
  final add = [for (final r in countRows(other)) if (!have.contains(r['id']) && !trash.contains(r['id']) && !gone.contains(r['id']) && !units.contains('${r['pid']}|${r['unit']}')) r];
  return {...base, if (add.isNotEmpty) 'rows': [...rows, ...add]};
}
