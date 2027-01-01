// The five tables under «الملخص المالي» and the printed summary: every figure
// from the data and the year asked for, and each switch for the paper alone.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:diwan_next/core/ledger_sum.dart';
import 'package:diwan_next/core/print/document.dart';
import 'package:diwan_next/core/print/summary.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/ui/print/job.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

final data = PurData(purchases: [], suppliers: [], ledger: [
  {'id': 'r1', 'kind': 'ret', 'mode': 'unrec', 'date': '2027-03-02', 'amount': 12500},
  {'id': 'r2', 'kind': 'ret', 'mode': 'unrec', 'date': '2026-03-02', 'amount': 999},
  {'id': 'r3', 'kind': 'ret', 'mode': 'deduct', 'date': '2027-04-02', 'amount': 777},
  {'id': 'x1', 'kind': 'xfer', 'pharmacy': 'صيدلية النور', 'dir': 'out', 'date': '2027-05-01', 'amount': 40000},
  {'id': 'x3', 'kind': 'xfer', 'pharmacy': 'صيدلية الشفاء', 'dir': 'out', 'date': '2027-05-03', 'amount': 6000},
  {'id': 'x4', 'kind': 'xfer', 'pharmacy': 'صيدلية الشفاء', 'dir': 'out', 'date': '2026-05-03', 'amount': 111},
  {'id': 'x2', 'kind': 'xfer', 'pharmacy': 'صيدلية النور', 'dir': 'in', 'date': '2027-06-01', 'amount': 15000},
  {'id': 'v1', 'kind': 'recv', 'date': '2027-09-01', 'amount': 9000000},
  {'id': 'p1', 'kind': 'pay', 'date': '2027-07-01', 'gross': 100000, 'disc': 3000},
  {'id': 'p2', 'kind': 'pay', 'date': '2027-08-01', 'gross': 50000, 'disc': 500},
]);

const fin = {
  'id': 'finset',
  'byYear': {
    '2026': {'closing': 5000000},
    '2027': {'closing': 6500000},
  },
};

List<SumBox> boxesOf(int year, Map<String, dynamic> f, {double stock = 123456}) {
  final d = sumData(data, year, const []);
  return sumBoxes(year, d, sumCalc(year, d, f, stock), f);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  test('the five figures of the year asked for', () {
    expect([for (final b in boxesOf(2027, fin)) (b.title, b.value)], [
      ('جرد السنة السابقة (جرد 2026)', '5,000,000 د.ع'),
      ('المخزون الختامي (جرد 2027)', '6,500,000 د.ع'),
      ('المردود غير المقطوع', '12,500 د.ع'),
      ('المواد المرسلة للصيدليات الأخرى (الصافي)', '31,000 د.ع'),
      ('خصم المذاخر عند الدفع', '3,500 د.ع'),
    ]);
  });

  test('what was sent, by pharmacy, adds up to the total', () {
    expect(boxesOf(2027, fin)[3].rows, [('صيدلية الشفاء', '6,000 د.ع'), ('صيدلية النور', '25,000 د.ع')]);
    expect(boxesOf(2025, fin)[3].rows, isEmpty);
  });

  test('nothing kept: the stock now closes the year, the one before is said to be missing', () {
    final b = boxesOf(2027, {'id': 'finset', 'byYear': <String, dynamic>{}});
    expect(b[0].value, 'غير محفوظ');
    expect(b[1].value, '123,456 د.ع');
    expect(boxesOf(2026, fin)[2].value, '999 د.ع');
  });

  test('the switches of the sum leave the five figures as they are', () {
    final on = {
      ...fin,
      'byYear': {
        '2026': {'closing': 5000000},
        '2027': {'closing': 6500000, 'incUnrec': true, 'incXfer': true, 'incDisc': true},
      },
    };
    expect([for (final b in boxesOf(2027, on)) b.value], [for (final b in boxesOf(2027, fin)) b.value]);
  });

  test('paper: only the tables switched on, nothing cut', () async {
    final d = sumData(data, 2027, const []);
    final c = sumCalc(2027, d, fin, 0);
    final all = sumBoxes(2027, d, c, fin);
    List<Block> doc(List<SumBox> boxes) => summaryDoc(2027, d, c, const InvMeta(), columns: ['unrec', 'xfer', 'exp', 'bonus'], boxes: boxes, results: true, actual: true);
    expect([for (final b in doc([all[1], all[4]])) if (b.kind == 'box') b.cells.first], [all[1].title, all[4].title]);
    expect([for (final b in doc(const [])) if (b.kind == 'box') b], isEmpty);
    // the year's results follow the small tables, the actual profit comes last
    final order = [for (final b in doc(all)) if (b.kind == 'box' || b.kind == 'cap') b.cells.first];
    expect(order.sublist(order.length - 2), ['نتائج السنة', startsWith('الربح الفعلي')]);
    final r = await renderSummary(doc(all));
    expect(r.clipped, isEmpty);
    for (final (i, page) in r.preview.indexed) {
      final image = await page.image();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/screenshots/print/summary-${i + 1}.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
    }
  });
}
