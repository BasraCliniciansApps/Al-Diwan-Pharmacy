// Port of data.js smart search (and datahub.js dhBaseKey).
import 'dart:math';

import 'barcode.dart';
import 'display.dart';
import 'js.dart';
import 'nfkd.g.dart';

final _combining = RegExp(r'[\u0300-\u036f]');
final _harakat = RegExp(r'[\u064B-\u065F\u0670\u0640]');
final _arDigit = RegExp(r'[\u0660-\u0669]');
final _alef = RegExp(r'[أإآٱ]');
final _junk = RegExp(r'[^a-z0-9\u0600-\u06FF]+');
final _article = RegExp(r'(^| )ال(?=\S{3,})');

String nfkd(String s) {
  var plain = true;
  for (var i = 0; i < s.length; i++) {
    if (s.codeUnitAt(i) >= 0x80) {
      plain = false;
      break;
    }
  }
  if (plain) return s;
  final b = StringBuffer();
  for (final r in s.runes) {
    final d = nfkdTable[r];
    if (d != null) {
      b.write(d);
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

String normSearch(Object? value) => nfkd((value == null ? '' : jsStr(value)).toLowerCase())
    .replaceAll(_combining, '')
    .replaceAll(_harakat, '')
    .replaceAllMapped(_arDigit, (m) => '${m[0]!.codeUnitAt(0) - 0x660}')
    .replaceAll(_alef, 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAll(_junk, ' ')
    .replaceAllMapped(_article, (m) => m[1]!)
    .trim();

final _strength = RegExp(r'\d+(?:[.,]\d+)?\s*(?:mg|mcg|µg|ug|gm|g|kg|ml|iu|meq|mmol|u|%)(?![a-z])', caseSensitive: false);
final _formWords = RegExp(
    r'\b(?:tablets?|tabs?|capsules?|caps?|syrup|susp(?:ension)?|inj(?:ection)?|amp(?:oule)?s?|vials?|cream|gel|oint(?:ment)?|drops?|spray|sachets?|supp(?:ository|ositories)?|lotion|solution|soln?|shampoo|film|coated|fc|dt|sr|xr|er|mr|cr)\b',
    caseSensitive: false);

String dhBaseKey(Object? name) => str(name)
    .toLowerCase()
    .replaceAll(RegExp(r'\([^)]*\)'), ' ')
    .replaceAll(RegExp(r'\b(?:[a-z]\.\s?){2,}'), ' ')
    .replaceAll(_strength, ' ')
    .replaceAll(_formWords, ' ')
    .replaceAll(RegExp(r'[^a-z\u0600-\u06ff]+'), '');

/// Trimmed reference database: Arabic names and indication words.
class DrugDb {
  DrugDb(Map json)
      : a = json['a'] as Map? ?? const {},
        t = json['t'] as Map? ?? const {},
        tg = json['tg'] as List? ?? const [],
        lk = json['lk'] as Map? ?? const {};
  final Map a, t, lk;
  final List tg;

  String extra(Map p) {
    final k = dhBaseKey(p['name']);
    if (k.isEmpty) return '';
    var group = '';
    if (t.containsKey(k)) {
      final i = t[k];
      group = i is int && i >= 0 && i < tg.length ? jsStr(tg[i]) : 'undefined';
    }
    return '${str(a[k])} $group ${str(lk[k])}';
  }
}

class SearchIndex {
  SearchIndex(Map p, [DrugDb? db]) : name = normSearch(p['name']) {
    all = normSearch('${tpl(p, 'name')} ${tpl(p, 'brand')} ${tpl(p, 'details')} ${tpl(p, 'meta')} ${catsOf(p).join(' ')} '
        '${str(p['keywords'])} ${str(p['activeIngredient'])} ${barcodesOf(p).join(' ')} ${db?.extra(p) ?? ''}');
    words = all.split(' ').where((w) => w.isNotEmpty).toList();
  }
  final String name;
  late final String all;
  late final List<String> words;
}

int editDistanceWithin(String a, String b, int maxD) {
  if ((a.length - b.length).abs() > maxD) return maxD + 1;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  var cur = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    cur[0] = i;
    var rowMin = i;
    final ca = a.codeUnitAt(i - 1);
    for (var j = 1; j <= b.length; j++) {
      cur[j] = min(min(prev[j] + 1, cur[j - 1] + 1), prev[j - 1] + (ca == b.codeUnitAt(j - 1) ? 0 : 1));
      if (cur[j] < rowMin) rowMin = cur[j];
    }
    if (rowMin > maxD) return maxD + 1;
    final t = prev;
    prev = cur;
    cur = t;
  }
  return prev[b.length];
}

/// 0 = no match, 2 = substring, 1 = small typo.
int tokenMatchScore(String tok, SearchIndex x) {
  if (x.all.contains(tok)) return 2;
  if (tok.length < 5) return 0;
  final maxD = tok.length >= 8 ? 2 : 1;
  for (final w in x.words) {
    if (w.length >= 3 && editDistanceWithin(tok, w, maxD) <= maxD) return 1;
  }
  return 0;
}

int searchScore(SearchIndex x, String qNorm, List<String> qTokens) {
  if (qTokens.isEmpty) return 1;
  var score = 0;
  for (final t in qTokens) {
    final s = tokenMatchScore(t, x);
    if (s == 0) return 0;
    score += s;
  }
  if (x.name == qNorm) {
    score += 8;
  } else if (x.name.startsWith(qNorm)) {
    score += 5;
  } else if (x.name.contains(qNorm)) {
    score += 3;
  }
  return score;
}
