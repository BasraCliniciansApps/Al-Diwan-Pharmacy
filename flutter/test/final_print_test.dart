// The printed statement: every line on an A4 sheet, nothing cut.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:diwan_next/core/final_accounts.dart';
import 'package:diwan_next/core/print/document.dart';
import 'package:diwan_next/core/print/final.dart';
import 'package:diwan_next/core/purchases.dart' show PurData;
import 'package:diwan_next/ui/print/job.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('paper: the sections and what is missing, nothing cut', (t) async {
    final d = PurData(suppliers: const [], purchases: const [], ledger: [
      {'id': 'finset', 'kind': 'finset', 'byYear': {'2026': {'margin': 30, 'closing': 130000000}}},
      {'kind': 'recv', 'date': '2026-05-01', 'amount': 150000000},
    ]);
    final f = finalAccounts(2026, d, const [], const [], 0, consignNow: false);
    final doc = finalDoc(2026, finalSections(2026, f, invoicesComplete: true), const InvMeta(), missing: const ['جرد 2025 غير محفوظ']);
    expect(doc.map((b) => b.line), containsAll(['title|الحسابات الختامية السنوية', 'cap|كلفة البضاعة المباعة']));
    final out = (await t.runAsync(() => renderSummary(doc)))!;
    expect(out.clipped, isEmpty);
    expect(out.pages.length, greaterThanOrEqualTo(1));
    await t.runAsync(() async {
      for (final (i, page) in out.preview.indexed) {
        final image = await page.image();
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('build/screenshots/print/final-${i + 1}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      }
    });
  });
}
