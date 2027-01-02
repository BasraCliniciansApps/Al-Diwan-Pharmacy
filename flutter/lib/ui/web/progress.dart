// The web's progress signs (prog.js, style.css .hd-prog, #progChip, .kpi-ring,
// .sync-dot): the line under the header, the gold ring round the logo, the ring
// of a loading figure card and the dot. Green only for what is confirmed, red
// only for what failed; anything else just fades.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _gold = Color(0xFFF9A825), _green = Color(0xFF16A34A), _red = Color(0xFFDC2626), _orange = Color(0xFFEA580C);

enum OpEnd { ok, waiting, failed }

/// The last result; a new number is a new one.
final opResult = ValueNotifier<(int, OpEnd)>((0, OpEnd.ok));

void reportOp(OpEnd end) {
  opResult.value = (opResult.value.$1 + 1, end);
  if (end == OpEnd.ok) _buzz(HapticFeedback.lightImpact);
  if (end == OpEnd.failed) _buzz(HapticFeedback.heavyImpact);
}

/// A phone that cannot buzz, or a save with no screen behind it, is no error.
Future<void> _buzz(Future<void> Function() how) async {
  try {
    await how();
  } catch (_) {}
}

Color _endColor(OpEnd e) => e == OpEnd.ok ? _green : (e == OpEnd.failed ? _red : _orange);

/// Timing shared by the line and the ring, all on controllers (no timers): shown
/// after half a second, orange after 12 s, the result for two seconds.
abstract class _OpState<T extends StatefulWidget> extends State<T> with TickerProviderStateMixin {
  late final show = AnimationController(vsync: this, duration: const Duration(milliseconds: 500));
  late final slow = AnimationController(vsync: this, duration: const Duration(seconds: 12));
  late final done = AnimationController(vsync: this, duration: const Duration(milliseconds: 2050), value: 1);
  late final spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  OpEnd end = OpEnd.ok;
  bool _running = false;

  bool get running;

  void _result() {
    if (!mounted) return;
    end = opResult.value.$2;
    done.forward(from: 0);
    setState(() {});
  }

  void _sync() {
    if (running == _running) return;
    _running = running;
    if (_running) {
      done.value = 1;
      show.forward(from: 0);
      slow.forward(from: 0);
      spin.repeat();
    } else {
      show.value = 0;
      slow.value = 0;
      spin.stop();
    }
  }

  @override
  void initState() {
    super.initState();
    opResult.addListener(_result);
    _sync();
  }

  @override
  void didUpdateWidget(T old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    opResult.removeListener(_result);
    show.dispose();
    slow.dispose();
    done.dispose();
    spin.dispose();
    super.dispose();
  }

  Listenable get all => Listenable.merge([show, slow, done, spin]);
}

/// .hd-prog: 4 px over the header's bottom edge; it moves nothing.
class HdProgress extends StatefulWidget {
  const HdProgress({super.key, required this.running, this.offline = false});
  final bool running, offline;

  @override
  State<HdProgress> createState() => _HdProgressState();
}

class _HdProgressState extends _OpState<HdProgress> {
  @override
  bool get running => widget.running;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: all,
          builder: (context, _) {
            if (running) {
              return CustomPaint(
                key: const Key('progress'),
                size: const Size(double.infinity, 4),
                painter: _Line(spin.value, widget.offline || slow.isCompleted ? _orange : _gold),
              );
            }
            if (done.isCompleted) return const SizedBox(height: 4);
            final t = done.value;
            return Opacity(opacity: t < .7 ? 1 : (1 - t) / .3, child: Container(height: 4, color: _endColor(end)));
          },
        ),
      );
}

class _Line extends CustomPainter {
  _Line(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF1B2A4A));
    // from the right, there and back: hdInd
    final x = Curves.easeInOut.transform(t < .5 ? t * 2 : 2 - t * 2) * .68;
    canvas.drawRect(Rect.fromLTWH(size.width * (1 - x - .32), 0, size.width * .32, size.height), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Line old) => old.t != t || old.color != color;
}

/// #progChip: the ring round the logo; on success it turns into a gold point
/// and two waves go out from it.
class LogoRing extends StatefulWidget {
  const LogoRing({super.key, required this.running, this.offline = false, this.size = 50});
  final bool running, offline;
  final double size;

  @override
  State<LogoRing> createState() => _LogoRingState();
}

class _LogoRingState extends _OpState<LogoRing> {
  @override
  bool get running => widget.running;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: all,
          builder: (context, _) => CustomPaint(
            size: Size.square(widget.size),
            painter: _Ring(
              spin: running && show.isCompleted ? spin.value : null,
              color: widget.offline || slow.isCompleted ? _orange : _gold,
              done: running || done.isCompleted ? null : done.value * 2.05,
              end: end,
            ),
          ),
        ),
      );
}

class _Ring extends CustomPainter {
  _Ring({required this.spin, required this.color, required this.done, required this.end});
  final double? spin, done;
  final Color color;
  final OpEnd end;

  Paint _stroke(Color c, [double w = 3]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..color = c;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width * 19 / 44;
    final box = Rect.fromCircle(center: c, radius: r);
    if (spin != null) {
      canvas.drawCircle(c, r, _stroke(color.withValues(alpha: .2)));
      canvas.drawArc(box, spin! * 2 * pi - pi / 2, 2 * pi * .3, false, _stroke(color));
      return;
    }
    final s = done;
    if (s == null) return;
    if (end != OpEnd.ok) {
      if (s < 1.6) canvas.drawCircle(c, r, _stroke(_endColor(end).withValues(alpha: s < 1.2 ? 1 : (1.6 - s) / .4)));
      return;
    }
    // fills, shrinks, becomes a point, ripples twice (the web's timings)
    if (s < .3) {
      canvas.drawArc(box, -pi / 2, 2 * pi * (.3 + .7 * s / .3), false, _stroke(_gold));
    } else if (s < .7) {
      final k = (s - .3) / .4;
      canvas.drawCircle(c, r * (1 - .8 * k), _stroke(_gold.withValues(alpha: 1 - k), 3 * (1 - .8 * k)));
    }
    if (s > .55 && s < 1.8) {
      final k = (s - .55) / 1.25;
      final scale = k < .25 ? .2 + k / .25 * .95 : (k < .55 ? 1.15 - (k - .25) / .3 * .15 : 1 + (k - .55) / .45 * .8);
      final alpha = k < .25 ? k / .25 : (k < .55 ? 1.0 : 1 - (k - .55) / .45);
      canvas.drawCircle(c, 5.5 * scale, Paint()..color = _gold.withValues(alpha: alpha.clamp(0, 1)));
    }
    for (final start in const [.95, 1.2]) {
      final k = (s - start) / .85;
      if (k <= 0 || k >= 1) continue;
      final e = Curves.easeOut.transform(k);
      canvas.drawCircle(c, 5.5 * (1 + 6 * e), _stroke(_gold.withValues(alpha: .85 * (1 - e)), 2));
    }
  }

  @override
  bool shouldRepaint(_Ring old) => old.spin != spin || old.done != done || old.color != color || old.end != end;
}

/// .sync-dot. It pulses three times when it turns busy rather than for ever, so
/// a phone left offline is not animating all day.
class SyncDot extends StatefulWidget {
  const SyncDot({super.key, required this.color, this.pulse = false, this.waiting = false});
  final Color color;

  /// Sending now.
  final bool pulse;

  /// No network and something waits: the web's amber with a grey ring.
  final bool waiting;

  @override
  State<SyncDot> createState() => _SyncDotState();
}

class _SyncDotState extends State<SyncDot> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 3));

  @override
  void initState() {
    super.initState();
    if (widget.pulse) _c.forward();
  }

  @override
  void didUpdateWidget(SyncDot old) {
    super.didUpdateWidget(old);
    if (widget.pulse && !old.pulse) _c.forward(from: 0);
    if (!widget.pulse) _c.value = 0;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) => Opacity(
          opacity: 1 - .65 * sin(_c.value * 3 * pi).abs(),
          child: Container(
            key: const Key('syncDot'),
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: widget.color,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0xFF0F1C38), width: 2),
              boxShadow: widget.waiting ? const [BoxShadow(color: Color(0xFF94A3B8), spreadRadius: 2)] : null,
            ),
          ),
        ),
      );
}

/// .kpi-ring: a gold dash running round a card while its figure loads.
class CardRing extends StatefulWidget {
  const CardRing({super.key, required this.busy, required this.child, this.radius = 18});
  final bool busy;
  final double radius;
  final Widget child;

  @override
  State<CardRing> createState() => _CardRingState();
}

class _CardRingState extends State<CardRing> with TickerProviderStateMixin {
  late final _run = AnimationController(vsync: this, duration: const Duration(seconds: 1));
  late final _done = AnimationController(vsync: this, duration: const Duration(milliseconds: 800), value: 1);

  @override
  void initState() {
    super.initState();
    if (widget.busy) _run.repeat();
  }

  @override
  void didUpdateWidget(CardRing old) {
    super.didUpdateWidget(old);
    if (widget.busy == old.busy) return;
    if (widget.busy) {
      _run.repeat();
    } else {
      _run.stop();
      _done.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _run.dispose();
    _done.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: Listenable.merge([_run, _done]),
        child: widget.child,
        builder: (context, child) => CustomPaint(
          foregroundPainter: widget.busy ? _Card(widget.radius, _run.value, 1) : (_done.isCompleted ? null : _Card(widget.radius, null, _done.value < .6 ? 1 : (1 - _done.value) / .4)),
          child: child,
        ),
      );
}

class _Card extends CustomPainter {
  _Card(this.radius, this.t, this.alpha);
  final double radius, alpha;

  /// Null: the whole edge, on finishing.
  final double? t;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(.5), Radius.circular(radius)));
    Paint stroke(double a) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = _gold.withValues(alpha: a);
    if (t == null) {
      canvas.drawPath(path, stroke(alpha));
      return;
    }
    canvas.drawPath(path, stroke(.2));
    for (final m in path.computeMetrics()) {
      final from = t! * m.length, to = from + .26 * m.length;
      canvas.drawPath(m.extractPath(from, min(to, m.length)), stroke(1));
      if (to > m.length) canvas.drawPath(m.extractPath(0, to - m.length), stroke(1));
    }
  }

  @override
  bool shouldRepaint(_Card old) => old.t != t || old.alpha != alpha;
}
