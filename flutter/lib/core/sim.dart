// The statistics behind an item's estimate (expenses.js ndsRng … ndsPlan): a
// Poisson-Gamma model with over-dispersion, run with a fixed seed, so the same
// records give the same numbers as the web.
import 'dart:math' as math;

const _m32 = 0xFFFFFFFF;

int _imul(int a, int b) => ((a & 0xFFFF) * b + ((((a >> 16) & 0xFFFF) * b & 0xFFFF) << 16)) & _m32;

/// ndsRng (mulberry32).
double Function() seededRng(int seed) {
  var a = seed & _m32;
  return () {
    a = (a + 0x6D2B79F5) & _m32;
    var t = _imul(a ^ (a >> 15), 1 | a);
    t = ((t + _imul(t ^ (t >> 7), 61 | t)) & _m32) ^ t;
    return ((t ^ (t >> 14)) & _m32) / 4294967296;
  };
}

/// ndsSeed (FNV-1a over the UTF-16 units).
int seedOf(String s) {
  var h = 2166136261;
  for (var i = 0; i < s.length; i++) {
    h = _imul(h ^ s.codeUnitAt(i), 16777619);
  }
  return h;
}

double _norm(double Function() rng) {
  var u = 0.0;
  while (u == 0) {
    u = rng();
  }
  return math.sqrt(-2 * math.log(u)) * math.cos(2 * math.pi * rng());
}

double gammaDraw(double k, double Function() rng) {
  if (k < 1) {
    final g = gammaDraw(k + 1, rng);
    return g * math.pow(rng(), 1 / k);
  }
  final d = k - 1 / 3, c = 1 / math.sqrt(9 * d);
  for (;;) {
    double x, v;
    do {
      x = _norm(rng);
      v = 1 + c * x;
    } while (v <= 0);
    v = v * v * v;
    final u = rng();
    if (u < 1 - 0.0331 * x * x * x * x || math.log(u) < 0.5 * x * x + d * (1 - v + math.log(v))) return d * v;
  }
}

int poissonDraw(double m, double Function() rng) {
  if (m <= 0) return 0;
  if (m < 30) {
    final l = math.exp(-m);
    var k = 0, p = 1.0;
    do {
      k++;
      p *= rng();
    } while (p > l);
    return k - 1;
  }
  return math.max(0, (m + math.sqrt(m) * _norm(rng) + 0.5).floor());
}

double quantile(List<double> values, double p) {
  if (values.isEmpty) return 0;
  final a = [...values]..sort();
  return a[(p * (a.length - 1)).floor().clamp(0, a.length - 1)];
}

/// Kendall's rank test over values in time order: a trend worth the name at 90%.
({double tau, double z, bool sig})? kendall(List<double> v) {
  if (v.length < 5) return null;
  var s = 0.0;
  for (var i = 0; i < v.length; i++) {
    for (var j = i + 1; j < v.length; j++) {
      s += (v[j] - v[i]).sign;
    }
  }
  final n = v.length, tau = s / (n * (n - 1) / 2), z = 3 * tau * math.sqrt(n * (n - 1)) / math.sqrt(2 * (2 * n + 5));
  return (tau: tau, z: z, sig: z.abs() >= 1.645);
}

/// ndsModel: the daily rate's likely range.
class DemandModel {
  DemandModel({required int id, required this.used, required this.span, this.intervals = const []}) {
    var chi = 0.0;
    if (intervals.length >= 3) {
      final lam = intervals.fold(0.0, (a, x) => a + x.u) / intervals.fold(0, (a, x) => a + x.g);
      if (lam > 0) {
        chi = intervals.fold(0.0, (a, x) => a + math.pow(x.u - lam * x.g, 2) / (lam * x.g));
        phi = (chi / (intervals.length - 1)).clamp(1.0, 3.0);
      }
    }
    a = used / phi + 0.5;
    b = span / phi;
    final rng = seededRng(seedOf('lam$id|${_js(used)}|$span'));
    final ls = [for (var i = 0; i < 2000; i++) gammaDraw(a, rng) / b];
    lo = quantile(ls, 0.025);
    hi = quantile(ls, 0.975);
    mean = a / b;
    final rel = mean > 0 ? (hi - lo) / (2 * mean) : 9;
    reliability = rel < 0.3 ? 'عالية' : (rel < 0.6 ? 'متوسطة' : 'منخفضة');
  }

  final double used;
  final int span;
  final List<({double u, int g})> intervals;
  double phi = 2;
  late final double a, b, lo, hi, mean;
  late final String reliability;
}

/// A number written the way JavaScript writes it (the seed is made of it).
String _js(double v) => v == v.roundToDouble() ? '${v.toInt()}' : '$v';

class Batchlet {
  const Batchlet(this.expiryDays, this.boxes);
  final int expiryDays;
  final double boxes;
}

/// ndsPlan: a delivery of [q] packs on top of [s0]: when it runs out, and how
/// much of it will not sell before [expiryDays].
class Plan {
  Plan({required DemandModel model, required int id, required this.s0, required this.q, required String expiryMonth, int? expiryDays, double ahead = 0}) {
    const n = 3000;
    final rng = seededRng(seedOf('plan$id|${_js(q)}|$expiryMonth'));
    double draw(double units, double lam) => units > 0 ? math.min(3650, gammaDraw(math.max(1, units.ceil()).toDouble(), rng) / lam) : 0;
    final t0 = <double>[], t1 = <double>[], nd = <double>[], waste = <double>[], all = <double>[];
    final d = expiryDays;
    for (var i = 0; i < n; i++) {
      final lam = math.max(1e-9, gammaDraw(model.a, rng) / model.b);
      t0.add(draw(s0, lam));
      t1.add(draw(s0 + q, lam));
      if (d != null && d > 0 && q > 0) {
        final c = poissonDraw(lam * d, rng).toDouble();
        nd.add(c);
        waste.add(math.min(q, math.max(0, ahead + q - c)));
        all.add(draw(ahead + q, lam));
      }
    }
    List<double> three(List<double> v) => [quantile(v, 0.1), quantile(v, 0.5), quantile(v, 0.9)];
    runOut = three(t0);
    runOutAfter = three(t1);
    if (waste.isNotEmpty) {
      pWaste = waste.where((x) => x > 0).length / n;
      meanWaste = waste.fold(0.0, (a, x) => a + x) / n;
      safeQty = math.max(0, (quantile(nd, 0.1) - ahead).floor());
    }
  }
  final double s0, q;
  late final List<double> runOut, runOutAfter;
  double pWaste = 0, meanWaste = 0;
  int safeQty = 0;
}

/// Chance that demand over [days] is more than [stock].
double stockoutRisk(DemandModel m, double stock, int days) {
  if (days <= 0) return 0;
  final rng = seededRng(seedOf('risk|${_js(m.used)}|${m.span}|$days'));
  var over = 0;
  const n = 4000;
  for (var i = 0; i < n; i++) {
    if (poissonDraw(gammaDraw(m.a, rng) / m.b * days, rng) > stock) over++;
  }
  return over / n;
}

/// One way of forecasting next week from the weeks before it.
typedef Method = ({String name, double Function(List<double> past) next});

double _mean(List<double> v) => v.isEmpty ? 0 : v.fold(0.0, (a, b) => a + b) / v.length;

double _ses(List<double> p) {
  var s = p.first;
  for (final v in p.skip(1)) {
    s = 0.2 * v + 0.8 * s;
  }
  return s;
}

/// Croston with the Syntetos-Boylan correction.
double _sba(List<double> p) {
  double? z;
  var gap = 1.0, q = 1;
  for (final v in p) {
    if (v > 0) {
      if (z == null) {
        z = v;
        gap = q.toDouble();
      } else {
        z = 0.1 * v + 0.9 * z;
        gap = 0.1 * q + 0.9 * gap;
      }
      q = 1;
    } else {
      q++;
    }
  }
  return z == null ? 0 : 0.95 * z / gap;
}

final List<Method> forecastMethods = [
  (name: 'المتوسط المرجَّح بالأحدث', next: (p) {
    var sw = 0.0, sv = 0.0;
    for (var i = 0; i < p.length; i++) {
      final w = math.pow(0.5, (p.length - 1 - i) / 3).toDouble();
      sw += w;
      sv += w * p[i];
    }
    return sv / sw;
  }),
  (name: 'متوسط 4 أسابيع', next: (p) => _mean(p.sublist(math.max(0, p.length - 4)))),
  (name: 'التمهيد الأسّي', next: _ses),
  (name: 'كروستون (SBA)', next: _sba),
];

/// Rolling-origin test: each week forecast from the weeks before it only.
class Accuracy {
  Accuracy(this.name, this.mae, this.bias, this.mase, this.forecasts);
  final String name;
  final double mae, bias;

  /// Error against "next week equals this week": under 1 is better than that.
  final double? mase;
  final List<double> forecasts;
}

/// Best first; empty under 8 weeks or with nothing sold.
List<Accuracy> backtest(List<double> weeks) {
  const warm = 4;
  if (weeks.length < 8 || weeks.every((v) => v == 0)) return const [];
  final naive = _mean([for (var t = warm; t < weeks.length; t++) (weeks[t] - weeks[t - 1]).abs()]);
  final out = [
    for (final m in forecastMethods)
      () {
        final f = [for (var t = warm; t < weeks.length; t++) m.next(weeks.sublist(0, t))];
        final e = [for (var i = 0; i < f.length; i++) f[i] - weeks[warm + i]];
        final mae = _mean([for (final x in e) x.abs()]);
        return Accuracy(m.name, mae, _mean(e), naive > 0 ? mae / naive : null, f);
      }()
  ]..sort((a, b) => a.mae.compareTo(b.mae));
  return out;
}

/// The stock left after each of [days], 10th, 50th and 90th of the chances.
List<({int day, double lo, double mid, double hi})> projection(DemandModel m, double stock, List<int> days) {
  final rng = seededRng(seedOf('proj|${_js(m.used)}|${m.span}|${_js(stock)}'));
  final rates = [for (var i = 0; i < 1500; i++) gammaDraw(m.a, rng) / m.b];
  final used = List<double>.filled(rates.length, 0);
  var last = 0;
  return [
    for (final d in days)
      () {
        // demand adds up: each step draws only its own days
        for (var i = 0; i < rates.length; i++) {
          used[i] += poissonDraw(rates[i] * (d - last), rng);
        }
        last = d;
        final left = [for (final u in used) math.max(0.0, stock - u)];
        return (day: d, lo: quantile(left, 0.1), mid: quantile(left, 0.5), hi: quantile(left, 0.9));
      }()
  ];
}
