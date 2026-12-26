// Port of scanner.js discount limit and calculator.
import 'dart:math';

import 'js.dart';

const Json scanDefaults = {
  'on': true,
  'posCount': false,
  'mode': 'safe',
  'margin': 5,
  'step': 5,
  'show': {'price': true, 'cost': true, 'margin': true, 'expiry': true, 'del': true, 'calc': true, 'limit': true},
};

Json scanCfg(Object? c) {
  final m = c is Map ? c : const {};
  return {
    ...scanDefaults,
    for (final e in m.entries) '${e.key}': e.value,
    'show': {
      ...(scanDefaults['show'] as Map),
      if (m['show'] is Map) ...(m['show'] as Map),
    },
  };
}

double? scExact(Map p) {
  final pr = num0(p['price']);
  final c = num0(p['costPrice']);
  return pr > 0 && c > 0 ? max(0.0, (pr - c) / pr * 100) : null;
}

/// null = no cost, keep the stored value.
num? scLimitFor(Map p, Json cfg) {
  final ex = scExact(p);
  if (ex == null) return null;
  if (cfg['mode'] == 'exact') return tidy((ex * 10).floor() / 10);
  var st = num0(cfg['step']);
  if (st == 0) st = 5;
  st = max(1.0, st);
  return tidy(max(0, ((ex - num0(cfg['margin'])) / st).floor() * st));
}

class DiscountResult {
  DiscountResult(this.cls, this.msg, this.pct, this.fin, this.line, this.details);
  final String cls; // ok | mid | bad
  final String msg;
  final double pct;
  final double fin;
  final String line;
  final List<String> details;
}

double _round1(double d) => jsRound(d * 10) / 10;

/// [fromPct] true: [value] is the discount percent, else the final price.
/// [lastCost] is used by the owner when the card has no cost.
DiscountResult? scCalc(Map p, {required bool fromPct, required String value, required bool owner, required Json cfg, double lastCost = 0}) {
  final price = num0(p['price']);
  if (!(price > 0)) return null;
  double d, fin;
  final v = parseFloatJs(value);
  if (!(v >= 0)) return null;
  if (fromPct) {
    d = v;
    fin = price * (1 - d / 100);
  } else {
    fin = v;
    d = (price - fin) / price * 100;
  }
  var cls = 'ok', msg = '';
  final det = <String>[];
  if (owner) {
    var cost = num0(p['costPrice']);
    if (cost == 0) cost = lastCost;
    final lim = scLimitFor(p, cfg);
    if (cost > 0) {
      final pf = fin - cost;
      final pp = fin > 0 ? pf / fin * 100 : -100.0;
      if (pf < 0) {
        cls = 'bad';
        msg = '🔴 خسارة';
      } else if (pp < num0(cfg['margin'])) {
        cls = 'mid';
        msg = '🟡 هامش ضعيف';
      } else {
        cls = 'ok';
        msg = '🟢 رابح';
      }
      det.add('ربحك بعد الخصم: ${fmtNum(pf)} د.ع (${pp.toStringAsFixed(1)}٪)');
    } else {
      cls = 'mid';
      msg = '⚪ لا توجد كلفة';
    }
    if (lim != null && d > lim) det.add('أعلى من حد البائعين (${jsStr(lim)}٪)');
  } else {
    final raw = p['dlim'];
    final lim = raw != null && raw != '' ? numberOf(raw) : null;
    if (lim == null) {
      cls = 'mid';
      msg = '⚪ حد الخصم غير محسوب';
    } else if (lim <= 0) {
      cls = 'bad';
      msg = '🔴 لا يسمح بخصم';
    } else if (d <= lim + 1e-9) {
      cls = 'ok';
      msg = '🟢 آمن';
    } else {
      cls = 'bad';
      msg = cfg['mode'] == 'safe' ? '🔴 يتجاوز الحد الآمن' : '🔴 خسارة';
    }
  }
  final line = 'خصم ${jsStr(_round1(d))}٪ ← ${fmtNum(jsRound(fin))} د.ع';
  return DiscountResult(cls, msg, d, fin, line, det);
}
