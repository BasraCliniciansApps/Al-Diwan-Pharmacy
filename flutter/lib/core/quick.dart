// «الإدخال السريع» (quick.js, taxonomy.js taxSuggest): what can be read off a
// product's name. The rules the manager typed on the web stay on that device.
import 'dart:convert';

import 'forms.g.dart';
import 'js.dart';
import 'tax.g.dart';

typedef _Rule = (RegExp, String, String);

final Map<String, dynamic> _tax = (jsonDecode(taxJson) as Map).cast<String, dynamic>();
final Map<String, List<String>> _seed = {for (final e in (_tax['seed'] as Map).entries) e.key as String: [for (final x in e.value as List) x as String]};
final List<String> _depts = _seed.keys.toList();
List<_Rule> _rules(String k) => [for (final x in _tax[k] as List) (RegExp(x[0] as String, caseSensitive: !(x[1] as bool)), x[2] as String, x[3] as String)];
final _kw = _rules('kw'), _formHints = _rules('form'), _ing = _rules('ing');
final Map<String, (int, int)> _map = {for (final e in (_tax['map'] as Map).entries) e.key as String: ((e.value as List)[0] as int, (e.value as List)[1] as int)};
final Set<String> _generic = {for (final x in _tax['generic'] as List) x as String};

/// qkDetectForm: the first form whose words are in [text].
FormDef? detectForm(String text) {
  final t = text.toLowerCase();
  for (final f in builtinForms) {
    if (f.pattern != null && RegExp(f.pattern!, caseSensitive: !f.ignoreCase).hasMatch(t)) return f;
  }
  return null;
}

String taxKey(String name) => name.toLowerCase().split(RegExp(r'\s\d|\s*\(|\s[x×]\s*\d'))[0].trim();

List<String> _keys(String name) {
  final k = taxKey(name), b = k.replaceFirst(RegExp(r'\s+(cream|ointment|tablets?|capsules?|syrup|gel|solution|drops|shampoo|lotion|spray|ampoule|vial|suspension)$'), '');
  return b != k ? [k, b] : [k];
}

(int, int)? _hit(List<_Rule> rules, String text) {
  for (final (re, d, c) in rules) {
    if (!re.hasMatch(text)) continue;
    final di = _depts.indexOf(d), si = di < 0 ? -1 : _seed[d]!.indexOf(c);
    if (si >= 0) return (di + 1, si + 1);
  }
  return null;
}

Map<String, List<(int, int)>>? _first;

(int, int)? _suggest(String name, String active, String category) {
  final txt = active.trim().isNotEmpty ? '$name ${active.trim()}' : name;
  final kw = _hit(_kw, txt);
  if (kw != null) return kw;
  for (final k in _keys(name)) {
    if (_map[k] != null) return _map[k];
  }
  final f = _hit(_formHints, txt) ?? (txt.trim().isEmpty ? null : _hit(_ing, txt));
  if (f != null) return f;
  final h = (_tax['legacy'] as Map)[category];
  if (h is List) return (h[0] as int, h[1] as int);
  if (_first == null) {
    final m = _first = {};
    for (final e in _map.entries) {
      final w = e.key.split(RegExp(r'[\s-]'))[0];
      if (w.length >= 4) m.putIfAbsent(w, () => []).add(e.value);
    }
  }
  // the same first word, always shelved the same way
  final w = taxKey(name).split(RegExp(r'[\s-]'))[0];
  final all = w.length >= 4 && !_generic.contains(w) ? _first![w] : null;
  return all != null && all.every((x) => x == all.first) ? all.first : null;
}

/// taxSuggest: the department and category a name belongs under.
({String department, String category})? suggestShelf(String name, {String active = '', String category = ''}) {
  final r = _suggest(name, active, category);
  if (r == null) return null;
  var d = _depts[r.$1 - 1];
  final c = _seed[d]!.elementAtOrNull(r.$2 - 1) ?? '';
  final moved = (_tax['moves'] as Map)[c]; // a category that changed departments
  if (moved is List && moved[0] == d && (_seed[moved[1]]?.contains(c) ?? false)) d = str(moved[1]);
  return (department: d, category: c);
}

/// An item of the same name that already has its maker or active ingredient.
Json? sameName(String name, Iterable<Json> products) {
  final k = taxKey(name);
  if (k.length < 3) return null;
  return products.where((p) => taxKey(str(p['name'])) == k && (str(p['activeIngredient']).isNotEmpty || str(p['brand']).isNotEmpty)).firstOrNull;
}

/// qkCfg: this phone's switches, all on to start with.
Map<String, bool> quickConfig(String? saved) {
  final out = {'form': true, 'dept': true, 'like': true, 'prrev': true};
  try {
    for (final e in (jsonDecode(saved ?? '{}') as Map).entries) {
      if (out.containsKey(e.key)) out['${e.key}'] = e.value == true;
    }
  } catch (_) {}
  return out;
}
