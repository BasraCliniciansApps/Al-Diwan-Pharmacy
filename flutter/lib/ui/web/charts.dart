// The item page's drawings: thin marks, one axis, recessive grid, and a value
// on touch. Colours checked for colour-blind separation.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/js.dart';
import 'css.dart';

const chartTeal = Color(0xFF00897B), chartAmber = Color(0xFFB45309), chartBlue = Color(0xFF4A5FC1), chartRed = Color(0xFFB91C1C);
const _grid = Color(0xFFE2E8F0), _axis = Color(0xFF94A3B8), _ink = Color(0xFF64748B), _navy = Color(0xFF0F1C38);

String chartNum(double v) => fmtNum(v >= 10 ? v.round() : (v * 10).round() / 10);

double _top(double raw) {
  final r = math.max(1.0, raw), mag = math.pow(10, (math.log(r) / math.ln10).floor()).toDouble();
  for (final k in [1, 2, 2.5, 5, 10]) {
    if (k * mag >= r * 1.05) return k * mag;
  }
  return r * 1.1;
}

void _text(Canvas c, String s, Offset at, {Color color = _ink, double size = 10, FontWeight w = FontWeight.w400, int align = 0}) {
  final p = TextPainter(text: TextSpan(text: s, style: css(size, w, color, size * 1.4)), textDirection: TextDirection.rtl)..layout();
  p.paint(c, Offset(at.dx - (align == 0 ? p.width / 2 : (align < 0 ? 0 : p.width)), at.dy));
}

void _dash(Canvas c, Offset a, Offset b, Paint p) {
  final len = (b - a).distance;
  if (len == 0) return;
  final dir = (b - a) / len;
  for (var d = 0.0; d < len; d += 8) {
    c.drawLine(a + dir * d, a + dir * math.min(len, d + 5), p);
  }
}

Paint _line(Color c, [double w = 2]) => Paint()
  ..color = c
  ..strokeWidth = w
  ..style = PaintingStyle.stroke
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

const _l = 34.0, _r = 10.0, _t = 14.0, _b = 24.0;

double _yOf(Size s, double v, double top) => _t + (1 - v / top) * (s.height - _t - _b);

void _frame(Canvas c, Size s, double top) {
  for (final q in [0.0, .5, 1.0]) {
    final y = _yOf(s, top * q, top);
    c.drawLine(Offset(_l, y), Offset(s.width - _r, y), _line(q == 0 ? _axis : _grid, 1));
    _text(c, chartNum(top * q), Offset(_l - 6, y - 7), align: 1);
  }
}

/// A chart that answers a touch: [tips] has one line for each of its x places.
class TouchChart extends StatefulWidget {
  const TouchChart({super.key, required this.paint, required this.tips, this.height = 190, this.legend = const []});
  final CustomPainter Function(int? on) paint;
  final List<String> tips;
  final double height;
  final List<(Color, String)> legend;
  @override
  State<TouchChart> createState() => _TouchChartState();
}

class _TouchChartState extends State<TouchChart> {
  int? _on;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, box) {
          void at(Offset o) {
            final n = widget.tips.length;
            if (n > 0) setState(() => _on = ((o.dx - _l) / (box.maxWidth - _l - _r) * n).floor().clamp(0, n - 1));
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => at(d.localPosition),
            onHorizontalDragUpdate: (d) => at(d.localPosition),
            child: SizedBox(height: widget.height, width: box.maxWidth, child: CustomPaint(painter: widget.paint(_on))),
          );
        }),
        SizedBox(height: 22, child: Text(_on != null && _on! < widget.tips.length ? widget.tips[_on!] : 'المس الرسم لعرض القيم', textAlign: TextAlign.center, style: css(11.5, _on == null ? FontWeight.w400 : FontWeight.w800, _on == null ? _axis : _navy, 20))),
        if (widget.legend.isNotEmpty) Legend(widget.legend),
      ]);
}

class Legend extends StatelessWidget {
  const Legend(this.items, {super.key});
  final List<(Color, String)> items;
  @override
  Widget build(BuildContext context) => Wrap(alignment: WrapAlignment.center, spacing: 12, runSpacing: 2, children: [
        for (final (c, t) in items)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 5),
            Text(t, style: css(11, FontWeight.w400, _ink, 18)),
          ]),
      ]);
}

/// Columns (time runs left to right) with the estimated average and its band.
class Columns extends CustomPainter {
  Columns(this.values, this.labels, {this.avg, this.band, this.line, this.on});
  final List<double> values;
  final List<String> labels;
  final double? avg;
  final (double, double)? band;
  final List<double?>? line; // a forecast over the same places
  final int? on;

  @override
  void paint(Canvas c, Size s) {
    final n = values.length;
    if (n == 0) return;
    final top = _top([...values, avg ?? 0, band?.$2 ?? 0, for (final v in line ?? const <double?>[]) v ?? 0].reduce(math.max));
    _frame(c, s, top);
    final w = (s.width - _l - _r) / n, bw = math.min(22.0, w * .62);
    double x(int i) => _l + (i + .5) * w;
    if (band != null) c.drawRect(Rect.fromLTRB(_l, _yOf(s, band!.$2, top), s.width - _r, _yOf(s, band!.$1, top)), Paint()..color = chartAmber.withValues(alpha: .10));
    final every = math.max(1, (n / 6).ceil());
    for (var i = 0; i < n; i++) {
      final y = _yOf(s, values[i], top), base = _yOf(s, 0, top);
      if (values[i] > 0) c.drawRRect(RRect.fromRectAndCorners(Rect.fromLTRB(x(i) - bw / 2, y, x(i) + bw / 2, base), topLeft: const Radius.circular(4), topRight: const Radius.circular(4)), Paint()..color = chartTeal.withValues(alpha: on == null || on == i ? 1 : .35));
      if ((n - 1 - i) % every == 0) _text(c, labels[i], Offset(x(i), s.height - _b + 6), size: 9.5);
    }
    if (avg != null) _dash(c, Offset(_l, _yOf(s, avg!, top)), Offset(s.width - _r, _yOf(s, avg!, top)), _line(chartAmber, 1.8));
    if (line != null) {
      Offset? last;
      for (var i = 0; i < n; i++) {
        final v = line![i];
        if (v == null) continue;
        final p = Offset(x(i), _yOf(s, v, top));
        if (last != null) c.drawLine(last, p, _line(chartBlue));
        c.drawCircle(p, 4, Paint()..color = Colors.white);
        c.drawCircle(p, 3, Paint()..color = chartBlue);
        last = p;
      }
    }
  }

  @override
  bool shouldRepaint(Columns old) => old.on != on || old.values != values;
}

/// A line over days with an optional band round it (the stock, past or ahead).
class Area extends CustomPainter {
  Area(this.points, {required this.color, this.band = const [], this.bars = const [], this.marks = const [], required this.xLabels, this.on, this.picks = const []});
  final List<(double, double)> points;
  final List<(double, double, double)> band; // x, low, high
  final List<(double, double)> bars; // what came in
  final List<(double, Color)> marks; // levels across
  final List<(double, String)> xLabels;
  final List<double> picks; // x of each touch place
  final Color color;
  final int? on;

  @override
  void paint(Canvas c, Size s) {
    if (points.isEmpty) return;
    final xMax = math.max(1.0, [for (final p in points) p.$1, for (final p in bars) p.$1].reduce(math.max));
    final top = _top([for (final p in points) p.$2, for (final p in band) p.$3, for (final p in bars) p.$2, for (final m in marks) m.$1].reduce(math.max));
    _frame(c, s, top);
    double x(double v) => _l + 4 + v / xMax * (s.width - _l - _r - 8);
    for (final (bx, v) in bars) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x(bx) - 3.5, _yOf(s, v, top), x(bx) + 3.5, _yOf(s, 0, top)), const Radius.circular(2)), Paint()..color = const Color(0xFFCBD5E1));
    }
    if (band.isNotEmpty) {
      final path = Path()..moveTo(x(band.first.$1), _yOf(s, band.first.$3, top));
      for (final b in band) {
        path.lineTo(x(b.$1), _yOf(s, b.$3, top));
      }
      for (final b in band.reversed) {
        path.lineTo(x(b.$1), _yOf(s, b.$2, top));
      }
      c.drawPath(path..close(), Paint()..color = color.withValues(alpha: .15));
    }
    for (final (v, col) in marks) {
      _dash(c, Offset(_l, _yOf(s, v, top)), Offset(s.width - _r, _yOf(s, v, top)), _line(col, 1.5));
    }
    final line = Path()..moveTo(x(points.first.$1), _yOf(s, points.first.$2, top));
    for (final p in points.skip(1)) {
      line.lineTo(x(p.$1), _yOf(s, p.$2, top));
    }
    c.drawPath(line, _line(color));
    for (final (v, label) in xLabels) {
      _text(c, label, Offset(x(v).clamp(_l + 14, s.width - _r - 14), s.height - _b + 6), size: 9.5);
    }
    if (on != null && on! < picks.length) {
      c.drawLine(Offset(x(picks[on!]), _t), Offset(x(picks[on!]), _yOf(s, 0, top)), _line(_navy, 1));
    }
  }

  @override
  bool shouldRepaint(Area old) => old.on != on || old.points != points;
}

/// Where the stock stands among safety stock, reorder point and target.
class Gauge extends StatelessWidget {
  const Gauge({super.key, required this.pos, required this.ss, required this.rop, required this.tgt});
  final double pos, ss, rop, tgt;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(height: 62, child: CustomPaint(painter: _GaugePaint(pos, ss, rop, tgt))),
        Legend([(chartRed, 'أمان ${chartNum(ss)}'), (chartAmber, 'نقطة الطلب ${chartNum(rop)}'), (chartTeal, 'الهدف ${chartNum(tgt)}'), (_navy, 'المتوفر ${chartNum(pos)}')]),
      ]);
}

class _GaugePaint extends CustomPainter {
  _GaugePaint(this.pos, this.ss, this.rop, this.tgt);
  final double pos, ss, rop, tgt;
  @override
  void paint(Canvas c, Size s) {
    final top = math.max(1.0, math.max(pos, tgt) * 1.25);
    double x(double v) => (v / top).clamp(0.0, 1.0) * s.width; // grows left to right
    const y = 26.0, h = 16.0;
    void zone(double a, double b, Color col) {
      if (x(b) - x(a) > 2) c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x(a) + 1, y, x(b) - 1, y + h), const Radius.circular(4)), Paint()..color = col.withValues(alpha: .28));
    }

    zone(0, ss, chartRed);
    zone(ss, rop, chartAmber);
    zone(rop, tgt, chartTeal);
    zone(tgt, top, _axis);
    final px = x(pos).clamp(3.0, s.width - 3);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(px - 2.5, y - 7, 5, h + 14), const Radius.circular(3)), Paint()..color = _navy);
    _text(c, chartNum(pos), Offset(px.clamp(14.0, s.width - 14), 0), color: _navy, size: 13, w: FontWeight.w800);
  }

  @override
  bool shouldRepaint(_GaugePaint o) => o.pos != pos || o.tgt != tgt;
}

/// The demand's shape: how often it sells against how much the size varies.
class Quadrant extends CustomPainter {
  Quadrant(this.adi, this.cv2);
  final double adi, cv2;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    double x(double a) => ((a - 1) / (2 * (1.32 - 1))).clamp(0.02, .98) * w;
    double y(double v) => h - (v / (2 * .49)).clamp(0.02, .98) * h;
    final names = [('منتظم', .25, .75), ('متقطع', .75, .75), ('متذبذب', .25, .25), ('كتلي', .75, .25)];
    final now = adi < 1.32 ? (cv2 < .49 ? 0 : 2) : (cv2 < .49 ? 1 : 3);
    for (var i = 0; i < 4; i++) {
      final at = Rect.fromCenter(center: Offset(w * names[i].$2, h * names[i].$3), width: w / 2 - 3, height: h / 2 - 3);
      c.drawRRect(RRect.fromRectAndRadius(at, const Radius.circular(8)), Paint()..color = i == now ? chartTeal.withValues(alpha: .16) : const Color(0xFFF1F5F9));
      _text(c, names[i].$1, Offset(at.center.dx, at.center.dy - 9), color: i == now ? _navy : _ink, size: 12, w: i == now ? FontWeight.w800 : FontWeight.w400);
    }
    c.drawCircle(Offset(x(adi), y(cv2)), 7, Paint()..color = Colors.white);
    c.drawCircle(Offset(x(adi), y(cv2)), 5, Paint()..color = _navy);
  }

  @override
  bool shouldRepaint(Quadrant o) => o.adi != adi || o.cv2 != cv2;
}
