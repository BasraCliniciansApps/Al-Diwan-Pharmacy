// What «المطلوبة» keeps on this phone and reads from the catalogue; the needs
// list reads the same to count the requests as demand.
import 'dart:convert';

import '../core/js.dart';
import '../core/missed.dart';
import '../core/wanted.dart';
import 'app_state.dart';

/// fmIdx: the catalogue's names to their ids.
Map<String, int> catalogueNames(AppState s) {
  final m = <String, int>{};
  for (final p in s.products) {
    if (truthy(p['arch'])) continue;
    for (final n in [s.forms.dispName(p), str(p['name'])]) {
      final k = missedNorm(n);
      if (k.isNotEmpty) m.putIfAbsent(k, () => intOf(p['id']));
    }
  }
  return m;
}

Future<Map<String, WantedAlias>> readAliases(AppState s) async {
  try {
    final v = jsonDecode(await s.pref('missedAlias') ?? '{}') as Map;
    return {
      for (final e in v.entries) '${e.key}': (pid: intOf((e.value as Map)['pid']) == 0 ? null : intOf((e.value as Map)['pid']), name: (e.value as Map)['name'] as String?)
    };
  } catch (_) {
    return {};
  }
}

Future<void> saveAliases(AppState s, Map<String, WantedAlias> a) =>
    s.setPref('missedAlias', jsonEncode({for (final e in a.entries) e.key: {'pid': e.value.pid, 'name': e.value.name}}));

/// spoMissCounts.
Future<Map<int, int>> askedCounts(AppState s) async => wantedCounts(s.wanted.records, s.today, catalogueNames(s), await readAliases(s));
