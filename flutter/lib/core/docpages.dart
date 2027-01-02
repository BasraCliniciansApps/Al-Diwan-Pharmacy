// «صفحات الأطباء» (docpages.js buildDoc, docpage.js docSnap): the public page of
// one doctor, built from a strict list of fields. No cost, batch, date or
// barcode ever goes into it.
import 'dart:math';

import 'display.dart';
import 'js.dart';
import 'stock.dart';

const docAlphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
const docTokenLength = 12;
const docMaxBytes = 800 * 1024;
const docItemKeys = ['n', 'a', 'i', 'b', 'f', 'dn', 'cn', 'k', 's', 't', 'nt', 'ad', 'al', 'p', 'pp', 'pt', 'q', 'sb'];
const _imgRoot = 'https://raw.githubusercontent.com/BasraCliniciansApps/Al-Diwan-Pharmacy/main/';
const _states = ['ok', 'noph', 'nosup', 'back'];

String newDocToken([Random? random]) {
  final r = random ?? Random.secure();
  return [for (var i = 0; i < docTokenLength; i++) docAlphabet[r.nextInt(docAlphabet.length)]].join();
}

bool validDocToken(String t) => t.length == docTokenLength && t.split('').every(docAlphabet.contains);

String _cut(Object? v, int max) {
  final s = v == null ? '' : jsStr(v);
  return s.length > max ? s.substring(0, max) : s;
}

num? _number(Object? v) {
  final n = v is num ? v : num.tryParse('${v ?? ''}'.trim());
  return n != null && n.isFinite ? n : null;
}

int cleanDocDays(Object? d) {
  final n = (_number(d) ?? 0).round();
  return n >= 1 && n <= 60 ? n : 7;
}

/// docSnap: the item as the doctor may see it. [k] null: not counted yet.
Map<String, dynamic> docSnap(Json p, Forms forms, {required bool setupMode}) {
  final img = str(p['img']).trim(), brand = str(p['brand']).trim();
  return {
    'n': str(p['name']),
    'a': str(p['activeIngredient']),
    'p': _number(p['price']) ?? 0,
    if (img.isNotEmpty && !img.startsWith('data:')) 'i': img.replaceFirst(_imgRoot, ''),
    if (brand.isNotEmpty && brand.toUpperCase() != 'GENERIC') 'b': brand,
    if (truthy(p['form'])) 'f': forms.badge(p).txt,
    'dn': deptsOf(p).where((x) => x.isNotEmpty).toList(),
    'cn': catsOf(p),
    'k': setupMode && p['counted'] != true ? null : (isInStock(p) ? 1 : 0),
  };
}

Map<String, dynamic> _tx(Map<String, Map<String, dynamic>> items, Map<String, List<String>> deptSubs) {
  final dIdx = <String, int>{}, cIdx = <String, int>{};
  final d = <String>[], c = <Map<String, dynamic>>[];
  for (final it in items.values) {
    for (final n in (it['dn'] as List).cast<String>()) {
      dIdx.putIfAbsent(n, () {
        d.add(n);
        return d.length - 1;
      });
    }
  }
  for (final it in items.values) {
    final dn = (it['dn'] as List).cast<String>(), first = dn.isEmpty ? -1 : dIdx[dn.first]!;
    for (final n in (it['cn'] as List).cast<String>()) {
      final i = cIdx.putIfAbsent(n, () {
        c.add({'n': n, 'd': -1});
        return c.length - 1;
      });
      if ((c[i]['d'] as int) < 0) {
        final own = deptSubs.keys.where((k) => deptSubs[k]!.contains(n)).firstOrNull;
        c[i]['d'] = (own != null ? dIdx[own] : null) ?? first;
      }
    }
  }
  return {'d': d, 'c': c};
}

/// buildDoc. [meta] is what the page already says of each item (note, «عاد بعد
/// انقطاع», alert, price change); [av] the reason of an item that is out and
/// the substitutes chosen by hand.
Map<String, dynamic> buildDocPage(
  Iterable<String> ids, {
  required Map<String, Json> products,
  required Forms forms,
  required bool setupMode,
  required String name,
  bool prices = false,
  bool qty = false,
  Object? days = 7,
  bool off = false,
  bool auto = true,
  Map<String, Json> meta = const {},
  Map<String, Json> av = const {},
  Map<String, List<String>> deptSubs = const {},
  required int now,
}) {
  final keep = cleanDocDays(days);
  final out = <String, Map<String, dynamic>>{};
  for (final id in {...ids}) {
    final p = products[id];
    if (id.isEmpty || p == null) continue;
    final sn = docSnap(p, forms, setupMode: setupMode), gi = meta[id] ?? const <String, dynamic>{};
    final it = <String, dynamic>{'n': _cut(sn['n'], 200), 'a': _cut(sn['a'], 200)};
    if (sn['i'] != null) it['i'] = _cut(sn['i'], 300);
    if (sn['b'] != null) it['b'] = _cut(sn['b'], 120);
    if (sn['f'] != null && str(sn['f']).isNotEmpty) it['f'] = _cut(sn['f'], 60);
    it['dn'] = [for (final x in sn['dn'] as List) _cut(x, 80)];
    it['cn'] = [for (final x in sn['cn'] as List) if (str(x).isNotEmpty) _cut(x, 80)];
    final k = sn['k'] as int?;
    it['k'] = k;
    final t = _number(gi['t']) ?? 0;
    if (gi['s'] == 'back' && k != 0 && now - t <= keep * 864e5) {
      it['s'] = 'back';
      it['t'] = t;
    }
    if (k == 0 && av[id]?['m'] == 1) it['s'] = 'nosup';
    final note = _cut(gi['nt'], 80).trim();
    if (note.isNotEmpty) it['nt'] = note;
    final ad = _number(gi['ad']);
    if (ad != null && ad > 0) it['ad'] = ad;
    final al = gi['al'];
    if (al is Map && _states.contains(al['s']) && _number(al['t']) != null) it['al'] = {'s': al['s'], 't': _number(al['t'])};
    if (prices) {
      it['p'] = sn['p'];
      final pp = _number(gi['pp']), pt = _number(gi['pt']);
      if (pp != null && pt != null && pp > 0 && pt > 0) {
        it['pp'] = pp;
        it['pt'] = pt;
      }
    }
    if (qty && k != null) {
      final q = max(0, floatOf(p['qty']).floor());
      if (!(q == 0 && k == 1)) it['q'] = q;
    }
    out[id] = it;
  }
  for (final id in out.keys.toList()) {
    if (out[id]!['k'] != 0) continue;
    final so = av[id]?['so'], group = products[id]!['subGid'];
    final from = so is List
        ? [for (final x in so) '$x']
        : truthy(group)
            ? [for (final e in products.entries) if (e.value['subGid'] == group && e.key != id && !truthy(e.value['arch'])) e.key]
            : const <String>[];
    final sb = from.where((c) => c != id && out[c]?['k'] == 1).take(3).toList();
    if (sb.isNotEmpty) out[id]!['sb'] = sb;
  }
  return {
    'v': 1,
    'name': _cut(name, 60).trim(),
    'cfg': {'prices': prices, 'qty': qty, 'days': keep, 'auto': auto},
    'items': out,
    'tx': _tx(out, deptSubs),
    'upd': now,
    'qupd': qty ? now : 0,
    if (off) 'off': true,
  };
}

/// The same text for the same content, whatever the order of the keys.
String docCanon(Object? v) {
  if (v is Map) {
    final keys = [for (final k in v.keys) '$k']..sort();
    return '{${[for (final k in keys) '"$k":${docCanon(v[k])}'].join(',')}}';
  }
  if (v is List) return '[${v.map(docCanon).join(',')}]';
  if (v is String) return '"${v.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
  if (v is num && v == v.roundToDouble()) return '${v.toInt()}';
  return '$v';
}

/// What of a page is worth publishing again: everything but its times.
String docSignature(Map<String, dynamic> doc) => docCanon({for (final e in doc.entries) if (e.key != 'upd' && e.key != 'qupd') e.key: e.value});

/// dpMsg: the message sent with a page's link.
const docShareTemplate = 'السلام عليكم د. {الطبيب}،\nهذه صفحتك الخاصة في صيدلية الديوان لمتابعة توفر الأدوية.\n{الرابط}';
String docShareText(String template, String name, String link) {
  final t = template.trim().isEmpty ? docShareTemplate : template;
  final who = name.replaceFirst(RegExp(r'^\s*(?:د\.\s*|(?:د|دكتور|الدكتور)\s+)'), '').trim();
  final body = t.split('{الطبيب}').join(who).split('{الرابط}').join(link);
  return t.contains('{الرابط}') ? body : '${body.trimRight()}\n$link';
}
