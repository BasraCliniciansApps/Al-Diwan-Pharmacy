// The exact documents one sale or one cancel writes (invoice.js issueInvoice /
// cancelInvoiceRun + data.js saveProductsDelta).
//
// A write: {'m': 'set' | 'setMerge' | 'update', 'path': 'coll/id', 'data': {}}
// with the markers {'$inc': n}, {'$serverTs': 1}, {'$del': 1}.
import '../js.dart';
import '../stock.dart';
import 'bill.dart';
import 'cart.dart';

part 'edit.dart';

typedef Write = Map<String, dynamic>;

const serverTs = <String, dynamic>{r'$serverTs': 1};
const deleteField = <String, dynamic>{r'$del': 1};
Json increment(num n) => {r'$inc': tidy(n)};

/// Whole numbers must be written as integers (the web compares with ===).
Object? tidyDeep(Object? v) {
  if (v is num) return tidy(v);
  if (v is Map) return <String, dynamic>{for (final e in v.entries) '${e.key}': tidyDeep(e.value)};
  if (v is List) return [for (final x in v) tidyDeep(x)];
  return v;
}

Write _w(String m, String path, Map data) => {'m': m, 'path': path, 'data': tidyDeep(data)};

class Actor {
  Actor({required this.uid, required this.owner, required this.name, required this.email, this.perms = const {}});
  final String uid, name, email;
  final bool owner;
  final Set<String> perms;
  String get by => name.isNotEmpty ? name : (owner ? 'المدير' : '');

  /// Who the rules allow to write batches and dates.
  bool get privileged => owner || perms.contains('stockEdit') || perms.contains('invList');
}

/// One chunk = one WriteBatch, guarded by its move document.
class Chunk {
  Chunk(this.move, this.writes);
  final String move;
  final List<Write> writes;
  Json toJson() => {'move': move, 'writes': writes};
}

/// A line of the sale that cannot be written.
class SaleBlocked implements Exception {
  SaleBlocked(this.message);
  final String message;
  @override
  String toString() => message;
}

class _Entry {
  _Entry(this.p, this.fromQ, this.fromL)
      : toQ = fromQ,
        toL = fromL;
  final Json p;
  final int fromQ, fromL;
  int toQ, toL;
  bool short = false, btOut = false;
  late List<UnitBatch> bat;
  bool track = false;
  final hints = <({String e, num pr, num q, num l})>[];
}

class Plan {
  Plan._(this._entries, this.lines, this._alloc, this._env);
  final SaleEnv _env;
  final List<_Entry> _entries;

  /// deductedLines.
  final List<Json> lines;
  final Map<BillLine, List<Alloc>> _alloc;

  int get count => _entries.length;

  /// What would be left of an item after this bill, null when the bill takes
  /// nothing from its stock.
  ({int qty, int loose})? left(int pid) {
    for (final e in _entries) {
      if (intOf(e.p['id']) == pid) return (qty: e.toQ, loose: e.toL);
    }
    return null;
  }

  /// Counted items asked beyond what is on the shelf.
  List<Json> get shortCounted => [for (final e in _entries) if (e.short && sgGuarded(e.p, _env)) e.p];
}

/// invoice.js billPlan.
Plan billPlan(Bill bill, SaleEnv env) {
  final map = <int, _Entry>{};
  final lines = <Json>[];
  final alloc = <BillLine, List<Alloc>>{};
  for (final it in bill.items) {
    final p = env.product(it.pid);
    final n = it.qty;
    if (p == null || n <= 0 || setupSkip(p, env)) continue;
    final e = map.putIfAbsent(it.pid, () {
      final x = _Entry(Map<String, dynamic>.of(p), intOf(p['qty']), intOf(p['loose']));
      x.bat = unitBatches(p);
      x.track = p['bt'] is Map || !getBatches(p).any((b) => truthy(b['legacy']));
      return x;
    });
    final unit = it.unit == 'part' && hasRetail(p) ? 'part' : 'pack';
    final sc = subCountOf(p);
    final avail = unit == 'part' ? e.toQ * sc + e.toL : e.toQ;
    if (avail < n) e.short = true;
    final after = stockAfterSale(e.p, e.toQ, e.toL, n, unit);
    e.toQ = after.qty;
    e.toL = after.loose;
    final al = billAllocate(e.bat, p, unit, n, env.today, prefer: it.exp, preferPr: it.bpr);
    alloc[it] = al;
    for (final a in al) {
      lines.add({'pid': it.pid, 'unit': unit, 'n': tidy(a.n), 'exp': a.e, if (a.pr != 0) 'pr': tidy(a.pr), if (a.over) 'over': true});
      if (e.track && !a.over) e.hints.add((e: a.e, pr: a.pr, q: unit == 'pack' ? -a.n : 0, l: unit == 'part' ? -a.n : 0));
    }
  }
  return Plan._(map.values.toList(), lines, alloc, env);
}

/// invoice.js billSnapCosts (no purchase records here, so only costPrice).
void _snapCosts(Bill bill, SaleEnv env) {
  for (final it in bill.items) {
    final p = env.product(it.pid);
    it.cost = null;
    if (p == null) continue;
    final base = floatOf(p['costPrice']);
    if (base > 0) it.cost = tidy(it.unit == 'part' && hasRetail(p) ? base / subCountOf(p) : base);
  }
}

Map<String, Json> btFromArr(Iterable<Map> arr) {
  final m = <String, Json>{};
  for (final b in arr) {
    final q = intOf(b['q']), l = intOf(b['l']);
    final dOnly = q <= 0 && l <= 0;
    if (dOnly && !(truthy(b['d']) && truthy(b['e']))) continue;
    final pr = dOnly ? 0 : jsRound(num0(b['pr']));
    final k = btKey(b['e'], pr);
    final ex = m[k];
    if (ex != null) {
      ex['q'] = intOf(ex['q']) + q;
      ex['l'] = intOf(ex['l']) + l;
      if (intOf(ex['q']) > 0 || intOf(ex['l']) > 0) ex.remove('d');
    } else {
      m[k] = dOnly ? {'q': 0, 'l': 0, 'd': 1} : {'q': q, 'l': l, if (pr > 0) 'pr': pr};
    }
  }
  return m;
}

List<Map> dateRows(Iterable<String> dates) => [for (final e in dates) if (e.isNotEmpty) {'e': e, 'q': 0, 'l': 0, 'd': 1}];

/// The first batches of an item that has none yet (data.js btPrepare), from its
/// stock [cur]. App only (Saad, 31/12/2026; the web differs, see
/// flutter/parity/web-differences.md): an old item with two dates or more and
/// no batches keeps its dates (as dates without a count), its count undated, as
/// nobody knows how it splits; the web drops those dates.
List<Map> btSeed(Map cur) {
  final base = getBatches(cur);
  final legacy = base.isEmpty ? getProductExpiryDates(cur) : [for (final b in base) if (b['legacy'] is List) for (final d in b['legacy'] as List) str(d)];
  return [...base, ...dateRows(legacy)];
}

/// data.js btPrepare: updates the batches of [e] for the new quantities.
void _btPrepare(_Entry e, Json cur) {
  final p = e.p;
  if (p['bt'] is! Map && e.hints.isEmpty) return;
  p['qty'] = e.toQ;
  p['loose'] = e.toL;
  if (p['bt'] is! Map) {
    final old = {'qty': cur['qty'], 'loose': cur['loose'], 'subCount': p['subCount'], 'expiryDates': cur['expiryDates'], 'expiryDate': cur['expiryDate']};
    p['bt'] = btFromArr(btSeed(old));
  }
  // deep copy: the cached product must not change
  final bt = <String, dynamic>{for (final x in (p['bt'] as Map).entries) '${x.key}': x.value is Map ? Map<String, dynamic>.from(x.value as Map) : <String, dynamic>{}};
  p['bt'] = bt;
  final sc = btSc(p);
  for (final h in e.hints) {
    final k = btKey(h.e, h.pr);
    final b = (bt[k] ??= <String, dynamic>{'q': 0, 'l': 0, if (btPr(k) > 0) 'pr': btPr(k)}) as Map<String, dynamic>;
    final u0 = intOf(b['q']) * sc + (sc > 1 ? intOf(b['l']) : 0) + intOf(h.q) * sc + (sc > 1 ? intOf(h.l) : 0);
    final u = u0 < 0 ? 0 : u0;
    b['q'] = u ~/ sc;
    b['l'] = sc > 1 ? u % sc : 0;
    if (u > 0) b.remove('d');
  }
  final arr = getBatches(p);
  final keep = dateRows(btDateOnly(p)).where((x) => !arr.any((a) => a['e'] == x['e']));
  p['bt'] = btFromArr([...arr, ...keep]);
  e.btOut = true;
}

String _stockTxt(Map p, int q, int l) => hasRetail(p) && l != 0 ? '$q+$l' : '$q';

/// Writes of the deducted products, in chunks of 15, each with its move.
List<Chunk> _chunks({
  required List<_Entry> entries,
  required Actor actor,
  required Json? Function(int id) rawStock,
  required String invId,
  required String no,
  required String kind,
  required String nowIso,
  int? editMs,
}) {
  final edit = editMs != null;
  final key = edit ? '$invId:$kind:$editMs' : '$invId:$kind';
  final n = entries.isEmpty ? 1 : (entries.length / 15).ceil();
  final out = <Chunk>[];
  for (var c = 0; c < n; c++) {
    final slice = entries.skip(c * 15).take(15).toList();
    final writes = <Write>[];
    final moveLines = <Json>[];
    for (final e in slice) {
      final p = e.p;
      final pid = intOf(p['id']);
      final dq = e.toQ - e.fromQ, dl = e.toL - e.fromL;
      final cur = rawStock(pid);
      if (cur != null) _btPrepare(e, cur);
      p['qty'] = e.toQ;
      p['loose'] = e.toL;
      writes.add(_w('update', 'pharmacy_products/$pid', {'inStock': !truthy(p['arch']) && (e.toQ > 0 || e.toL > 0), '_su': serverTs}));
      if (cur != null) {
        final u = <String, dynamic>{if (dq != 0) 'qty': increment(dq), if (dl != 0) 'loose': increment(dl)};
        if (!actor.privileged) {
          if (u.isNotEmpty) writes.add(_w('update', 'pharmacy_stock/$pid', {...u, '_su': serverTs}));
        } else {
          if (e.btOut) {
            final dates = getProductExpiryDates({'expiryDates': _datesOfBt(p['bt'] as Map)});
            u['expiryDates'] = dates;
            u['expiryDate'] = dates.isEmpty ? '' : dates.first;
            final bm = <String, dynamic>{
              for (final x in (p['bt'] as Map).entries)
                '${x.key}': {
                  'q': (x.value as Map)['q'],
                  'l': (x.value as Map)['l'],
                  'd': truthy((x.value as Map)['d']) ? 1 : deleteField,
                  'pr': num0((x.value as Map)['pr']) > 0 ? (x.value as Map)['pr'] : deleteField,
                }
            };
            final old = cur['bt'];
            if (old is Map) {
              for (final k in old.keys) {
                if (!bm.containsKey(k)) bm['$k'] = deleteField;
              }
            }
            u['bt'] = bm;
          }
          writes.add(_w('setMerge', 'pharmacy_stock/$pid', {...u, '_su': serverTs}));
        }
      }
      moveLines.add({'p': pid, 'dq': dq, 'dl': dl, 'q': e.toQ, 'l': e.toL, 'countedQty': e.toQ, 'systemQtyAtCount': e.toQ - dq});
      final name = str(p['name']);
      // an edit logs only what changed, under a new id each time: staff may
      // create a log entry but not rewrite one
      if (edit && dq == 0 && dl == 0) continue;
      final logId = edit ? 'e${editMs}_${invId}_$pid' : '${kind == 'cancel' ? 'c_' : ''}${invId}_$pid';
      final label = edit ? 'تعديل' : (kind == 'cancel' ? 'إلغاء' : null);
      writes.add(_w('set', 'pharmacy_log/$logId', {
        'at': nowIso,
        'by': actor.email.isEmpty ? 'غير معروف' : actor.email,
        'action': 'qty',
        'productId': pid,
        'name': name.length > 120 ? name.substring(0, 120) : name,
        'changes': [
          {'f': label == null ? 'الكمية (فاتورة $no)' : 'الكمية ($label فاتورة $no)', 'from': _stockTxt(p, e.fromQ, e.fromL), 'to': _stockTxt(p, e.toQ, e.toL)}
        ],
      }));
    }
    final move = 'pharmacy_moves/$key${n > 1 ? '#$c' : ''}';
    writes.add(_w('set', move, {'key': key, 'kind': kind, 'inv': invId, 'no': no, 'by': actor.by, 'uid': actor.uid, 'ts': nowIso, 'lines': moveLines}));
    out.add(Chunk(move, writes));
  }
  return out;
}

List<String> _datesOfBt(Map bt) => [for (final k in bt.keys) if (btDate('$k').isNotEmpty) btDate('$k')];

class SaleDocs {
  SaleDocs(this.invoice, this.chunks);

  /// As stored locally (no server timestamp).
  final Json invoice;
  final List<Chunk> chunks;
}

/// Builds everything a sale writes. [now] is the (corrected) device time.
SaleDocs buildSale({
  required Bill bill,
  required SaleEnv env,
  required Actor actor,
  required Json? Function(int id) rawStock,
  required String invId,
  required String no,
  required DateTime now,
}) {
  if (bill.paid.isNotEmpty && numberOf(bill.paid) < bill.total && bill.customer.trim().isEmpty) throw SaleBlocked('اسم الزبون مطلوب للبيع الآجل');
  final plan = billPlan(bill, env);
  for (final e in plan._entries) {
    if (rawStock(intOf(e.p['id'])) == null) {
      throw SaleBlocked('${str(e.p['name'])}: أضف المادة إلى المخزن من الموقع');
    }
  }
  _snapCosts(bill, env);
  final today = dateIso(now.toLocal());
  final iso = now.toUtc().toIso8601String();
  final nowIso = '${iso.substring(0, 23)}Z';
  final invoice = tidyDeep(<String, dynamic>{
    'id': invId,
    'no': no,
    'to': bill.to,
    // invoice.js billFreshDate: a new sale is dated the day it is issued,
    // whatever the data page showed
    'date': today,
    'customer': bill.customer,
    'doctor': fmtDoctor(bill.doctor),
    'notes': bill.notes,
    'items': [for (final it in bill.items) it.toJson()],
    'discount': bill.discount,
    // a number in the cloud, as the web saves it since v1273; '' is paid in full
    'paid': bill.paid.isNotEmpty && numberOf(bill.paid).isFinite ? tidy(numberOf(bill.paid)) : bill.paid,
    'issued': true,
    'cancelled': false,
    'deduct': true,
    'dateAuto': true,
    'issuedAt': today,
    'issuedTs': nowIso,
    'deducted': plan.lines.isNotEmpty,
    'deductedLines': plan.lines,
    'total': bill.total,
    'byUid': actor.uid,
    'by': actor.by,
    '_u': nowIso,
  }) as Json;
  final chunks = _chunks(entries: plan._entries, actor: actor, rawStock: rawStock, invId: invId, no: no, kind: 'sale', nowIso: nowIso);
  chunks.first.writes.insert(0, _w('set', 'pharmacy_invoices/$invId', {...invoice, '_su': serverTs}));
  return SaleDocs(invoice, chunks);
}

/// Cancels [invoice] (the fresh server copy) onto the current stock.
SaleDocs buildCancel({
  required Json invoice,
  required Json? Function(int id) product,
  required Actor actor,
  required Json? Function(int id) rawStock,
  required DateTime now,
}) {
  final invId = str(invoice['id']);
  final no = str(invoice['no']);
  final entries = <int, _Entry>{};
  final lines = invoice['deducted'] == true && invoice['deductedLines'] is List ? invoice['deductedLines'] as List : const [];
  for (final l in lines) {
    if (l is! Map) continue;
    final pid = intOf(l['pid']);
    var e = entries[pid];
    if (e == null) {
      final src = product(pid);
      // half a restore would be recorded as a whole one: refuse instead
      if (src == null || rawStock(pid) == null) {
        throw SaleBlocked('مادة من هذه الفاتورة غير موجودة في المخزن المحفوظ على الهاتف، فلا يمكن إلغاؤها من هنا');
      }
      e = entries[pid] = _Entry(Map<String, dynamic>.of(src), intOf(src['qty']), intOf(src['loose']));
    }
    final p = e.p;
    final n = num0(l['n']);
    final part = l['unit'] == 'part' && hasRetail(p);
    p['qty'] = e.toQ;
    p['loose'] = e.toL;
    if (part) {
      final sc = subCountOf(p);
      final tot = (e.toQ * sc + e.toL + n).toInt();
      e.toQ = tot ~/ sc;
      e.toL = tot % sc;
    } else {
      e.toQ = (e.toQ + n).toInt();
    }
    p['qty'] = e.toQ;
    p['loose'] = e.toL;
    if (l.containsKey('exp') && !truthy(l['over']) && (p['bt'] is Map || !getBatches(p).any((b) => truthy(b['legacy'])))) {
      e.hints.add((e: str(l['exp']), pr: num0(l['pr']), q: l['unit'] == 'part' ? 0 : n, l: l['unit'] == 'part' ? n : 0));
    }
  }
  final iso = now.toUtc().toIso8601String();
  final nowIso = '${iso.substring(0, 23)}Z';
  final change = <String, dynamic>{'cancelled': true, 'cancelledAt': dateIso(now.toLocal()), '_u': nowIso};
  final chunks = _chunks(entries: entries.values.toList(), actor: actor, rawStock: rawStock, invId: invId, no: no, kind: 'cancel', nowIso: nowIso);
  chunks.first.writes.insert(0, _w('update', 'pharmacy_invoices/$invId', {...change, '_su': serverTs}));
  return SaleDocs({...invoice, ...change}, chunks);
}

/// A stored chunk written anew onto the stock as it is now: an operation that
/// is sent again much later must not replay the batch map, dates and counts of
/// the day it was made. The invoice (number, items, deducted lines), the move
/// and log ids and their times stay. Only for a chunk that is NOT on the
/// server. Throws [SaleBlocked] when a product or its stock is gone.
Chunk rebuildChunk({
  required Chunk stored,
  required Json invoice,
  required bool cancel,
  required Json? Function(int id) product,
  required Json? Function(int id) rawStock,
}) {
  Map<String, dynamic> data(Write w) => (w['data'] as Map).cast<String, dynamic>();
  bool isInvoice(Write w) => (w['path'] as String).startsWith('pharmacy_invoices/');
  final move = data(stored.writes.firstWhere((w) => w['path'] == stored.move));
  final pids = [for (final l in move['lines'] as List) intOf((l as Map)['p'])];
  if (pids.isEmpty) return stored;
  for (final pid in pids) {
    if (product(pid) == null || rawStock(pid) == null) throw SaleBlocked('$pid');
  }
  final logs = stored.writes.where((w) => (w['path'] as String).startsWith('pharmacy_log/'));
  final actor = Actor(
    uid: str(move['uid']),
    owner: false,
    name: str(move['by']),
    email: logs.isEmpty ? '' : str(data(logs.first)['by']),
    // what the stored writes were allowed to touch
    perms: stored.writes.any((w) => w['m'] == 'setMerge' && (w['path'] as String).startsWith('pharmacy_stock/')) ? const {'stockEdit'} : const {},
  );
  final nowIso = str(move['ts']);
  final deducted = [
    if (invoice['deductedLines'] is List)
      for (final l in invoice['deductedLines'] as List)
        if (l is Map && pids.contains(intOf(l['pid']))) l,
  ];
  final Chunk built;
  if (cancel) {
    built = buildCancel(
      invoice: {...invoice, 'deducted': true, 'deductedLines': deducted},
      product: product,
      actor: actor,
      rawStock: rawStock,
      now: DateTime.parse(nowIso),
    ).chunks.single;
  } else {
    final entries = <_Entry>[];
    for (final pid in pids) {
      final p = product(pid)!;
      final e = _Entry(Map<String, dynamic>.of(p), intOf(p['qty']), intOf(p['loose']));
      e.track = p['bt'] is Map || !getBatches(p).any((b) => truthy(b['legacy']));
      for (final it in invoice['items'] as List) {
        if (it is! Map || intOf(it['pid']) != pid || num0(it['qty']) <= 0) continue;
        final unit = it['unit'] == 'part' && hasRetail(p) ? 'part' : 'pack';
        final after = stockAfterSale(e.p, e.toQ, e.toL, num0(it['qty']), unit);
        e.toQ = after.qty;
        e.toL = after.loose;
      }
      for (final l in deducted) {
        if (intOf(l['pid']) != pid || truthy(l['over']) || !e.track) continue;
        final n = num0(l['n']);
        e.hints.add((e: str(l['exp']), pr: num0(l['pr']), q: l['unit'] == 'pack' ? -n : 0, l: l['unit'] == 'part' ? -n : 0));
      }
      entries.add(e);
    }
    built = _chunks(entries: entries, actor: actor, rawStock: rawStock, invId: str(invoice['id']), no: str(invoice['no']), kind: 'sale', nowIso: nowIso).single;
  }
  return Chunk(stored.move, [
    ...stored.writes.where(isInvoice),
    for (final w in built.writes)
      if (!isInvoice(w)) w['path'] == built.move ? {...w, 'path': stored.move} : w,
  ]);
}
