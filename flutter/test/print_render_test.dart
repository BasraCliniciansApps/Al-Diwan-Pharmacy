// Every golden case painted with the bundled fonts: sizes, black and white,
// nothing cut, the barcode bars, and the PDF pages. The pictures and files go
// to build/screenshots/print, next to the web's own (build/screenshots/web).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/print/document.dart';
import 'package:diwan_next/core/print/pdf.dart';
import 'package:diwan_next/core/print/words.dart';
import 'package:diwan_next/ui/print/canvas.dart';
import 'package:diwan_next/ui/print/job.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const out = 'build/screenshots/print';

Future<void> png(String name, Raster r) async {
  final image = await r.image();
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$out/$name.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
}

/// Page sizes as written in the file.
List<String> boxes(List<int> pdf) => [for (final m in RegExp(r'/MediaBox \[0 0 ([\d.]+ [\d.]+)\]').allMatches(latin1.decode(pdf))) m[1]!];

bool white(Raster r, int x, int y) => r.rgba[(y * r.width + x) * 4] == 255;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  final g = jsonDecode(File('test/golden/receipt.json').readAsStringSync()) as Map<String, dynamic>;
  final products = {for (final p in g['products'] as List) (p as Map)['id'] as int: p.cast<String, dynamic>()};
  Json? product(int id) => products[id];
  final now = DateTime.utc(2026, 12, 26, 9);

  for (final e in (g['cases'] as Map<String, dynamic>).entries) {
    final invoice = ((e.value as Map)['invoice'] as Map).cast<String, dynamic>();
    final meta = InvMeta.of((e.value as Map)['meta']);

    test('thermal ${e.key}', () async {
      for (final width in [576, 384]) {
        final r = await renderReceipt(invoice, meta, product, width: width, now: now);
        expect(r.clipped, isEmpty);
        expect(r.raster.width, width);
        var other = 0;
        for (var i = 0; i < r.raster.rgba.length; i += 4) {
          final v = r.raster.rgba[i];
          if ((v != 0 && v != 255) || r.raster.rgba[i + 1] != v || r.raster.rgba[i + 2] != v) other++;
        }
        expect(other, 0, reason: 'black and white only');
        // the side padding stays empty: nothing runs off the paper
        for (var y = 0; y < r.raster.height; y++) {
          for (final x in [0, 4, width - 5, width - 1]) {
            expect(white(r.raster, x, y), isTrue, reason: 'ink at $x,$y');
          }
        }
        final bars = r.bars!;
        final bits = code128Bits(str(invoice['no']));
        final row = bars.top + bars.height ~/ 2;
        expect([for (var k = 0; k < bits.length; k++) white(r.raster, bars.left + k * bars.module + bars.module ~/ 2, row) ? '0' : '1'].join(), bits);
        await png('${e.key}-$width', r.raster);
        final done = await renderInvoice(invoice, meta, product, a4: false, width: width, now: now);
        final pdf = await done.pdf();
        const mm = 72 / 25.4;
        final paper = width == 576 ? 636 : 460;
        expect(boxes(pdf), ['${(paper / 8 * mm).toStringAsFixed(2)} ${(r.raster.height / 8 * mm).toStringAsFixed(2)}']);
        File('$out/${e.key}-$width.pdf').writeAsBytesSync(pdf);
      }
    });

    test('A4 ${e.key}', () async {
      final r = await renderInvoice(invoice, meta, product, a4: true, width: 576, now: now);
      expect(r.clipped, isEmpty);
      expect(r.preview.single.width, 1560);
      await png('${e.key}-a4', r.preview.single);
      final pdf = await r.pdf();
      expect(boxes(pdf), everyElement('595.28 841.89'));
      final pages = boxes(pdf).length;
      expect(pages, r.pages.length);
      expect(pages, e.key == 'sixty' ? greaterThan(1) : 1);
      File('$out/${e.key}-a4.pdf').writeAsBytesSync(pdf);
    });
  }

  test('statement: one page, then a long one over several', () async {
    final s = g['statement'] as Map<String, dynamic>;
    final invoices = [for (final x in s['invoices'] as List) (x as Map).cast<String, dynamic>()];
    final meta = InvMeta.of(g['meta']);
    final short = await renderStatement(cuGroups(invoices).values.single, meta, today: '2026-12-26');
    expect(short.clipped, isEmpty);
    expect(short.pages, hasLength(1));
    await png('statement', short.preview.single);
    File('$out/statement.pdf').writeAsBytesSync(await short.pdf());

    final many = [
      for (var i = 0; i < 80; i++)
        {'id': 'm$i', 'no': 'INV-1ABC-${'$i'.padLeft(4, '0')}', 'issued': true, 'customer': 'زبون تجريبي', 'date': '2026-10-${'${1 + i % 28}'.padLeft(2, '0')}', 'issuedTs': '$i', 'items': [{'qty': 1, 'price': 1000 + i}], 'paid': '0'}
    ];
    final long = await renderStatement(cuGroups(many).values.single, meta, today: '2026-12-26');
    expect(long.clipped, isEmpty);
    expect(long.pages.length, inInclusiveRange(3, 4));
    expect(boxes(await long.pdf()), everyElement('595.28 841.89'));
    for (final (i, p) in long.preview.indexed) {
      await png('statement-long-${i + 1}', p);
    }
    File('$out/statement-long.pdf').writeAsBytesSync(await long.pdf());
  });

  test('the test slip on both widths, and its printer bytes', () async {
    for (final width in [576, 384]) {
      final r = await renderTest(InvMeta.of(g['meta']), width: width, now: now);
      expect(r.clipped, isEmpty);
      expect(r.dots!.width, width);
      await png('test-slip-$width', r.dots!);
      final bytes = await r.escPosBytes();
      expect(bytes.sublist(9, 11), [width ~/ 8, 0]);
      expect(bytes.sublist(bytes.length - 4), [0x1D, 0x56, 0x42, 0]);
    }
  });

  test('PDF geometry as the web computes it', () {
    // fits, is shrunk up to 1.3 pages, else is cut
    final one = flowPages(0, 1000, 1000);
    expect((one.length, one.single.places.single.w), (1, a4Width - 2 * a4Margin));
    final shrunk = flowPages(0, 1000, 1700);
    expect((shrunk.length, shrunk.single.places.single.h.round()), (1, 794));
    final cut = flowPages(0, 1000, 4000);
    expect(cut.length, 3);
    expect(cut[1].places.single.y - cut[0].places.single.y, closeTo(a4Height - 2 * a4Margin, .001));
  });

  test('speed: ten items and a hundred', () async {
    final base = ((g['cases'] as Map)['cash'] as Map)['invoice'] as Map;
    for (final n in [10, 100]) {
      final inv = {...base.cast<String, dynamic>(), 'items': [for (var i = 0; i < n; i++) {'name': 'Sample item $i', 'qty': 1, 'price': 1000}]};
      for (final a4 in [false, true]) {
        final w = Stopwatch()..start();
        final r = await renderInvoice(inv, InvMeta.of(g['meta']), product, a4: a4, width: 576, now: now);
        final paint = w.elapsedMilliseconds;
        await r.pdf();
        // ignore: avoid_print
        print('PERF print items=$n ${a4 ? 'a4' : '80mm'} render=${paint}ms pdf=${w.elapsedMilliseconds - paint}ms');
      }
    }
  });
}
