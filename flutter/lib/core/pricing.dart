// Port of data.js: pricing by the syndicate letter, markup and part prices.
import 'js.dart';
import 'stock.dart';

Json defaultPricing() => {
      'rate': 1500,
      'bookNo': '1181',
      'bookDate': '2019-07-29',
      'round': 250,
      'boundary': 'upper',
      'brackets': [
        {'max': 5, 'pct': 40},
        {'max': 15, 'pct': 30},
        {'max': 25, 'pct': 20},
        {'max': 50, 'pct': 15},
        {'max': null, 'pct': 10},
      ],
    };

Json normPricingCfg(Object? c) {
  final out = defaultPricing();
  if (c is! Map) return out;
  if (numberAt(c, 'rate') > 0) out['rate'] = tidy(numberOf(c['rate']));
  if (c['bookNo'] is String) out['bookNo'] = c['bookNo'];
  if (c['bookDate'] is String) out['bookDate'] = c['bookDate'];
  if (numberAt(c, 'round') >= 0) out['round'] = tidy(numberOf(c['round']));
  if (c['boundary'] == 'lower' || c['boundary'] == 'upper') out['boundary'] = c['boundary'];
  final br = c['brackets'];
  if (br is List && br.length >= 2) {
    final b = <Json>[];
    for (var k = 0; k < br.length; k++) {
      final x = br[k] is Map ? br[k] as Map : const {};
      final max = k == br.length - 1 ? null : numberAt(x, 'max');
      final pct = numberAt(x, 'pct');
      b.add({'max': max == null ? null : tidy(max), 'pct': tidy(pct)});
    }
    var ok = true;
    for (var k = 0; k < b.length; k++) {
      if (!((b[k]['pct'] as num) >= 0)) ok = false;
      if (k == b.length - 1) continue;
      final m = b[k]['max'] as num;
      if (!(m > 0 && (k == 0 || m > (b[k - 1]['max'] as num)))) ok = false;
    }
    if (ok) out['brackets'] = b;
  }
  return out;
}

num _withStep(double cost, double price, num step) {
  if (step <= 0) return tidy(price);
  var p = jsRound(price / step) * step;
  if (p <= cost) p = ((cost / step).floor() + 1) * step; // never below cost
  return tidy(p);
}

/// {usd, pct, price} or null without a cost.
Json? syndCalc(Object? costValue, Json cfg) {
  final cost = num0(costValue);
  if (!(cost > 0)) return null;
  final usd = cost / (cfg['rate'] as num);
  final u2 = jsRound(usd * 100) / 100;
  final brackets = (cfg['brackets'] as List).cast<Map>();
  final br = brackets.firstWhere(
    (b) =>
        b['max'] == null ||
        (cfg['boundary'] == 'lower' ? u2 <= (b['max'] as num) : u2 < (b['max'] as num)),
    orElse: () => brackets.last,
  );
  final pct = br['pct'] as num;
  final price = _withStep(cost, cost * (1 + pct / 100), (cfg['round'] as num?) ?? 0);
  return {'usd': usd, 'pct': pct, 'price': price};
}

num markupCalc(Object? costValue, Object? pctValue, Json cfg) {
  final cost = num0(costValue);
  final pct = numberOf(pctValue);
  if (!(cost > 0) || !(pct >= 0)) return 0;
  return _withStep(cost, cost * (1 + pct / 100), (cfg['round'] as num?) ?? 0);
}

const int subRound = 250;

/// Automatic part price: pack price / parts, rounded up to 250.
num subPriceCalc(Object? price, Object? cnt) {
  final p = floatOf(price);
  final c = intOf(cnt);
  return c > 1 && p > 0 ? (p / c / subRound).ceil() * subRound : 0;
}

num subPriceOf(Map p) {
  final sp = parseFloatJs(p['subPrice']);
  if (sp > 0) return tidy(sp);
  return hasRetail(p) ? jsRound(floatOf(p['price']) / subCountOf(p)) : 0;
}

/// true/false, or null when no mark was recorded.
bool? subManualState(Map p) {
  final m = p['subManual'];
  if (m == true) return true;
  if (m is num && m > 0) return m == floatOf(p['price']);
  return m == null ? null : false;
}

/// Part price of a batch that has its own pack price.
num btPartPrice(Map p, Object? prValue) {
  final sc = btSc(p);
  final sp = floatOf(p['subPrice']);
  final pr = numberOf(prValue);
  if (!(pr > 0)) return subPriceOf(p);
  if (sp > 0) {
    final ms = subManualState(p);
    final pk = floatOf(p['price']);
    final auto = sp == subPriceCalc(pk, sc) || sp == jsRound(pk / sc);
    if (ms ?? !auto) return tidy(sp);
  }
  return subPriceCalc(pr, sc);
}
