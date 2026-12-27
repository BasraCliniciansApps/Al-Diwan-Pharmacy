// The thermal receipt: style.css `.rc`, one pixel per printer dot, then the
// web's pvThermalOf threshold (black below luma 170).
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../core/print/document.dart';
import '../../core/print/words.dart';
import 'canvas.dart';

const logoAsset = 'assets/images/logo.jpg';
const _black = Color(0xFF000000);

double _luma(Uint8List p, int i) => p[i] * 0.299 + p[i + 1] * 0.587 + p[i + 2] * 0.114;

/// rcLogo (Floyd-Steinberg) and rcLogoClear (Otsu, the lighter ink): 96 dots.
Uint8List ditherLogo(Uint8List rgba, {required bool clear}) {
  const s = 96, n = s * s;
  final g = Float64List(n);
  var sum = 0.0;
  for (var i = 0; i < n; i++) {
    g[i] = _luma(rgba, i * 4);
    if (clear) g[i] = g[i].roundToDouble();
    sum += g[i];
  }
  if (clear) {
    final hist = List.filled(256, 0);
    for (final v in g) {
      hist[v.toInt()]++;
    }
    var wB = 0, sB = 0.0, best = 0.0, th = 128;
    for (var t = 0; t < 256; t++) {
      wB += hist[t];
      if (wB == 0) continue;
      final wF = n - wB;
      if (wF == 0) break;
      sB += t * hist[t];
      final mB = sB / wB, mF = (sum - sB) / wF, v = wB * wF * (mB - mF) * (mB - mF);
      if (v > best) {
        best = v;
        th = t;
      }
    }
    final dark = sum / n < 128;
    for (var i = 0; i < n; i++) {
      g[i] = (dark ? g[i] > th : g[i] <= th) ? 0 : 255;
    }
  } else {
    for (var y = 0; y < s; y++) {
      for (var x = 0; x < s; x++) {
        final i = y * s + x, o = g[i], v = o < 128 ? 0.0 : 255.0, e = o - v;
        g[i] = v;
        if (x + 1 < s) g[i + 1] += e * 7 / 16;
        if (y + 1 < s) {
          if (x > 0) g[i + s - 1] += e * 3 / 16;
          g[i + s] += e * 5 / 16;
          if (x + 1 < s) g[i + s + 1] += e / 16;
        }
      }
    }
  }
  final out = Uint8List(n * 4);
  for (var i = 0; i < n; i++) {
    final v = g[i] > 127 ? 255 : 0;
    out.fillRange(i * 4, i * 4 + 3, v);
    out[i * 4 + 3] = 255;
  }
  return out;
}

class Receipt {
  const Receipt(this.raster, this.bars, this.clipped);

  /// Exactly the print area: 384 or 576 wide, black and white only.
  final Raster raster;

  /// Where the barcode was painted, and the width of one module.
  final ({int left, int top, int height, int module})? bars;
  final List<String> clipped;
}

Future<Receipt> paintReceipt(List<Block> doc, {required int width, required bool clear, required ui.Image logo}) async {
  final small = width < 500;
  final s = Sheet(width.toDouble());
  final c = s.canvas;
  const pad = 12.0;
  final w = width - 2 * pad, right = width - pad;
  s.y = 16;
  ({int left, int top, int height, int module})? bars;
  TextSpan span(String t, TextStyle st) => TextSpan(text: t, style: st);

  // label on the right, value on the left (which may wrap)
  void row(String label, String value, TextStyle ls, TextStyle vs, {double inset = 0}) {
    final l = s.text(span(label, ls), width: w * .6, shrink: true);
    final room = w - inset - l.width - 12;
    final v = s.text(span(value, vs), width: room, shrink: true, align: TextAlign.left);
    final base = [l.computeDistanceToActualBaseline(TextBaseline.alphabetic), v.computeDistanceToActualBaseline(TextBaseline.alphabetic)];
    final top = base[0] > base[1] ? base[0] : base[1];
    final lh = l.height + top - base[0], vh = v.height + top - base[1];
    s.put(l, right - inset - l.width, s.y + top - base[0]);
    s.put(v, pad, s.y + top - base[1]);
    s.y += lh > vh ? lh : vh;
  }

  for (var i = 0; i < doc.length; i++) {
    final b = doc[i];
    switch (b.kind) {
      case 'logo':
        final x = ((width - 96) / 2).roundToDouble();
        c.drawImage(logo, Offset(x, s.y), Paint()..filterQuality = FilterQuality.none);
        // the web's inline picture leaves the line's descent under it (.rc-hd img), then .rc-shop's 4px
        s.y += 96 + 9 + 4;
      case 'shop':
        s.line(b.cell(0), ink(34, FontWeight.w800), x: pad);
      case 'addr' || 'contact':
        s.line(b.cell(0), ink(clear ? (small ? 19 : 22) : (small ? 17 : 20), clear ? FontWeight.w700 : FontWeight.w400), x: pad);
        if (b.kind == 'contact') s.y += 2;
      case 'line':
        s.y += 10;
        s.rule(pad, right, s.y, thickness: clear ? 3 : 2, dash: 7, gap: 4);
        s.y += (clear ? 3 : 2) + 10;
      case 'title':
        s.line(b.cell(0), ink(28, FontWeight.w800), x: pad);
      case 'cancelled':
        s.y += 8;
        final top = s.y;
        s.y += 5;
        s.line(b.cell(0), ink(30, FontWeight.w800), x: pad + 24);
        s.y += 5;
        c.drawRect(Rect.fromLTRB(pad + 25.5, top + 1.5, right - 25.5, s.y - 1.5), Paint()..color = _black..style = PaintingStyle.stroke..strokeWidth = 3);
      case 'row':
        row(b.cell(0), b.cell(1), ink(22, b.bold ? FontWeight.w800 : (clear ? FontWeight.w700 : FontWeight.w400)), ink(22, b.bold ? FontWeight.w800 : FontWeight.w700));
      case 'item':
        s.y += 6;
        final n = s.text(span(b.cell(0), ink(23, FontWeight.w700)), width: 60, shrink: true);
        final indent = n.width > 32 ? n.width : 32.0;
        // a shrink-wrapped box against the number, aligned by its own direction
        final dir = directionOf(b.cell(1));
        final name = s.text(span(unbroken(b.cell(1)), ink(23, FontWeight.w700)), width: w - indent - 8, shrink: true, direction: dir, align: TextAlign.start);
        final nh = name.height;
        // a name that wraps fills the box: a Latin one then starts at its left edge
        final full = dir == TextDirection.ltr && name.computeLineMetrics().length > 1;
        s.put(n, right - n.width, s.y);
        s.put(name, full ? pad : right - indent - 8 - name.width, s.y);
        s.y += nh;
      case 'exp':
        final size = clear ? 21.0 : 18.0;
        s.line(b.cell(0), ink(size, clear ? FontWeight.w700 : FontWeight.w400), x: pad, w: w - size * 1.9, align: TextAlign.right);
      case 'qp':
        row(b.cell(0), b.cell(1), ink(22, clear ? FontWeight.w700 : FontWeight.w400), ink(22, FontWeight.w800), inset: 42);
        s.y += 6;
        if (i + 1 < doc.length && doc[i + 1].kind == 'item') s.rule(pad, right, s.y, dash: 2, gap: 2);
        s.y += 1;
      case 'total':
        s.y += 10;
        s.rule(pad, right, s.y);
        s.rule(pad, right, s.y + 2);
        s.y += 3 + 8;
        row(b.cell(0), b.cell(1), ink(32, FontWeight.w800), ink(32, FontWeight.w800));
        s.y += 8;
        s.rule(pad, right, s.y);
        s.rule(pad, right, s.y + 2);
        s.y += 3 + 6;
      case 'words':
        // the web's margins fold into one: the total's 6 below already holds it
        if (i == 0 || doc[i - 1].kind != 'total') s.y += 6;
        s.line(b.cell(0), ink(clear ? 22 : 19, clear ? FontWeight.w700 : FontWeight.w400), x: pad);
      case 'notes':
        final size = clear ? 22.0 : 20.0;
        final at = b.cell(0).indexOf(':') + 1;
        final p = s.text(
            TextSpan(children: [span(b.cell(0).substring(0, at), ink(size, FontWeight.w800)), span(b.cell(0).substring(at), ink(size, clear ? FontWeight.w700 : FontWeight.w400))]),
            width: w);
        s.y += s.put(p, pad, s.y);
      case 'ret':
        if (i == 0 || doc[i - 1].kind != 'line') s.y += 4;   // folded into the rule's margin
        s.line(b.cell(0), ink(19, clear ? FontWeight.w700 : FontWeight.w400), x: pad);
      case 'thanks':
        if (i == 0 || doc[i - 1].kind != 'line') s.y += 8;
        s.line(b.cell(0), ink(clear ? 24 : 22, FontWeight.w700), x: pad);
      case 'barcode':
        s.y += 12;
        final bits = code128Bits(b.cell(0));
        final total = bits.length + barcodeQuiet * 2;
        var module = (width - 64) ~/ total;
        if (module < 1) module = 1;
        final left = ((width - total * module) / 2).floorToDouble(), top = s.y.roundToDouble();
        final paint = Paint()..color = _black..isAntiAlias = false;
        for (var k = 0; k < bits.length; k++) {
          if (bits[k] == '1') c.drawRect(Rect.fromLTWH(left + (barcodeQuiet + k) * module, top, module.toDouble(), 64), paint);
        }
        bars = (left: left.toInt() + barcodeQuiet * module, top: top.toInt(), height: 64, module: module);
        s.y = top + 64 + 2;
        s.line(b.cell(0), ink(clear ? 20 : 18, clear ? FontWeight.w700 : FontWeight.w400).copyWith(letterSpacing: 2), x: pad, direction: TextDirection.ltr);
    }
  }
  s.y += 40 + 8;
  final r = await s.finish();
  threshold(r.rgba);
  return Receipt(r, bars, s.clipped);
}

/// Pure black and white, as the printer will see it.
void threshold(Uint8List rgba) {
  for (var i = 0; i < rgba.length; i += 4) {
    final v = _luma(rgba, i) < 170 ? 0 : 255;
    rgba[i] = rgba[i + 1] = rgba[i + 2] = v;
    rgba[i + 3] = 255;
  }
}

/// pvThermalOf: the whole paper (57.5 or 79.5 mm) with the margins the printer
/// cannot print on, grey in the preview and white in the file.
Raster onPaper(Raster r, {required bool greyMargins}) {
  final paper = r.width == 576 ? 636 : 460, m = (paper - r.width) ~/ 2;
  final out = Uint8List(paper * r.height * 4)..fillRange(0, paper * r.height * 4, 255);
  for (var y = 0; y < r.height; y++) {
    final row = y * paper * 4;
    out.setRange(row + m * 4, row + (m + r.width) * 4, r.rgba, y * r.width * 4);
    if (greyMargins) {
      for (var x = 0; x < paper; x++) {
        if (x >= m && x < paper - m) continue;
        out.setRange(row + x * 4, row + x * 4 + 3, const [232, 234, 238]);
      }
    }
  }
  return Raster(paper, r.height, out);
}
