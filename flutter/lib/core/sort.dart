// data.js SORTS. Arabic collation is approximated by comparing normSearch values.
import 'js.dart';
import 'search.dart';
import 'stock.dart';

double _sn(Object? v) => floatOf(v);
int _cmp(Object? a, Object? b) => _sn(a).compareTo(_sn(b));
int _alpha(Map a, Map b) => normSearch(str(a['name'])).compareTo(normSearch(str(b['name'])));
String _exp(Map p) {
  final d = getProductExpiryDates(p);
  return d.isEmpty ? '9999' : d.first;
}

final Map<String, ({String title, int Function(Map, Map) cmp})> sorts = {
  'alpha': (title: 'أبجدي (أ - ي)', cmp: _alpha),
  'alphaR': (title: 'أبجدي عكسي (ي - أ)', cmp: (a, b) => _alpha(b, a)),
  'newest': (title: 'الأحدث إضافة', cmp: (a, b) => _cmp(b['id'], a['id'])),
  'oldest': (title: 'الأقدم إضافة', cmp: (a, b) => _cmp(a['id'], b['id'])),
  'modified': (title: 'الأحدث تعديلاً', cmp: (a, b) {
    final c = _cmp(b['mt'], a['mt']);
    return c != 0 ? c : _cmp(b['id'], a['id']);
  }),
  'qtyLow': (title: 'الأقل كمية', cmp: (a, b) => _cmp(a['qty'], b['qty'])),
  'qtyHigh': (title: 'الأكثر كمية', cmp: (a, b) => _cmp(b['qty'], a['qty'])),
  'priceHigh': (title: 'الأعلى سعراً', cmp: (a, b) => _cmp(b['price'], a['price'])),
  'priceLow': (title: 'الأقل سعراً', cmp: (a, b) => _cmp(a['price'], b['price'])),
  'expiry': (title: 'الأقرب نفاذاً', cmp: (a, b) => _exp(a).compareTo(_exp(b))),
};

const sortGroups = [
  ('الاسم', ['alpha', 'alphaR']),
  ('التاريخ', ['newest', 'oldest', 'modified']),
  ('الكمية', ['qtyLow', 'qtyHigh']),
  ('السعر', ['priceHigh', 'priceLow']),
  ('الصلاحية', ['expiry']),
];
