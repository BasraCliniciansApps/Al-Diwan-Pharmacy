// Port of data.js / formsmgr.js: names, pack line, dosage form badge.
import 'forms.g.dart';
import 'js.dart';
import 'stock.dart';

export 'forms.g.dart' show FormDef;

String fixMetaOrder(Object? metaValue) {
  if (!truthy(metaValue)) return '';
  var s = jsStr(metaValue);
  s = s.replaceFirstMapped(
      RegExp(r'^(Tablets|Capsules|Capsule|Drops|Syrup|ml|g)\s*\|\s*([A-Za-z\s]+)\s+(\d+)$', caseSensitive: false),
      (m) => '${m[3]} ${m[1]} | ${m[2]}');
  s = s.replaceFirstMapped(
      RegExp(r'^(Syrup|Drops|Solution|Cream|Gel|Ointment)\s*\|\s*(\d+\s*(?:ml|g))$', caseSensitive: false),
      (m) => '${m[2]} | ${m[1]}');
  return s;
}

class _Form {
  _Form(this.id, this.txt, this.cls, this.group, this.re, {this.custom = false, this.other = false});
  final String id;
  String txt;
  String cls;
  String group;
  final RegExp? re;
  final bool custom;
  final bool other;
}

/// The form list after applying the user's `formCfg` (added, renamed, moved).
class Forms {
  Forms([Object? formCfg]) {
    final cfg = formCfg is Map ? formCfg : const {};
    _hidden = cfg['hid'] is List ? {for (final x in cfg['hid'] as List) jsStr(x)} : const {};
    final list = [
      for (final f in builtinForms)
        _Form(f.id, f.txt, f.cls, f.group, f.pattern == null ? null : RegExp(f.pattern!, caseSensitive: !f.ignoreCase)),
    ];
    final added = cfg['added'] is List ? (cfg['added'] as List).whereType<Map>().toList() : const <Map>[];
    for (final a in added) {
      final id = jsStr(a['id']);
      if (list.any((f) => f.id == id)) continue;
      final i = list.indexWhere((f) => f.id == 'other');
      list.insert(i < 0 ? list.length : i,
          _Form(id, str(a['txt']), 'badge-other', str(a['g']), null, custom: true, other: truthy(a['oth'])));
    }
    final ren = cfg['ren'] is Map ? cfg['ren'] as Map : const {};
    final mov = cfg['mov'] is Map ? cfg['mov'] as Map : const {};
    for (final f in list) {
      if (f.custom) {
        final a = added.where((x) => jsStr(x['id']) == f.id).firstOrNull;
        if (a != null) {
          f.txt = str(a['txt']);
          f.group = str(a['g']);
        }
        f.cls = groupClasses[f.group] ?? 'badge-other';
      } else {
        final g0 = f.group;
        if (truthy(ren[f.id])) f.txt = jsStr(ren[f.id]);
        if (mov.containsKey(f.id)) f.group = str(mov[f.id]);
        if (f.group != g0) f.cls = groupClasses[f.group] ?? 'badge-other';
      }
    }
    _list = list;
  }

  late final List<_Form> _list;
  late final Set<String> _hidden;

  /// The forms a new item may take, (value, label), as the web's list
  /// (data.js fillFormSelect) without «Other», which creates a new form.
  List<(String, String)> choices() {
    final hidden = _hidden;
    return [
      for (final f in _list)
        if (f.id != 'other' && !hidden.contains(f.id)) (f.id, f.txt)
    ];
  }

  /// What is stored for a chosen value (data.js formSelRead).
  ({String form, String other}) read(String value) {
    final f = _list.where((x) => x.id == value).firstOrNull;
    return f != null && f.other ? (form: 'other', other: f.txt) : (form: value, other: '');
  }

  /// {txt, cls}
  ({String txt, String cls}) badge(Map item) {
    if (item['form'] == 'none') return (txt: '', cls: '');
    if (item['form'] == 'other' && truthy(item['formOther'])) {
      final k = jsStr(item['formOther']).trim().toLowerCase();
      final cf = _list.where((x) => x.custom && x.other && x.txt.trim().toLowerCase() == k).firstOrNull;
      return (txt: jsStr(item['formOther']), cls: cf?.cls ?? 'badge-other');
    }
    if (truthy(item['form'])) {
      final f = _list.where((x) => x.id == item['form']).firstOrNull;
      if (f != null) return (txt: f.txt, cls: f.cls);
    }
    final s = '${tpl(item, 'name')} ${tpl(item, 'meta')}'.toLowerCase();
    final f = _list.where((x) => x.re != null && x.re!.hasMatch(s)).firstOrNull;
    return f != null ? (txt: f.txt, cls: f.cls) : (txt: 'كريم (Cream)', cls: 'badge-cream');
  }

  String dispForm(Map p) {
    if (!truthy(p['form'])) return '';
    if (p['form'] == 'other') return str(p['formOther']).trim();
    final f = _list.where((x) => x.id == p['form']).firstOrNull;
    return f != null ? f.txt.replaceFirst(RegExp(r'\s*\(.*$'), '').trim() : '';
  }

  String packLine(Map p) {
    final m = fixMetaOrder(p['meta']).trim();
    final f = dispForm(p);
    if (f.isEmpty || m.contains('|') || m.toLowerCase().contains(f.toLowerCase())) return m;
    return m.isNotEmpty ? '$m | $f' : f;
  }

  /// dispParts: the name, the pack size and form, the maker.
  ({String name, List<String> mid, String brand}) dispParts(Map p, {bool part = false}) {
    final asPart = part && hasRetail(p);
    return (name: str(p['name']).trim(), mid: [asPart ? subSizeOf(p) : fixMetaOrder(p['meta']).trim(), dispForm(p)].where((s) => s.isNotEmpty).toList(), brand: str(p['brand']).trim());
  }

  String dispName(Map p, {bool part = false}) {
    final d = dispParts(p, part: part);
    return [d.name, d.mid.join(' '), d.brand].where((s) => s.isNotEmpty).join(' | ');
  }
}

List<String> extrasOf(Object? v) => v is List ? [for (final x in v) if (x is String && x.isNotEmpty) x] : [];

List<String> deptsOf(Map p) => [truthy(p['department']) ? jsStr(p['department']) : 'قسم الجلدية', ...extrasOf(p['extraDepartments'])];

List<String> catsOf(Map p) => [if (truthy(p['category'])) jsStr(p['category']), ...extrasOf(p['extraCategories'])];
