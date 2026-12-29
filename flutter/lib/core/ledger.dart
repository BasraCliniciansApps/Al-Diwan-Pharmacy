/// Read-only port of the web's «السجلات»: the hub's badges (ledger4.js
/// lgRenderHub) and «سجل الطلبيات» (ledger.js lgStmtData, renderPuMonth,
/// lgRenderCloseBar). The writes it leads to are in list_edits / ledger_edits.
library;

import 'js.dart';
import 'purchases.dart';

String lgPad(int n) => '$n'.padLeft(2, '0');
String lgMonthOfDate(Object? d) {
  final s = str(d);
  return s.length > 7 ? s.substring(0, 7) : s;
}

/// lgMonthLabel: «12/2026».
String lgMonthLabel(String m) {
  final p = m.split('-');
  return p.length > 1 ? '${p[1]}/${p[0]}' : 'undefined/${p[0]}';
}

/// String(a).localeCompare(b, 'ar') for names (Chrome's Arabic collation):
/// digits, then Arabic letters, then the rest, case left aside. Hamza forms
/// sort as alef (ء أ ؤ إ ئ before ا on a tie), آ as اا, ة as ت,
/// ى as ي; harakat and tatweel count for nothing; then by code unit.
int arCompare(String a, String b) {
  const alefs = 'ءأؤإئٱا';
  int rank(int c) {
    if (c >= 0x30 && c <= 0x39) return 1;
    if (c >= 0x0600 && c <= 0x06FF) return 2;
    if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)) return 3;
    return 0;
  }

  // (primary, secondary) per letter; null: ignored
  List<(int, int)> keys(String s) {
    final out = <(int, int)>[];
    for (final c in s.toLowerCase().codeUnits) {
      if ((c >= 0x064B && c <= 0x0652) || c == 0x0670 || c == 0x0640) continue;
      if (c >= 0x0660 && c <= 0x0669) {
        out.add((c - 0x0660 + 0x30, 1));
        continue;
      }
      final al = alefs.indexOf(String.fromCharCode(c));
      if (al >= 0) {
        out.add((0x0627, al + 1));
      } else if (c == 0x0622) {
        // آ: as اا
        out
          ..add((0x0627, 0))
          ..add((0x0627, 0));
      } else if (c == 0x0629) {
        out.add((0x062A, 1)); // ة as ت
      } else if (c == 0x0649) {
        out.add((0x064A, 0)); // ى as ي
      } else {
        out.add((c, c == 0x062A || c == 0x064A || (c >= 0x30 && c <= 0x39) ? 2 : 0));
      }
    }
    return out;
  }

  int prim(int p, int q) {
    final r = rank(p) - rank(q);
    return r != 0 ? r : p - q;
  }

  final x = keys(a), y = keys(b);
  for (var i = 0; i < x.length && i < y.length; i++) {
    if (x[i].$1 != y[i].$1) return prim(x[i].$1, y[i].$1);
  }
  if (x.length != y.length) return x.length - y.length;
  for (var i = 0; i < x.length; i++) {
    if (x[i].$2 != y[i].$2) return x[i].$2 - y[i].$2;
  }
  // small letters before capitals, then marks: by code unit
  final ax = a.toLowerCase(), by = b.toLowerCase();
  if (ax == by) return -a.compareTo(b);
  return ax.compareTo(by);
}

/// puSupplierNames(): the records' names, then names only lists carry, in Arabic order.
List<String> supplierNames(PurData d) => [...d.names.values]..sort(arCompare);

/// lgDaysSince: whole days from the date to today, never below 0.
int lgDaysSince(Object? date, DateTime now) {
  final s = str(date);
  final d = DateTime.tryParse('${s.isEmpty ? '${now.year}-${lgPad(now.month)}-${lgPad(now.day)}' : s}T00:00:00');
  if (d == null) return 0;
  final n = (now.difference(d).inMilliseconds / 864e5).floor();
  return n > 0 ? n : 0;
}

bool lgPending(Json e) => !truthy(e['cnNo']);

final _unKeep = RegExp(r'[^a-z0-9\u0600-\u06FF]');
String _unNorm(Object? s) => str(s).toLowerCase().replaceAll(_unKeep, '');
bool _unSkip(String n) => n.isEmpty || n == 'المواد مفقودة' || n.startsWith('مواد القائمة');

/// The hub's badges: returns waiting for their credit note (and the late
/// ones), the unrecovered total, bonus imports not linked, unify groups to do.
class HubBadges {
  const HubBadges({required this.pending, required this.late, required this.unrec, required this.blink, required this.unify});
  final int pending, late, blink, unify;
  final double unrec;
}

HubBadges hubBadges(PurData d, {required DateTime now, required int days, required bool Function(String pid) hasProduct}) {
  final pend = [for (final e in d.returns) if (lgPending(e)) e];
  final late = pend.where((e) => lgDaysSince(e['date'], now) > days).length;
  final unrec = d.returns.where((e) => e['mode'] == 'unrec').fold(0.0, (s, e) => s + puNum(e['amount']));
  final blink = d.ledger.where((e) => e['kind'] == 'bimp' && !truthy(e['del']) && !(truthy(e['linkRid']) || truthy(e['rep']))).length;
  // unRows: one group per name and company; «ok» when every line points to one item
  final groups = <String, ({Set<String> pids, int unlinked})>{};
  for (final r in d.purchases) {
    if (truthy(r['cancelled'])) continue;
    for (final l in puLines(r)) {
      if (_unSkip(str(l['name']))) continue;
      final k = '${_unNorm(l['name'])}|${_unNorm(l['company'])}';
      final g = groups.putIfAbsent(k, () => (pids: <String>{}, unlinked: 0));
      final pid = l['pid'];
      if (pid != null && pid != '' && hasProduct(jsStr(pid))) {
        g.pids.add(jsStr(pid));
      } else {
        groups[k] = (pids: g.pids, unlinked: g.unlinked + 1);
      }
    }
  }
  final unify = groups.values.where((g) => g.unlinked > 0 || g.pids.length != 1).length;
  return HubBadges(pending: pend.length, late: late, unrec: unrec, blink: blink, unify: unify);
}

/// One line of «سجل الطلبيات»: a list ('inv'), a general return ('ret') or an
/// unrecovered return taken off this month ('ded').
class StmtRow {
  StmtRow({required this.t, required this.m, required this.date, required this.ts, required this.sup, required this.no, required this.total, required this.ret, required this.net, this.r, this.ev, this.subs = const []});
  final String t, m, date, ts, sup, no;
  final double total, ret, net;
  final Json? r, ev;

  /// The returns linked to the list and taken off this statement.
  final List<Json> subs;

  /// The record that carries «الكشف» and the line's order.
  Json get rec => r ?? ev!;
}

class StmtSum {
  const StmtSum(this.total, this.ret, this.net, this.n);
  final double total, ret, net;
  final int n;
}

StmtSum stmtSum(Iterable<StmtRow> rows) {
  var total = 0.0, ret = 0.0, net = 0.0, n = 0;
  for (final x in rows) {
    total += x.total;
    ret += x.ret;
    net += x.net;
    if (x.t == 'inv') n++;
  }
  return StmtSum(total, ret, net, n);
}

/// lgOrdCmp(ctx): lines given a place (`ord_<ctx>`) first, by it; the rest keep their order.
int lgOrdCmp(String ctx, Json? x, Json? y) {
  final f = 'ord_$ctx';
  final oa = x != null && x[f] != null, ob = y != null && y[f] != null;
  if (oa && ob) {
    final c = puNum(x[f]) - puNum(y[f]);
    return c < 0 ? -1 : (c > 0 ? 1 : 0);
  }
  if (oa != ob) return oa ? -1 : 1;
  return 0;
}

/// lgStmtData(from, to, sup, group) with the order of «ترتيب القوائم».
List<StmtRow> stmtRows(PurData d, {required String from, required String to, String sup = '', bool group = false, String ord = 'manual', DateTime? now}) {
  bool inR(String m) => m.compareTo(from) >= 0 && m.compareTo(to) <= 0;
  bool okSup(Object? s) => sup.isEmpty || puKey(s) == puKey(sup);
  final rows = <StmtRow>[];
  for (final r in d.purchases) {
    final m = puMonthOf(r, now: now);
    if (truthy(r['cancelled']) || puIsBonusOnly(r) || truthy(r['cash']) || !inR(m) || !okSup(r['supplier'])) continue;
    final subs = [for (final e in d.returns) if (e['listId'] == r['id'] && e['mode'] == 'net') e];
    final ret = puNum(r['returnAmt']) + subs.fold(0.0, (s, e) => s + puNum(e['amount']));
    final total = puTotalOf(r);
    rows.add(StmtRow(t: 'inv', m: m, date: jsStr(r['date']), ts: str(r['createdTs']), sup: jsStr(r['supplier']), no: jsStr(r['no']), total: total, ret: ret, net: total - ret, r: r, subs: subs));
  }
  for (final e in d.returns) {
    final m = lgMonthOfDate(e['date']);
    if (truthy(e['listId']) || e['mode'] != 'net' || !inR(m) || !okSup(e['supplier'])) continue;
    final a = puNum(e['amount']);
    rows.add(StmtRow(t: 'ret', m: m, date: jsStr(e['date']), ts: str(e['createdTs']), sup: jsStr(e['supplier']), no: str(e['cnNo']), total: 0, ret: a, net: -a, ev: e));
  }
  for (final e in d.returns) {
    final m = str(e['deductMonth']);
    if (e['mode'] != 'unrec' || m.isEmpty || !inR(m) || !okSup(e['supplier'])) continue;
    final a = puNum(e['amount']);
    rows.add(StmtRow(t: 'ded', m: m, date: jsStr(e['date']), ts: str(e['createdTs']), sup: jsStr(e['supplier']), no: str(e['cnNo']), total: 0, ret: a, net: -a, ev: e));
  }
  int dcmp(StmtRow a, StmtRow b) {
    final c = a.date.compareTo(b.date);
    return c != 0 ? c : a.ts.compareTo(b.ts);
  }

  // adjustments (returns, deductions) have no list number: after their month's lists
  double seqOf(StmtRow x) {
    if (x.t != 'inv') return 2e9;
    final s = parseIntJs(x.r!['seq']);
    return s == null || s == 0 ? 1e9 : s.toDouble();
  }

  int ocmp(StmtRow a, StmtRow b) {
    if (ord == 'date') return dcmp(a, b);
    if (ord == 'seq') {
      var c = a.m.compareTo(b.m);
      if (c == 0) c = (seqOf(a) - seqOf(b)).sign.toInt();
      return c != 0 ? c : dcmp(a, b);
    }
    final c = lgOrdCmp('stmt', a.rec, b.rec);
    return c != 0 ? c : dcmp(a, b);
  }

  return stableSorted(rows, (a, b) {
    final g = group ? arCompare(puKey(a.sup), puKey(b.sup)) : 0;
    return g != 0 ? g : ocmp(a, b);
  });
}

/// lgRowLabel: what an adjustment is.
String stmtRowLabel(StmtRow x) {
  if (x.t == 'inv') return '';
  final e = x.ev!;
  if (x.t == 'ret') return 'مردود عام${truthy(e['reason']) ? ' — ${jsStr(e['reason'])}' : ''}';
  return 'اقتطاع مردود غير مقطوع${truthy(e['listNo']) ? ' (قائمة ${jsStr(e['listNo'])})' : ''}';
}

/// lgRenderCloseBar: the unrecovered returns of the month (not in the statement).
double monthUnrec(PurData d, String month, {DateTime? now}) {
  var s = 0.0;
  for (final e in d.returns) {
    if (e['mode'] != 'unrec') continue;
    final String m;
    if (truthy(e['listId'])) {
      final r = d.list(jsStr(e['listId']));
      m = r != null ? puMonthOf(r, now: now) : lgMonthOfDate(e['date']);
    } else {
      m = lgMonthOfDate(e['date']);
    }
    if (m == month) s += puNum(e['amount']);
  }
  return s;
}

/// The year's statement by supplier (the year view, «كل المذاخر»), biggest net first.
List<({String name, StmtSum sum})> stmtBySupplier(List<StmtRow> rows) {
  final by = <String, ({String name, List<StmtRow> rows})>{};
  for (final x in rows) {
    by.putIfAbsent(puKey(x.sup), () => (name: x.sup, rows: [])).rows.add(x);
  }
  final out = [for (final g in by.values) (name: g.name, sum: stmtSum(g.rows))];
  return stableSorted(out, (a, b) => (b.sum.net - a.sum.net).sign.toInt());
}

// ---------------------------------------------------------------------------
// The writes of «سجل الطلبيات», decided on the server's copies inside one
// transaction (commitListChange with no list): «الكشف» of a line
// (lgToggleStmt), the order of the lines (lgSeqMove) and closing a month
// (lgToggleClose). The lists get an `update`; the ledger events get the
// changed fields merged, or, for a month, the whole event as lgSave writes it.

String ledgerPath(String id) => 'pharmacy_ledger/$id';

/// The documents an order move or a statement mark reads: a list or an event.
String recPath(String kind, String id) => kind == 'pu' ? 'pharmacy_purchases/$id' : ledgerPath(id);

Json _live(Map<String, Json?> docs, String path) {
  final r = docs[path];
  if (r == null || truthy(r['deleted']) || truthy(r['del'])) throw StateError('gone');
  return r;
}

/// lgToggleStmt on a ledger event: «الكشف» set to [on].
List<Map<String, dynamic>> Function(Map<String, Json?>) planEventStmt(String id, bool on, String upd) => (docs) {
      _live(docs, ledgerPath(id));
      return [
        {'m': 'setMerge', 'path': ledgerPath(id), 'data': {'stmt': on, 'upd': upd, '_u': upd}}
      ];
    };

/// lgSeqMove(ctx, from) to [to]: the shown lines ([items], kind 'pu' or 'lg')
/// get `ord_<ctx>` 1..n in the new order; only those whose number changes are written.
List<Map<String, dynamic>> Function(Map<String, Json?>) planSeqMove(String ctx, List<(String, String)> items, int from, int to, {required String at, required String upd}) => (docs) {
      final order = [...items];
      final m = order.removeAt(from - 1);
      order.insert(to - 1, m);
      final f = 'ord_$ctx', out = <Map<String, dynamic>>[];
      for (final (i, (kind, id)) in order.indexed) {
        final path = recPath(kind, id);
        final rec = docs[path];
        // a line gone from the server keeps no place
        if (rec == null || truthy(rec['deleted']) || truthy(rec['del'])) continue;
        if (rec[f] is num && rec[f] == i + 1) continue;
        out.add(kind == 'pu'
            ? {'m': 'update', 'path': path, 'data': {f: i + 1, '_u': at}}
            : {'m': 'setMerge', 'path': path, 'data': {f: i + 1, 'upd': upd, '_u': upd}});
      }
      return out;
    };

/// lgToggleClose(month): closes it, or opens it again when it is closed on the
/// server. [now]: the ISO time of the click; [today]: its day.
List<Map<String, dynamic>> Function(Map<String, Json?>) planMonthClose(String month, {required String today, required String now, required String by}) => (docs) {
      final old = docs[ledgerPath('close-$month')];
      final closed = old != null && !truthy(old['del']);
      return [
        {
          'm': 'set',
          'path': ledgerPath('close-$month'),
          'data': {'id': 'close-$month', 'kind': 'close', 'month': month, 'date': today, 'del': closed, 'createdTs': now, 'upd': now, '_u': now, if (closed) 'delAt': now, if (closed) 'delBy': by},
        }
      ];
    };

// ---------------------------------------------------------------------------
// «المردود للمذاخر» (ledger.js lgRetFiltered, lgRetChips, lgRenderRet,
// lgSetCn, lgSetDeduct, lgEditRet, lgDelRet)

/// LG_REASONS.
const lgReasons = ['قريب الانتهاء', 'منتهي الصلاحية', 'تالف', 'مشكلة في التسعيرة', 'لا يطابق المطلوب', 'ملصق ممزق', 'خطأ في الطلبية', 'أخرى'];

/// The «الحالة» choices of the register.
const lgRetStates = [('', 'الكل'), ('pending', 'بانتظار فاتورة المردود'), ('done', 'صدرت فاتورة المردود'), ('nostmt', 'بدون كشف')];

/// lgRetFiltered(kind): kind 'ret' (every return) or 'unrec'; [q] the search
/// box, [st] the state, [month] 'YYYY-MM' (ret), [year] (unrec).
List<Json> retFiltered(PurData d, String kind, {String sup = '', String q = '', String st = '', String month = '', String year = ''}) {
  var arr = [for (final e in d.returns) if ((kind != 'unrec' || e['mode'] == 'unrec') && (sup.isEmpty || puKey(e['supplier']) == puKey(sup))) e];
  final k = puKey(q);
  if (k.isNotEmpty) {
    arr = [
      for (final e in arr)
        if ([e['listNo'], e['reason'], e['supplier']].any((x) => puKey(x).contains(k)) || (e['items'] is List && (e['items'] as List).any((l) => l is Map && puKey(l['name']).contains(k)))) e
    ];
  }
  if (kind == 'ret') {
    if (st == 'pending') arr = [for (final e in arr) if (lgPending(e)) e];
    if (st == 'done') arr = [for (final e in arr) if (!lgPending(e)) e];
    if (st == 'nostmt') arr = [for (final e in arr) if (!truthy(e['stmt'])) e];
    if (month.isNotEmpty) arr = [for (final e in arr) if (lgMonthOfDate(e['date']) == month) e];
  } else if (year.isNotEmpty) {
    arr = [for (final e in arr) if (str(e['date']).length >= 4 && str(e['date']).substring(0, 4) == year) e];
  }
  return stableSorted(arr, (a, b) {
    final o = lgOrdCmp(kind, a, b);
    if (o != 0) return o;
    final c = str(b['date']).compareTo(str(a['date']));
    return c != 0 ? c : str(b['createdTs']).compareTo(str(a['createdTs']));
  });
}

/// lgRetChips: (text, tone) with tone '' (plain), 'bad' or 'warn'; 'stmt' is «✓ كشف».
List<(String, String)> retChips(Json e, {required DateTime now, required int days}) {
  final age = lgDaysSince(e['date'], now);
  return [
    if (!lgPending(e)) ('فاتورة مردود ${str(e['cnNo'])}', '') else ('بانتظار فاتورة المردود · $age يوم', age > days ? 'bad' : 'warn'),
    if (e['mode'] == 'unrec') (str(e['deductMonth']).isNotEmpty ? 'سيُقتطع في ${lgMonthLabel(str(e['deductMonth']))}' : 'غير مقطوع', 'warn'),
    if (truthy(e['stmt'])) ('كشف', 'stmt'),
  ];
}

/// The card's grey line: date • list or «مردود عام» • reason • n مادة.
String retLine(Json e, String Function(Object?) dmy) {
  final items = e['items'] is List ? (e['items'] as List).length : 0;
  return [
    dmy(e['date']),
    str(e['listNo']).isNotEmpty ? 'قائمة ${str(e['listNo'])}' : 'مردود عام',
    if (str(e['reason']).isNotEmpty) str(e['reason']),
    if (items > 0) '$items مادة',
  ].join(' • ');
}

List<Map<String, dynamic>> Function(Map<String, Json?>) _merge(String id, Json fields, String upd) => (docs) {
      // a return, still there
      if (_live(docs, ledgerPath(id))['kind'] != 'ret') throw StateError('not a return');
      return [
        {'m': 'setMerge', 'path': ledgerPath(id), 'data': {...fields, 'upd': upd, '_u': upd}}
      ];
    };

/// lgSetCn: the credit note's number and date (no number: back to pending).
List<Map<String, dynamic>> Function(Map<String, Json?>) planRetCn(String id, String no, String date, String upd) => _merge(id, {'cnNo': no, 'cnDate': no.isNotEmpty ? date : ''}, upd);

/// lgSetDeduct: the month the unrecovered return is taken off ('' to keep it).
List<Map<String, dynamic>> Function(Map<String, Json?>) planRetDeduct(String id, String month, String upd) => _merge(id, {'deductMonth': month}, upd);

/// lgEditRet: date, reason, note, mode, and the amount when no items.
List<Map<String, dynamic>> Function(Map<String, Json?>) planRetEdit(String id, {required String date, required String reason, required String note, required String mode, double? amount, required String upd}) => (docs) {
      final e = _live(docs, ledgerPath(id));
      if (e['kind'] != 'ret') throw StateError('not a return');
      final hasItems = e['items'] is List && (e['items'] as List).isNotEmpty;
      return _merge(id, {
        'date': date.isNotEmpty ? date : str(e['date']),
        'reason': reason,
        'note': note,
        if (!hasItems && amount != null) 'amount': tidy(amount),
        'mode': mode,
        if (mode != 'unrec') 'deductMonth': '',
      }, upd)(docs);
    };

/// lgDelRet without the stock: the return marked deleted.
List<Map<String, dynamic>> Function(Map<String, Json?>) planRetDelete(String id, {required String upd, required String by}) => _merge(id, {'del': true, 'delAt': upd, 'delBy': by}, upd);
