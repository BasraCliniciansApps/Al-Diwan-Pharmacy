// Editing an issued invoice (invoice.js editIssuedInvoice / saveInvoiceEdit /
// quickEditInvoice_). Everything here is worked out from the server's copies,
// read inside the one transaction that writes the result.
part of 'writes.dart';

const invoiceChanged = 'تغيّرت الفاتورة، أعد فتحها';

/// What must be as it was when the screen was opened.
const _compared = ['cancelled', 'deleted', 'items', 'deductedLines', 'discount', 'paid', 'payments', 'date', 'customer', 'to', 'doctor', 'notes', 'editedAt'];

bool _same(Object? a, Object? b) {
  if (a is Map && b is Map) return a.length == b.length && a.keys.every((k) => b.containsKey(k) && _same(a[k], b[k]));
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_same(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

bool sameInvoice(Map opened, Map server) => _compared.every((k) => _same(opened[k], server[k]));

/// The product of an invoice line; 0 for a line typed by hand.
int linePid(Object? line) => line is Map && line['pid'] is num && (line['pid'] as num) > 0 ? (line['pid'] as num).toInt() : 0;

List<Map> _itemsOf(Json inv) => [for (final x in (inv['items'] is List ? inv['items'] as List : const [])) if (x is Map) x];

/// What the invoice took from stock.
List<Map> deductedOf(Json inv) => inv['deducted'] == true && inv['deductedLines'] is List ? [for (final l in inv['deductedLines'] as List) if (l is Map) l] : const [];

/// Every item the invoice is about, and those on [bill].
Set<int> editItemIds(Json inv, [Bill? bill]) => {
      for (final l in _itemsOf(inv)) linePid(l),
      for (final l in deductedOf(inv)) linePid(l),
      if (bill != null) for (final l in bill.items) l.pid,
    }..remove(0);

/// Lines without a product, at their places: an edit passes them through.
List<(int, Map)> fixedLines(Json inv) => [
      for (final (i, l) in _itemsOf(inv).indexed)
        if (linePid(l) == 0) (i, l)
    ];

double _linesTotal(Iterable<Map> lines) => lines.fold(0.0, (s, l) => s + floatOf(l['qty']) * floatOf(l['price']));

/// The invoice as a bill on the sale screen.
Bill billOfInvoice(Json inv) {
  final bill = Bill()
    ..discount = inv['discount'] == null || inv['discount'] == '' ? '' : jsStr(tidy(floatOf(inv['discount'])))
    ..paid = inv['paid'] == null || inv['paid'] == '' ? '' : jsStr(tidy(floatOf(inv['paid'])))
    ..to = str(inv['to'])
    ..customer = str(inv['customer'])
    ..doctor = str(inv['doctor'])
    ..notes = str(inv['notes'])
    ..extra = _linesTotal([for (final f in fixedLines(inv)) f.$2]);
  for (final m in _itemsOf(inv)) {
    if (linePid(m) == 0) continue;
    final line = BillLine.fromJson(m);
    bill.items.add(line);
    bill.frozen.putIfAbsent(lineKey(line.pid, line.unit, line.exp, line.bpr), () => line.price);
  }
  return bill;
}

typedef _Hint = ({String e, num pr, num q, num l});

/// invoice.js restoreDeducted: the product as if the invoice had not taken
/// anything from it, and the batch hints that put it back.
({Json p, List<_Hint> hints}) _restore(Json from, int pid, List<Map> lines) {
  final p = Map<String, dynamic>.of(from);
  final hints = <_Hint>[];
  for (final l in lines) {
    if (linePid(l) != pid) continue;
    final n = num0(l['n']);
    if (l['unit'] == 'part' && hasRetail(p)) {
      final sc = subCountOf(p);
      final total = (intOf(p['qty']) * sc + intOf(p['loose']) + n).toInt();
      p['qty'] = total ~/ sc;
      p['loose'] = total % sc;
    } else {
      p['qty'] = (intOf(p['qty']) + n).toInt();
    }
    if (l.containsKey('exp') && !truthy(l['over']) && (p['bt'] is Map || !getBatches(p).any((b) => truthy(b['legacy'])))) {
      hints.add((e: str(l['exp']), pr: num0(l['pr']), q: l['unit'] == 'part' ? 0 : n, l: l['unit'] == 'part' ? n : 0));
    }
  }
  return (p: p, hints: hints);
}

/// The product a new deduction is planned on: restored, batches included
/// (data.js getBatches counts the pending hints).
Json _planProduct(({Json p, List<_Hint> hints}) r) {
  final p = Map<String, dynamic>.of(r.p);
  if (p['bt'] is! Map || r.hints.isEmpty) return p;
  final bt = <String, dynamic>{for (final x in (p['bt'] as Map).entries) '${x.key}': x.value};
  final sc = btSc(p);
  for (final h in r.hints) {
    final k = btKey(h.e, h.pr);
    final old = bt[k] is Map ? bt[k] as Map : null;
    final u0 = intOf(old?['q']) * sc + (sc > 1 ? intOf(old?['l']) : 0) + intOf(h.q) * sc + (sc > 1 ? intOf(h.l) : 0);
    final u = u0 < 0 ? 0 : u0;
    bt[k] = {...?old, if (old == null && btPr(k) > 0) 'pr': btPr(k), 'q': u ~/ sc, 'l': sc > 1 ? u % sc : 0};
  }
  p['bt'] = bt;
  return p;
}

/// The plan of the edited lines on the restored stock.
Plan planEdit(Json invoice, Bill bill, SaleEnv env) {
  if (invoice['deducted'] != true) return Plan._(const [], const [], const {}, env);
  final lines = deductedOf(invoice);
  Json? product(int id) {
    final p = env.product(id);
    return p == null ? null : _planProduct(_restore(p, id, lines));
  }

  return billPlan(bill, env.copyWith(product: product, restore: lines));
}

class ItemEdit {
  ItemEdit(this.change, this.chunks);

  /// The fields of the invoice that change.
  final Json change;

  /// One move per 15 products; the invoice travels in the first.
  final List<Chunk> chunks;
  List<Write> get writes => [for (final c in chunks) ...c.writes];
}

double _discountOn(String text, double sub) {
  final d = text.trim().isEmpty ? 0.0 : numberOf(text).toDouble();
  if (!d.isFinite || d < 0) throw SaleBlocked('الخصم غير صالح');
  if (d > sub + 0.001) throw SaleBlocked('الخصم أكبر من مجموع الفاتورة');
  return d;
}

/// A seller may keep a discount that was granted, but not raise it, and not
/// keep it over lines that no longer carry it: the limit applies again as soon
/// as the discount grows, the subtotal drops or the limit itself drops.
void _sellerDiscount(double disc, Json invoice, Bill bill, SaleEnv env) {
  if (env.owner) return;
  final allow = Cart(bill, env).limits().allow;
  final kept = disc <= floatOf(invoice['discount']) + 0.001 && bill.sub >= _linesTotal(_itemsOf(invoice)) - 0.001 && allow >= Cart(billOfInvoice(invoice), env).limits().allow;
  if (!kept && disc > allow) throw SaleBlocked(allow > 0 ? 'الخصم يتجاوز الحد المسموح' : 'لا يُسمح بخصم على هذه المواد');
}

/// The lines as they are stored: an unchanged line keeps its own map, a
/// changed one keeps what BillLine does not know and, when item, unit, date and
/// price are the same, its old cost.
List<Object?> _editedItems(Json invoice, Bill bill, SaleEnv env) {
  final originals = [for (final m in _itemsOf(invoice)) if (linePid(m) != 0) m];
  String keyOf(BillLine l) => lineKey(l.pid, l.unit, l.exp, l.bpr);
  final used = <Map>{};
  final out = <Object?>[];
  for (final it in bill.items) {
    final same = originals.where((m) => keyOf(BillLine.fromJson(m)) == keyOf(it)).toList();
    final match = same.where((m) => !used.any((u) => identical(u, m))).firstOrNull;
    if (match != null) used.add(match);
    final now = it.toJson()..remove('cost');
    if (match != null && _same(BillLine.fromJson(match).toJson()..remove('cost'), now)) {
      out.add(match);
      continue;
    }
    num? cost = same.map((m) => num0(m['cost'])).where((c) => c > 0).firstOrNull;
    final p = env.product(it.pid);
    if (cost == null && p != null) {
      final base = floatOf(p['costPrice']);
      if (base > 0) cost = tidy(it.unit == 'part' && hasRetail(p) ? base / subCountOf(p) : base);
    }
    final line = <String, dynamic>{...?match?.cast<String, dynamic>()}..removeWhere((k, _) => const ['exp', 'bpr', 'lk', 'cost'].contains(k));
    out.add(tidyDeep({...line, ...now, if (cost != null) 'cost': cost}));
  }
  for (final (i, m) in fixedLines(invoice)) {
    out.insert(i < out.length ? i : out.length, m);
  }
  return out;
}

String _iso(DateTime now) => '${now.toUtc().toIso8601String().substring(0, 23)}Z';

/// «تعديل الفاتورة»: the lines, the stock corrected by the difference, one move
/// (always, also without lines) and a log entry per item that changed.
/// [env] holds the server's products as they are now.
ItemEdit buildItemEdit({
  required Json invoice,
  required Bill bill,
  required SaleEnv env,
  required Actor actor,
  required Json? Function(int id) rawStock,
  required DateTime now,
}) {
  final fixed = fixedLines(invoice);
  if (bill.items.isEmpty && fixed.isEmpty) throw SaleBlocked('لا يمكن حفظ فاتورة بلا مواد. استعمل «إلغاء الفاتورة» بدلاً من ذلك.');
  final expired = [
    for (final it in bill.items) if (it.exp.isNotEmpty && billExpired(it.exp, env.today)) it.name,
    for (final f in fixed) if (truthy(f.$2['exp']) && billExpired(f.$2['exp'], env.today)) str(f.$2['name']),
  ];
  if (expired.isNotEmpty) throw SaleBlocked('لا يمكن بيع دفعة منتهية:\n${expired.join('\n')}');
  final restore = deductedOf(invoice);
  for (final pid in {for (final l in restore) linePid(l), for (final l in bill.items) l.pid}) {
    if (env.product(pid) == null || rawStock(pid) == null) throw SaleBlocked('مادة من هذه الفاتورة غير موجودة في المخزن، فلا يمكن تعديلها من هنا');
  }
  final plan = planEdit(invoice, bill, env);
  final short = plan.shortCounted;
  if (short.isNotEmpty && !env.canOverSell) throw SaleBlocked('المتوفر لا يكفي:\n${[for (final p in short) str(p['name'])].join('\n')}');
  final sub = bill.items.fold<double>(_linesTotal([for (final f in fixed) f.$2]), (s, it) => s + it.qty * it.price);
  final disc = _discountOn(bill.discount, sub);
  _sellerDiscount(disc, invoice, bill, env);
  // the paid amount as the screen holds it (pos2.js p2SaveEdit)
  final paid = bill.paid;
  if (paid.isNotEmpty && floatOf(paid) < sub - disc && bill.customer.trim().isEmpty) throw SaleBlocked('اسم الزبون مطلوب للبيع الآجل');

  // the restored products first, then the new ones, as the web saves them
  final ids = <int>{for (final l in restore) linePid(l), for (final e in plan._entries) intOf(e.p['id'])};
  final entries = <_Entry>[];
  for (final pid in ids) {
    final current = env.product(pid)!;
    final back = _restore(current, pid, restore);
    final planned = plan._entries.where((e) => intOf(e.p['id']) == pid).firstOrNull;
    final e = _Entry(Map<String, dynamic>.of(current), intOf(current['qty']), intOf(current['loose']));
    e.toQ = planned?.toQ ?? intOf(back.p['qty']);
    e.toL = planned?.toL ?? intOf(back.p['loose']);
    e.hints.addAll(back.hints);
    if (planned != null) e.hints.addAll(planned.hints);
    entries.add(e);
  }

  final nowIso = _iso(now);
  final invId = str(invoice['id']);
  final change = tidyDeep(<String, dynamic>{
    'items': _editedItems(invoice, bill, env),
    'discount': bill.discount.trim(),
    // written only when it was changed here
    if (bill.to.trim() != str(invoice['to']).trim()) 'to': bill.to.trim(),
    if (paid != billOfInvoice(invoice).paid) 'paid': paid.isEmpty ? '' : tidy(floatOf(paid)),
    'customer': bill.customer.trim(),
    'doctor': fmtDoctor(bill.doctor),
    'notes': bill.notes.trim(),
    'total': sub - disc,
    'deducted': plan.lines.isNotEmpty,
    'deductedLines': plan.lines,
    'editedAt': nowIso,
    '_u': nowIso,
  }) as Json;
  final chunks = _chunks(entries: entries, actor: actor, rawStock: rawStock, invId: invId, no: str(invoice['no']), kind: 'edit', nowIso: nowIso, editMs: now.millisecondsSinceEpoch);
  chunks.first.writes.insert(0, _w('update', 'pharmacy_invoices/$invId', {...change, '_su': serverTs}));
  return ItemEdit(change, chunks);
}

/// `editedAt` of an edit made at [now].
String editStamp(DateTime now) => _iso(now);

/// The key of the moves of an item edit made at [now].
String editKey(String invId, DateTime now) => '$invId:edit:${now.millisecondsSinceEpoch}';

/// What the form «تعديل بيانات الفاتورة» holds.
class DataForm {
  DataForm({required this.to, required this.customer, required this.doctor, required this.notes, required this.date, required this.discount, required this.paid});

  DataForm.of(Json inv)
      : to = str(inv['to']),
        customer = str(inv['customer']),
        doctor = str(inv['doctor']),
        notes = str(inv['notes']),
        date = str(inv['date']),
        discount = inv['discount'] == null || inv['discount'] == '' ? '' : jsStr(tidy(floatOf(inv['discount']))),
        paid = inv['paid'] == null || inv['paid'] == '' ? '' : jsStr(tidy(floatOf(inv['paid'])));

  String to, customer, doctor, notes, date, discount, paid;
}

/// invoice.js quickEditInvoice_: the changed fields of the invoice. No stock.
Json buildDataEdit({required Json invoice, required DataForm form, required SaleEnv env, required DateTime now}) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(form.date);
  final real = m != null && dateIso(DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!))) == form.date;
  if (!real || form.date.compareTo(dateIso(env.today)) > 0) throw SaleBlocked('تاريخ الفاتورة غير صالح (لا يجوز تاريخ مستقبلي)');
  final sub = _linesTotal(_itemsOf(invoice));
  final disc = _discountOn(form.discount, sub);
  final typed = form.paid.trim().isEmpty ? null : numberOf(form.paid).toDouble();
  if (typed != null && !(typed.isFinite && typed >= 0)) throw SaleBlocked('المبلغ المدفوع غير صالح');
  final total = sub - disc;
  final credit = typed != null && typed < total;
  final customer = form.customer.trim();
  if (credit && customer.isEmpty) throw SaleBlocked('اسم الزبون مطلوب للبيع الآجل');
  _sellerDiscount(disc, invoice, billOfInvoice(invoice), env);
  final paid = credit ? typed : null;
  final old = invoice['paid'] == null || invoice['paid'] == '' ? null : floatOf(invoice['paid']);
  final nowIso = _iso(now);
  List<Object?> list(String key) => invoice[key] is List ? List<Object?>.of(invoice[key] as List) : <Object?>[];
  return tidyDeep(<String, dynamic>{
    if (form.date != str(invoice['date'])) ...{
      'date': form.date,
      'dateLog': [...list('dateLog'), {'from': str(invoice['date']), 'to': form.date, 'at': nowIso}],
    },
    'to': form.to.trim(),
    'customer': customer,
    'doctor': fmtDoctor(form.doctor),
    'notes': form.notes.trim(),
    'discount': disc != 0 ? jsStr(tidy(disc)) : '',
    'paid': paid ?? '',
    if (old != null && paid != null && (paid - old).abs() > 0.001) 'payments': [...list('payments'), {'at': dateIso(env.today), 'amount': paid - old, 'adj': true}],
    'total': total,
    'editedAt': nowIso,
    '_u': nowIso,
  }) as Json;
}

/// The one write of a data edit.
Write dataEditWrite(String invId, Json change) => _w('update', 'pharmacy_invoices/$invId', {...change, '_su': serverTs});
