// A stocktake at cost, for «الحسابات الختامية»: a saved count list of the web
// (pharmacy_counts), a saved snapshot (pharmacy_snaps) or the stock as it is.
// An item with no purchase price is taken at its sale price ÷ (1 + margin),
// and counted so the statement can say so.
import 'js.dart';
import 'stock.dart' show subCountOf;

/// [value] includes [guessed], the part worked out from sale prices.
typedef CountCost = ({double value, double guessed, int noCost});

double _num(Object? v) => floatOf(v).toDouble();

double _partPrice(Map p, int sc) => _num(p['subPrice']) != 0 ? _num(p['subPrice']) : _num(p['price']) / sc;

/// The counted rows of one list, at the items' purchase prices. A row with no
/// count entered is not part of it; one of a deleted item goes by its own price.
CountCost listCost(Iterable<Object?> rows, Map? Function(int pid) product, double margin) {
  var value = 0.0, guessed = 0.0;
  final none = <int>{};
  for (final r in rows) {
    if (r is! Map || r['cnt'] == null || '${r['cnt']}'.isEmpty) continue;
    final n = _num(r['cnt']);
    if (n <= 0) continue;
    final pid = intOf(r['pid']), p = product(pid), part = r['unit'] == 'part';
    final sc = p == null ? 0 : subCountOf(p);
    final cost = p == null ? 0.0 : _num(p['costPrice']);
    if (cost > 0 && (!part || sc > 1)) {
      value += n * (part ? cost / sc : cost);
      continue;
    }
    final sale = p == null || (part && sc <= 1) ? _num(r['price']) : (part ? _partPrice(p, sc) : _num(p['price']));
    final v = n * sale / (1 + margin);
    value += v;
    guessed += v;
    none.add(pid);
  }
  return (value: value, guessed: guessed, noCost: none.length);
}

/// The stock as it is now (boxes and loose parts), archived items left out.
CountCost stockCost(Iterable<Map> products, double margin) {
  var value = 0.0, guessed = 0.0, noCost = 0;
  for (final p in products) {
    if (truthy(p['arch'])) continue;
    final sc = subCountOf(p), q = intOf(p['qty']), lo = sc > 1 ? intOf(p['loose']) : 0;
    final n = (q > 0 ? q : 0), l = (lo > 0 ? lo : 0);
    if (n == 0 && l == 0) continue;
    final cost = _num(p['costPrice']);
    if (cost > 0) {
      value += n * cost + (l > 0 ? l * cost / sc : 0);
    } else {
      final v = (n * _num(p['price']) + (l > 0 ? l * _partPrice(p, sc) : 0)) / (1 + margin);
      value += v;
      guessed += v;
      noCost++;
    }
  }
  return (value: value, guessed: guessed, noCost: noCost);
}

/// A snapshot holds the cost of the items that had one, and the sale value of
/// all and of those.
CountCost snapCost(Map snap, double margin) {
  final rest = _num(snap['saleAll']) - _num(snap['saleCosted']);
  final guessed = rest > 0 ? rest / (1 + margin) : 0.0;
  return (value: _num(snap['cost']) + guessed, guessed: guessed, noCost: intOf(snap['noCost']));
}

/// The saved count nearest the end of [year] (15 December to 15 January): a
/// snapshot before a list. Null: none.
String? yearEndCount(int year, Iterable<Map> snaps, Iterable<Map> lists) {
  String? newest(Iterable<Map> all, String kind) {
    final near = [
      for (final x in all)
        if (str(x['date']).compareTo('$year-12-15') >= 0 && str(x['date']).compareTo('${year + 1}-01-15') <= 0) x
    ]..sort((a, b) => str(b['date']).compareTo(str(a['date'])));
    return near.isEmpty ? null : '$kind:${jsStr(near.first['id'])}';
  }

  return newest(snaps, 'snap') ?? newest(lists, 'list');
}
