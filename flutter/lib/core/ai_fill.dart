// «تعبئة سريعة» (web data.js buildAiPrompt, parseAiJson, normalizeAiResult):
// what is asked of the model and what is taken from its answer. No network.
import 'dart:convert';

import 'display.dart';
import 'imp_core.dart';
import 'js.dart';

/// The words sent with the photo, or with a typed name alone.
String aiPrompt({required Map<String, List<String>> departments, required List<(String, String)> forms, required List<Json> products, String? typedName, String packText = ''}) {
  final brands = {for (final p in products) str(p['brand']).trim()}.where((b) => b.isNotEmpty && b != 'GENERIC').take(120).join(', ');
  final intro = typedName != null
      ? '''
You are assisting a pharmacist in Iraq who is adding one product to a pharmacy / dermatology catalogue.
There is NO photo. The pharmacist typed only this product name (it may include a strength or form): "${_cut(typedName.replaceAll(RegExp(r'["\\]'), ' '), 120)}".
Identify the product from your general pharmaceutical knowledge and fill the data. Because nothing is read from a package:
- strength: copy it ONLY if the pharmacist typed it; otherwise return "" (many products exist in several strengths).
- pack_size and expiry: always "".
- brand_company, dosage_form and active ingredients: fill them only if you are confident this is a real, known product; otherwise "".
- If you do not recognise the name, return empty strings, an empty array and confidence "low". Never invent a product.
'''
      : '''
You are assisting a pharmacist in Iraq who is adding one product to a pharmacy / dermatology catalogue.
Look at the photo of the product package (box, tube, bottle, blister or vial) and extract the data.
''';
  return '''$intro
STRICT RULES
- "printed" fields must contain ONLY what is actually readable on the package. If you cannot read it clearly, return an empty string. Never guess a strength, a number or a date.
- Strength digits are safety-critical (5 mg vs 50 mg): copy them exactly as printed, with the unit.
- "suggested" fields come from your general pharmaceutical knowledge of this product. If you are not confident, return an empty string (or an empty array).
- Never invent prices, quantities or batch numbers.
- Expiry: return YYYY-MM only if an expiry date (EXP / Exp / use before) is clearly printed, otherwise "". Ignore manufacturing dates (MFG).

Return ONE JSON object with exactly these keys:
{
  "printed": { "brand_company": "", "trade_name": "", "strength": "", "dosage_form": "", "pack_size": "", "expiry": "", "active_ingredient": "" },
  "suggested": { "active_ingredient": "", "details_ar": "", "keywords": [], "form_id": "", "department": "", "category": "" },
  "confidence": "high | medium | low",
  "notes": ""
}

Field definitions:
- brand_company: the manufacturer / company name printed on the pack (e.g. ISISPHARMA). If it matches one of these existing companies, use that exact spelling: ${brands.isEmpty ? '(none yet)' : brands}.
- trade_name: the product brand name only, without strength (e.g. "Differin").
- strength: e.g. "0.1%", "500 mg", "500 mg/65 mg".
- dosage_form: one English word or phrase: Tablets, Capsules, Cream, Gel, Ointment, Syrup, Drops, Solution, Lotion, Shampoo, Serum, Spray, Foam, Wash, Injection ...
- pack_size: e.g. "30 g", "60 ml", "24 Tablets".
- printed.active_ingredient: active ingredient(s) in English ONLY if printed on the pack (use " + " between several).
- suggested.active_ingredient: active ingredient(s) in English if you know them (use " + " between several).
- suggested.details_ar: two or three sentences in Arabic: what the product is, what it is used for and who it suits. No dosing advice.
- suggested.keywords: up to 8 short search words in Arabic and English (e.g. "حب الشباب", "acne").
- suggested.form_id: exactly one id from this list of dosage forms (id = Arabic name), or "": ${[for (final f in forms) '${f.$1} = ${f.$2}'].join(' | ')}
- suggested.department and suggested.category: one department and one of ITS categories, copied exactly, or "": ${[for (final d in departments.entries) '${d.key}: [${d.value.join(' | ')}]'].join(' ; ')}
- confidence: how sure you are about the printed fields.
- notes: a short note about anything unreadable or uncertain.${packText.trim().isEmpty ? '' : '\n\nText read from this photo by on-device OCR (it may contain errors, the photo decides; check digits against it):\n${_cut(packText.trim(), 1500)}'}''';
}

String _cut(String s, int n) => s.length > n ? s.substring(0, n) : s;

/// The object in the model's answer; FormatException when there is none.
Map parseAiJson(String text) {
  final t = text.trim().replaceFirst(RegExp(r'^```(?:json)?', caseSensitive: false), '').replaceFirst(RegExp(r'```\s*$'), '').trim();
  for (final s in [t, if (t.contains('{') && t.lastIndexOf('}') > t.indexOf('{')) t.substring(t.indexOf('{'), t.lastIndexOf('}') + 1)]) {
    try {
      final v = jsonDecode(s);
      if (v is Map) return v;
    } on FormatException {
      // the next form of it
    }
  }
  throw const FormatException('لم يُرجع النموذج نتيجة مفهومة. جرّب مرة أخرى.');
}

String _clean(Object? v, int max) {
  if (v is! String && v is! num) return '';
  return _cut('$v'.replaceAll(RegExp('[\u0000-\u001f]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim(), max);
}

String _expiry(Object? v) {
  final s = _clean(v, 30);
  var y = 0, mo = 0;
  final a = RegExp(r'^(\d{4})\s*[-/.]\s*(\d{1,2})').firstMatch(s);
  if (a != null) {
    y = int.parse(a[1]!);
    mo = int.parse(a[2]!);
  } else {
    final b = RegExp(r'(\d{1,2})\s*[/\-. ]\s*(\d{4}|\d{2})\b').firstMatch(s);
    if (b != null) {
      mo = int.parse(b[1]!);
      y = int.parse(b[2]!);
      if (y < 100) y += 2000;
    }
  }
  if (mo < 1 || mo > 12 || y < 2020 || y > 2050) return '';
  return '$y-${'$mo'.padLeft(2, '0')}';
}

class AiResult {
  const AiResult({this.brand = '', this.tradeName = '', this.strength = '', this.meta = '', this.expiry = '', this.active = '', this.activeFromPack = false, this.details = '', this.keywords = const [], this.category = '', this.form = '', this.formName = '', this.department = '', this.confidence = '', this.notes = ''});
  final String brand, tradeName, strength, meta, expiry, active, details, category, form, formName, department, confidence, notes;
  final bool activeFromPack;
  final List<String> keywords;

  /// A strength alone is no name.
  String get name => tradeName.isEmpty ? '' : [tradeName, strength].where((x) => x.isNotEmpty).join(' ');
}

/// [byName]: nothing was read from a package, so no date, no pack size, and a
/// strength only if one was typed.
AiResult normalizeAi(Map raw, {required Map<String, List<String>> departments, required List<(String, String)> forms, required List<Json> products, String? typedName}) {
  final p = raw['printed'] is Map ? raw['printed'] as Map : raw;
  final s = raw['suggested'] is Map ? raw['suggested'] as Map : raw;
  final byName = typedName != null;
  var form = _clean(p['dosage_form'], 40);
  if (form.isNotEmpty) form = form[0].toUpperCase() + form.substring(1);
  final pack = byName ? '' : _clean(p['pack_size'], 40);
  final meta = byName ? form : (pack.isNotEmpty && form.isNotEmpty && pack.toLowerCase().contains(form.toLowerCase()) ? pack : [pack, form].where((x) => x.isNotEmpty).join(' | '));
  var brand = _clean(p['brand_company'], 60);
  if (brand.isNotEmpty) {
    brand = products.map((x) => str(x['brand']).trim()).where((x) => x.isNotEmpty && x.toLowerCase() == brand.toLowerCase()).firstOrNull ?? brand;
  }
  bool same(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();
  final formId = _clean(s['form_id'], 40);
  final form_ = forms.where((f) => same(f.$1, formId) || same(f.$2, formId)).firstOrNull;
  var department = departments.keys.where((d) => same(d, _clean(s['department'], 80))).firstOrNull ?? '';
  final wanted = _clean(s['category'], 80);
  // a category with no department (or another's) brings its own
  if (wanted.isNotEmpty && !(departments[department] ?? const []).any((c) => same(c, wanted))) {
    final home = departments.entries.where((d) => d.value.any((c) => same(c, wanted))).firstOrNull;
    if (home != null) department = home.key;
  }
  final category = (departments[department] ?? const <String>[]).where((c) => same(c, wanted)).firstOrNull ?? '';
  final printed = _clean(p['active_ingredient'], 120);
  final keywords = <String>[];
  for (final k in s['keywords'] is List ? s['keywords'] as List : const []) {
    final w = _clean(k, 30);
    if (w.isNotEmpty && !keywords.contains(w) && keywords.length < 8) keywords.add(w);
  }
  final conf = _clean(raw['confidence'], 12).toLowerCase();
  return AiResult(
      brand: brand,
      tradeName: _clean(p['trade_name'], 80),
      strength: byName && !RegExp(r'\d').hasMatch(typedName) ? '' : _clean(p['strength'], 60),
      meta: fixMetaOrder(meta),
      expiry: byName ? '' : _expiry(p['expiry']),
      active: printed.isNotEmpty ? printed : _clean(s['active_ingredient'], 120),
      activeFromPack: printed.isNotEmpty,
      details: _clean(s['details_ar'], 400),
      keywords: keywords,
      category: category,
      form: form_?.$1 ?? '',
      formName: form_?.$2 ?? '',
      department: department,
      confidence: const ['high', 'medium', 'low'].contains(conf) ? conf : '',
      notes: _clean(raw['notes'], 200));
}

/// Without OpenAI: only what the phone itself read from the package. A date
/// counts only beside «EXP»; the trade name is not guessed.
AiResult fromPackText(String text, {required List<Json> products, required String why}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  var expiry = '';
  final e = RegExp(r'(?:\bEXP(?:IRY)?\b|\bUse (?:before|by)\b)[^0-9]{0,12}((?:\d{1,4}\s*[/\-.]\s*){1,2}\d{1,4})', caseSensitive: false).firstMatch(flat);
  if (e != null) {
    var parts = e[1]!.split(RegExp(r'[/\-.]')).map((x) => x.trim()).toList();
    // day/month/year: the day is left out
    if (parts.length == 3) parts = parts[0].length == 4 ? parts.sublist(0, 2) : parts.sublist(1);
    expiry = _expiry(parts.join('/'));
  }
  final strength = RegExp(r'\b\d+(?:[.,]\d+)?\s?(?:%|mg\b|mcg\b|µg\b|IU\b)(?:\s?/\s?\d*(?:[.,]\d+)?\s?(?:ml|mg|g)\b)?', caseSensitive: false).firstMatch(flat)?[0] ?? '';
  final pack = RegExp(r'\b\d+\s?(?:ml|g|tablets?|capsules?|tabs|caps|sachets?|ampoules?)\b', caseSensitive: false).firstMatch(flat)?[0] ?? '';
  final low = flat.toLowerCase();
  final brand = products.map((p) => str(p['brand']).trim()).where((b) => b.length > 2 && b != 'GENERIC' && low.contains(b.toLowerCase())).firstOrNull ?? '';
  return AiResult(brand: brand, strength: strength, meta: pack, expiry: expiry, confidence: 'low', notes: 'تمت القراءة على الهاتف: الشركة والعبوة والتاريخ فقط. $why');
}

const invoicePrompt = '''You are reading a photo of a medicine supplier's invoice from Iraq.
Return ONE JSON object with exactly these keys:
{ "lines": [ { "name": "", "qty": 0, "bonus": 0, "price": 0, "total": 0, "expiry": "" } ], "invoice_total": 0 }
Rules:
- One entry for every product line, in the order printed. Never invent, merge or skip a line.
- name: exactly as written, with its strength and pack.
- qty: the bought quantity. bonus: free units of the same line, 0 if none.
- price: the price of ONE unit. total: the line total. Plain numbers without separators, 0 if unreadable. Digits are safety-critical: never guess.
- expiry: YYYY-MM only if printed on the line, otherwise "".
- invoice_total: the printed grand total, 0 if there is none.''';

/// The model's reading of an invoice, in the shape the phone's own reader
/// gives ({rows, totals, unparsed}). A line whose figures disagree is marked.
Json invoiceRead(Map raw) {
  num n(Object? v) {
    final x = v is num ? v : num.tryParse('$v'.replaceAll(RegExp(r'[,\s]'), '')) ?? 0;
    return !x.isFinite || x < 0 ? 0 : (x == x.roundToDouble() ? x.round() : x);
  }

  final rows = <Json>[];
  for (final l in raw['lines'] is List ? raw['lines'] as List : const []) {
    if (l is! Map) continue;
    final name = _clean(l['name'], 160);
    final qty = n(l['qty']), price = n(l['price']), total = n(l['total']);
    if (name.isEmpty || (qty == 0 && price == 0)) continue;
    rows.add(<String, dynamic>{
      'raw': name,
      'qty': qty,
      'price': price,
      'value': total,
      'bonus': n(l['bonus']),
      'expiry': _expiry(l['expiry']),
      'pack': impPackOf(name),
      'uncertain': total > 0 && (qty * price - total).abs() > total * 0.01,
      'y': rows.length,
    });
  }
  final total = n(raw['invoice_total']);
  return <String, dynamic>{
    'rows': rows,
    'totals': total > 0 ? <String, dynamic>{'nums': [total]} : null,
    'unparsed': <String>[],
  };
}

String _bare(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9\u0600-\u06FF]+'), '');

/// Items that look like the one read, other than [pid].
List<Json> similarItems(AiResult r, List<Json> products, int pid) {
  final t = _bare(r.tradeName), st = _bare(r.strength);
  if (t.length < 3) return const [];
  return [
    for (final p in products)
      if (intOf(p['id']) != pid)
        if (_bare('${str(p['name'])} ${str(p['meta'])}') case final hay when hay.contains(t) && (st.isEmpty || hay.contains(st))) p
  ];
}
