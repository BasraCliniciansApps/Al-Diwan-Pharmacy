// The invoice being built (web object `bill`).
import '../js.dart';

class BillLine {
  BillLine({required this.pid, required this.name, required this.qty, required this.price, required this.unit, this.partType = '', this.exp = '', this.bpr = 0, this.lk, this.cost});

  factory BillLine.fromJson(Map m) => BillLine(
        pid: intOf(m['pid']),
        name: str(m['name']),
        qty: tidy(num0(m['qty'])),
        price: tidy(num0(m['price'])),
        unit: m['unit'] == 'part' ? 'part' : 'pack',
        partType: str(m['partType']),
        exp: str(m['exp']),
        bpr: tidy(num0(m['bpr'])),
        lk: m['lk'] is Map ? {for (final e in (m['lk'] as Map).entries) intOf(e.key): tidy(num0(e.value))} : null,
        cost: m['cost'] == null ? null : tidy(num0(m['cost'])),
      );

  int pid;
  String name;
  num qty, price;
  String unit, partType, exp;

  /// The special sale price of the batch, 0 when it has none.
  num bpr;

  /// Companion line: parent product id -> pieces added for it.
  Map<int, num>? lk;
  num? cost;

  BillLine copy() => BillLine.fromJson(toJson());

  /// Same keys as the web; empty optional ones are omitted.
  Json toJson() => {
        'pid': pid,
        'name': name,
        'qty': tidy(qty),
        'price': tidy(price),
        'unit': unit,
        'partType': partType,
        if (exp.isNotEmpty) 'exp': exp,
        if (bpr != 0) 'bpr': tidy(bpr),
        if (lk != null && lk!.isNotEmpty) 'lk': {for (final e in lk!.entries) '${e.key}': tidy(e.value)},
        if (cost != null) 'cost': tidy(cost!),
      };
}

class Bill {
  final List<BillLine> items = [];

  /// Strings, as the web stores them.
  String discount = '', paid = '', customer = '', doctor = '', notes = '';

  /// «إلى شركة», and a date other than today ('' is today).
  String to = '', date = '';

  /// Editing an issued invoice: the total of its lines without a product (kept
  /// as they are), and the invoice's price of each of its lines: a line that
  /// is there keeps it, and one taken away and added again gets it back.
  double extra = 0;
  final Map<String, num> frozen = {};

  bool get isEmpty => items.isEmpty;

  double get sub => items.fold(extra, (s, it) => s + it.qty * it.price);
  double get disc {
    final d = floatOf(discount);
    final s = sub;
    return d < 0 ? 0 : (d > s ? s : d);
  }

  double get total => sub - disc;
}

/// The doctor's name as the web stores it: «د. » in front.
String fmtDoctor(Object? value) {
  final v = (value == null ? '' : jsStr(value)).trim().replaceAll(RegExp(r'\s+'), ' ');
  if (v.isEmpty || v == 'د') return '';
  final rest = v.replaceFirst(RegExp(r'^(?:د\.\s*|د\s+|(?:ال)?دكتور\s+|dr\.?\s+)', caseSensitive: false), '');
  return rest.isEmpty ? '' : 'د. $rest';
}

String dateIso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
