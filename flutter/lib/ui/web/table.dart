// A web table as Chrome lays it out (table-layout: auto, border-collapse):
// each column as wide as its cells need, a cell over several columns widening
// them by their share, then the room left (width 100%) shared by what each
// column would like. Wider than the page, it scrolls sideways from its start.
import 'dart:math';

import 'package:flutter/material.dart';

import 'css.dart';

class WCell {
  const WCell(
    this.text, {
    this.span = 1,
    this.size = 12,
    this.weight = FontWeight.w400,
    this.color = const Color(0xFF111111),
    this.bg,
    this.nowrap = false,
    this.pad = const EdgeInsets.symmetric(horizontal: 3, vertical: 5),
    this.line = const Color(0xFF94A3B8),
    this.minWidth = 0,
    this.child,
    this.childWidth = 0,
    this.onTap,
    this.key,
    this.extra = 0,
    this.fixed = 0,
    this.start = false,
    this.dir,
    this.right = false,
    this.boldTo = 0,
  });
  final String text;
  final int span;
  final double size;
  final FontWeight weight;
  final Color color;
  final Color? bg;

  /// white-space: nowrap.
  final bool nowrap;
  final EdgeInsets pad;

  /// The cell's border.
  final Color line;

  /// min-width (with the padding).
  final double minWidth;

  /// In place of the text (an icon): its width.
  final Widget? child;
  final double childWidth;
  final VoidCallback? onTap;
  final Key? key;

  /// Height the cell's line box adds (an icon set in the text).
  final double extra;

  /// A width the css gives the column (with its padding): room left over goes there first.
  final double fixed;

  /// text-align: start (else the middle).
  final bool start;

  /// The cell's direction (dir="ltr").
  final TextDirection? dir;

  /// text-align: right kept from the popup in a left-to-right cell: its lines
  /// end at the right.
  final bool right;

  /// <b> around the text's first [boldTo] characters.
  final int boldTo;

  TextStyle get style => css(size, weight, color, size * 1.5);

  /// The text with its <b> part.
  TextSpan get spanned => boldTo <= 0
      ? TextSpan(text: text, style: style)
      : TextSpan(style: style, children: [TextSpan(text: text.substring(0, boldTo), style: const TextStyle(fontWeight: FontWeight.w700)), TextSpan(text: text.substring(boldTo))]);
}

class WRow {
  const WRow(this.cells, {this.key});
  final List<WCell> cells;
  final Key? key;
}

class WebTable extends StatelessWidget {
  const WebTable(this.rows, {super.key, this.top = 6});
  final List<WRow> rows;

  /// margin-top.
  final double top;

  static double _w(String t, TextStyle s) {
    final p = TextPainter(text: TextSpan(text: t, style: s), textDirection: TextDirection.rtl, maxLines: 1)..layout();
    return p.width;
  }

  static double _ws(TextSpan t) {
    final p = TextPainter(text: t, textDirection: TextDirection.rtl, maxLines: 1)..layout();
    return p.width;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (c, box) {
        final avail = box.maxWidth;
        final n = rows.fold(0, (a, r) => max(a, r.cells.fold(0, (s, x) => s + x.span)));
        final mins = List<double>.filled(n, 0), maxs = List<double>.filled(n, 0), fixed = List<double>.filled(n, 0);
        (double, double) need(WCell x) {
          // with the half borders around the cell
          final h = x.pad.horizontal + 1.0 * x.span;
          if (x.child != null) return (x.childWidth + h, x.childWidth + h);
          final whole = x.boldTo > 0 ? _ws(x.spanned) : _w(x.text, x.style);
          // a word of the <b> part measured bold
          final bold = x.style.copyWith(fontWeight: FontWeight.w700);
          var at = 0;
          final word = x.nowrap
              ? whole
              : x.text.split(RegExp(r'\s+')).fold(0.0, (a, w) {
                  final i = x.text.indexOf(w, at);
                  at = i + w.length;
                  return max(a, _w(w, i < x.boldTo ? bold : x.style));
                });
          return (max(word + h, x.minWidth), max(whole + h, x.minWidth));
        }

        // one column first, then what spans several
        for (final pass in [1, 2]) {
          for (final r in rows) {
            var col = 0;
            for (final x in r.cells) {
              final (lo, hi) = need(x);
              if (x.span == 1 && pass == 1) {
                fixed[col] = max(fixed[col], x.fixed);
                mins[col] = max(mins[col], lo);
                maxs[col] = max(maxs[col], hi);
              } else if (x.span > 1 && pass == 2) {
                final cols = [for (var k = col; k < col + x.span; k++) k];
                for (final (arr, want) in [(mins, lo), (maxs, hi)]) {
                  final have = cols.fold(0.0, (a, k) => a + arr[k]);
                  if (want <= have) continue;
                  final weight = cols.fold(0.0, (a, k) => a + maxs[k]);
                  for (final k in cols) {
                    arr[k] += (want - have) * (weight > 0 ? maxs[k] / weight : 1 / cols.length);
                  }
                }
              }
              col += x.span;
            }
          }
        }
        final sumMin = mins.fold(0.0, (a, b) => a + b);
        final List<double> w;
        if (sumMin >= avail - 1) {
          w = mins;
        } else {
          // the columns with a width of their own grow to it first, then the rest toward what they would like
          w = [...mins];
          var extra = avail - 1 - sumMin;
          final need = [for (var k = 0; k < n; k++) fixed[k] > 0 ? max(fixed[k] - mins[k], 0.0) : 0.0];
          final needAll = need.fold(0.0, (a, b) => a + b);
          if (needAll > 0) {
            // by the widths asked for, none past its own
            final give = min(extra, needAll);
            final asked = [for (var k = 0; k < n; k++) need[k] > 0 ? fixed[k] : 0.0];
            final askedAll = asked.fold(0.0, (a, b) => a + b);
            var left = give;
            for (var k = 0; k < n; k++) {
              final g = min(give * asked[k] / askedAll, need[k]);
              w[k] += g;
              left -= g;
            }
            extra -= give - left;
          }
          final auto = [for (var k = 0; k < n; k++) if (fixed[k] == 0) k];
          final room = auto.fold(0.0, (a, k) => a + maxs[k] - mins[k]);
          if (extra > 0 && room > 0) {
            final give = min(extra, room);
            for (final k in auto) {
              w[k] += give * (maxs[k] - mins[k]) / room;
            }
            extra -= give;
          }
          if (extra > 0) {
            final pool = auto.isEmpty ? [for (var k = 0; k < n; k++) k] : auto;
            final weight = pool.fold(0.0, (a, k) => a + w[k]);
            for (final k in pool) {
              w[k] += extra * w[k] / weight;
            }
          }
        }
        final total = w.fold(0.0, (a, b) => a + b) + 1;
        // the rows: as tall as their tallest cell
        final heights = <double>[];
        for (final r in rows) {
          var col = 0, h = 0.0;
          for (final x in r.cells) {
            final cw = [for (var k = col; k < col + x.span; k++) w[k]].fold(0.0, (a, b) => a + b);
            final double content;
            if (x.child != null || x.text.isEmpty) {
              content = x.size * 1.5;
            } else {
              final p = TextPainter(text: x.spanned, textDirection: TextDirection.rtl)..layout(maxWidth: x.nowrap ? double.infinity : max(cw - x.pad.horizontal, 1));
              content = p.height;
            }
            h = max(h, content + x.pad.vertical + 1 + x.extra);
            col += x.span;
          }
          heights.add(h);
        }
        final cells = <Widget>[];
        var y = 0.5;
        for (final (i, r) in rows.indexed) {
          // the row itself, for finding it
          if (r.key != null) cells.add(Positioned(key: r.key, left: 0, top: y, width: total, height: heights[i], child: const IgnorePointer(child: SizedBox.expand())));
          var col = 0, x0 = 0.5;
          for (final x in r.cells) {
            final cw = [for (var k = col; k < col + x.span; k++) w[k]].fold(0.0, (a, b) => a + b);
            Widget inner = x.child ?? Text.rich(x.spanned, textAlign: x.right ? TextAlign.right : x.start ? TextAlign.start : TextAlign.center, textDirection: x.dir, softWrap: !x.nowrap);
            cells.add(PositionedDirectional(
              key: x.key,
              start: x0 - 0.5,
              top: y - 0.5,
              width: cw + 1,
              height: heights[i] + 1,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: x.onTap,
                child: Container(
                  // the border over the cell, not inside it: the text keeps the column's room
                  color: x.bg,
                  foregroundDecoration: BoxDecoration(border: Border.all(color: x.line)),
                  // the box is the column and its half borders: the text gets the column less the padding
                  padding: x.pad + const EdgeInsets.symmetric(horizontal: .5),
                  alignment: x.start ? AlignmentDirectional.centerStart : Alignment.center,
                  child: inner,
                ),
              ),
            ));
            x0 += cw;
            col += x.span;
          }
          y += heights[i];
        }
        final table = Padding(
          padding: EdgeInsets.only(top: top),
          child: SizedBox(width: total, height: y + 0.5, child: Stack(clipBehavior: Clip.none, children: cells)),
        );
        if (total <= avail + .5) return Align(alignment: AlignmentDirectional.centerStart, child: table);
        return SingleChildScrollView(scrollDirection: Axis.horizontal, child: table);
      });
}
