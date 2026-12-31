// «استيراد فاتورة المذخر» in «وارد جديد» (impui.js): the sheet and its checks,
// the reading (the "diwan/import" channel mocked with synthetic words, as
// tools/test-impcore.js mk() builds them), the review page, the rows applied to
// the draft and the supplier's memory written through the guard. No real data.

import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/purchase_import.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// tools/test-impcore.js mk(): words of a line, two spaces between columns.
List<Map<String, Object>> mk(List<String> lines) {
  final w = <Map<String, Object>>[];
  for (final (i, ln) in lines.indexed) {
    num x = 10;
    for (final t in ln.split('  ')) {
      for (final tok in t.split(' ')) {
        w.add({'t': tok, 'l': x, 'r': x + tok.length * 8, 't0': 100 + i * 30, 'b': 120 + i * 30});
        x += tok.length * 8 + 6;
      }
      x += 30;
    }
  }
  return w;
}

const supId = 's1700000000001', supName = 'Test Store';

final invoice = mk([
  'Item  Company  Qty  Price  Value  Batch',
  'Panadol Extra 500mg * 30 Tablet  SAMPLE BRAND  10  4,000  40,000  A1  2029/03',
  'Augmentin 1g * 30 Tablet  SAMPLE BRAND  2  20,000  40,000  B2',
  'Ventolin Inhaler * 1  GSK  4  3,000  12,000',
  'Unknownol 99mg * 10 tab  Q  1  5,000  5,000  K',
  'Delivery 12 x',
  'المجموع  17  97,000',
]);

void main() {
  final owner = Role.owner(ownerUid);
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester tester, [int rounds = 4]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    expect(f, findsWidgets);
    await tester.ensureVisible(f.first);
    await tester.pump();
    await tester.tap(f.first);
    await settle(tester, 6);
  }

  /// A row of the review out of its list's built part: scrolled to.
  Future<void> reach(WidgetTester tester, String k) async {
    if (find.byKey(Key(k)).evaluate().isNotEmpty) return;
    final list = find.descendant(of: find.byKey(const Key('imp-list')), matching: find.byType(Scrollable)).first;
    if (list.evaluate().isEmpty) return;
    final pos = tester.state<ScrollableState>(list).position;
    for (final to in [0.0, pos.maxScrollExtent]) {
      pos.jumpTo(to);
      await settle(tester, 2);
      if (find.byKey(Key(k)).evaluate().isNotEmpty) return;
      await tester.scrollUntilVisible(find.byKey(Key(k)), to == 0 ? 200 : -200, scrollable: list, maxScrolls: 30).catchError((_) {});
      if (find.byKey(Key(k)).evaluate().isNotEmpty) return;
    }
  }

  Future<void> type(WidgetTester tester, String k, String text) async {
    await reach(tester, k);
    final box = find.byKey(Key(k));
    expect(box, findsOneWidget);
    await tester.ensureVisible(box);
    final field = find.descendant(of: box, matching: find.byType(EditableText), matchRoot: true);
    await tester.enterText(field.first, text);
    await settle(tester);
  }

  Future<void> key(WidgetTester tester, String k) async {
    await reach(tester, k);
    await tap(tester, find.byKey(Key(k)));
  }

  /// The phone's reader: [words] for every file; the paths asked for.
  List<String> reader(WidgetTester tester, List<Map<String, Object>> Function() words) {
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(importChannel, (call) async {
      if (call.method == 'shared') return null;
      if (call.method == 'pickPdf') return '/cache/import/picked.pdf';
      asked.add('${call.method}:${(call.arguments as Map)['path']}');
      return words();
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(importChannel, null));
    return asked;
  }

  Future<(TestState, FakeRemote, FakeWriter)> open(WidgetTester tester, {Map<String, dynamic>? memory, bool supplier = true, bool section = true}) async {
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);
    final db = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    if (supplier) server.put('pharmacy_suppliers', supId, {'id': supId, 'name': supName, 'phone': '', if (memory != null) 'impMap': memory, '_su': 100});
    final writer = FakeWriter(server);
    final state = TestState(db, server: server, writer: writer);
    state.seed(owner, pub: d.pub, stock: d.stock, cost: d.cost);
    await tester.pumpWidget(DiwanApp(state));
    await settle(tester);
    await tester.runAsync(() => state.outbox.setSelling(true));
    if (section) {
      await key(tester, 'tile-purch');
      await settle(tester, 6);
    }
    return (state, server, writer);
  }

  Future<void> close(WidgetTester tester, TestState state) async {
    ImportFlow.picker = (src) async => null;
    ImportShare.file.value = null;
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    state.dispose();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<List<Json>> draftItems(TestState state, WidgetTester tester) async {
    final d = await tester.runAsync(() => state.purchases.readDraft());
    return [for (final x in (d?['items'] as List? ?? const [])) (x as Map).cast<String, dynamic>()];
  }

  testWidgets('import: no supplier, the sheet and its four choices, the PDF choice, a page with no items, no reader', (tester) async {
    final (state, _, writer) = await open(tester);
    var words = <Map<String, Object>>[];
    final asked = reader(tester, () => words);
    final picked = <String>[];
    ImportFlow.picker = (src) async {
      picked.add(src);
      return '/tmp/inv.jpg';
    };
    // impOpen: the supplier first
    await key(tester, 'pe-import');
    expect(find.text('اختر المذخر أولاً'), findsOneWidget);
    expect(find.text('يحفظ التطبيق ما تعلّمه لكل مذخر على حدة، لذا اكتب اسم المذخر ثم استورد فاتورته.'), findsOneWidget);
    await key(tester, 'alert-ok');
    expect(find.byKey(const Key('imp-sheet')), findsNothing);

    await type(tester, 'pe-supplier', supName);
    await key(tester, 'pe-import');
    expect(find.text('استيراد فاتورة «$supName»'), findsOneWidget);
    for (final t in ['تصوير الفاتورة بالكاميرا', 'اختيار صورة من المعرض', 'اختيار ملف PDF', 'إلغاء']) {
      expect(find.text(t), findsOneWidget);
    }
    await key(tester, 'imp-opt-x');
    expect(find.byKey(const Key('imp-sheet')), findsNothing);
    expect(picked, isEmpty);

    // an app built before the PDF chooser: the way to share one instead
    final chooser = ImportFlow.pickPdf;
    ImportFlow.pickPdf = () async => throw MissingPluginException();
    await key(tester, 'pe-import');
    await key(tester, 'imp-opt-pdf');
    expect(find.text('شارك ملف PDF إلى التطبيق من واتساب أو مدير الملفات'), findsOneWidget);
    await key(tester, 'alert-ok');
    expect(asked, isEmpty);
    ImportFlow.pickPdf = chooser;

    // a picture with no items: the warning, and the progress line ended
    words = mk(['Page 1 of 1', 'Thank you']);
    await key(tester, 'pe-import');
    await key(tester, 'imp-opt-cam');
    expect(picked, ['cam']);
    expect(asked, ['image:/tmp/inv.jpg']);
    expect(find.text('لم تُقرأ مواد'), findsOneWidget);
    expect(find.text('تأكد أن الصورة واضحة ومستقيمة وتظهر جدول المواد كاملاً، أو جرّب ملف PDF.'), findsOneWidget);
    expect(state.showProgress, isFalse);
    await key(tester, 'alert-ok');
    expect(await draftItems(state, tester), isEmpty);

    // «اختيار ملف PDF»: the phone's file chooser, its copy read as a PDF
    await key(tester, 'pe-import');
    await key(tester, 'imp-opt-pdf');
    expect(asked.last, 'pdf:/cache/import/picked.pdf');
    expect(find.text('لم تُقرأ مواد'), findsOneWidget);
    await key(tester, 'alert-ok');

    // not on Android: no reader
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(importChannel, null);
    await key(tester, 'pe-import');
    await key(tester, 'imp-opt-gal');
    expect(find.text('تعذّرت قراءة الفاتورة'), findsOneWidget);
    expect(find.text('القراءة متاحة في تطبيق أندرويد فقط'), findsOneWidget);
    expect(state.showProgress, isFalse);
    await key(tester, 'alert-ok');
    expect(writer.listChanged, 0);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  const memory = {
    'ventolin inhaler|1': {'pid': 96, 'n': 'Ventolin Inhaler', 'c': 2, 'ts': 1766000000000},
    'kept elsewhere|3': {'pid': 95, 'n': 'Cetirizine 10mg', 'c': 1, 'ts': 1765000000000},
  };
  String foot(WidgetTester tester) => tester.widget<RichText>(find.descendant(of: find.byKey(const Key('imp-sum')), matching: find.byType(RichText))).text.toPlainText();
  String field(WidgetTester tester, String k) => tester.widget<TextField>(find.byKey(Key(k))).controller!.text;

  testWidgets('import: the review (states, counts, confirm, expiry, skip, pick), «إغلاق» asks, then applied to the draft and the memory saved', (tester) async {
    final (state, server, writer) = await open(tester, memory: memory);
    reader(tester, () => invoice);
    ImportFlow.picker = (src) async => '/tmp/inv.jpg';
    await type(tester, 'pe-supplier', supName);
    // a line already in the list, with no date yet: the import's date and count join it
    await type(tester, 'pe-find', 'Panadol');
    await key(tester, 'found-100');
    expect((await draftItems(state, tester)).map((x) => [x['pid'], x['qty'], x['expiry']]), [
      [100, '1', '']
    ]);
    await tester.scrollUntilVisible(find.byKey(const Key('pe-import')), -300, scrollable: find.byType(Scrollable).first);
    await key(tester, 'pe-import');
    await key(tester, 'imp-opt-gal');
    expect(state.showProgress, isFalse);
    expect(find.text('مراجعة فاتورة «$supName»'), findsOneWidget);
    // green by the stock, yellow (the price far from the last one), green by the memory, red
    expect(find.byKey(const Key('imp-ok-1')), findsOneWidget);
    expect(find.text('السعر يختلف كثيراً عن آخر سعر شراء'), findsOneWidget);
    expect(find.byKey(const Key('imp-forget-2')), findsOneWidget);
    expect(find.text('Panadol Extra 500mg * 30 Tablet SAMPLE BRAND'), findsOneWidget);
    expect(field(tester, 'imp-exp-0'), '03/2029');
    expect(field(tester, 'imp-qty-0'), '10');
    expect(field(tester, 'imp-price-0'), '4000');
    expect(foot(tester), '2 مؤكدة · 1 للتأكيد · 1 غير مربوطة · 3 بلا تاريخ');
    expect(find.text('المجموع مطابق للفاتورة'), findsOneWidget);
    expect(find.text('أكمل المواد الصفراء والحمراء أو تخطَّها'), findsOneWidget);
    // the lines not understood, folded
    expect(find.text('Delivery 12 x'), findsNothing);
    await tester.scrollUntilVisible(find.byKey(const Key('imp-unp-toggle')), 200, scrollable: find.descendant(of: find.byKey(const Key('imp-list')), matching: find.byType(Scrollable)).first);
    expect(find.text('سطور لم تُفهم (1) — أضفها يدوياً إن كانت مواد'), findsOneWidget);
    await key(tester, 'imp-unp-toggle');
    expect(find.text('Delivery 12 x'), findsOneWidget);
    await tester.drag(find.byKey(const Key('imp-list')), const Offset(0, 3000));
    await settle(tester);

    // «إغلاق» asks first; «رجوع» keeps the page
    await key(tester, 'imp-close');
    expect(find.text('إغلاق المراجعة؟'), findsOneWidget);
    expect(find.text('لن يُضاف شيء إلى الوارد.'), findsOneWidget);
    await tap(tester, find.text('رجوع'));
    expect(find.text('مراجعة فاتورة «$supName»'), findsOneWidget);

    // «تأكيد هذه المادة»
    await key(tester, 'imp-ok-1');
    expect(find.byKey(const Key('imp-ok-1')), findsNothing);
    expect(foot(tester), '3 مؤكدة · 0 للتأكيد · 1 غير مربوطة · 3 بلا تاريخ');
    // the count typed again
    await type(tester, 'imp-qty-0', '١٢');
    // the expiry typed with the Arabic keyboard: 1228 → 12/2028, on to the next row's
    await type(tester, 'imp-exp-1', '١٢٢٨');
    expect(field(tester, 'imp-exp-1'), '12/2028');
    expect(tester.widget<TextField>(find.byKey(const Key('imp-exp-2'))).focusNode!.hasFocus, isTrue);
    expect(foot(tester), '3 مؤكدة · 0 للتأكيد · 1 غير مربوطة · 2 بلا تاريخ');

    // «تخطي» and «استرجاع»
    await key(tester, 'imp-skip-3');
    expect(find.text('استرجاع'), findsOneWidget);
    expect(foot(tester), '3 مؤكدة · 0 للتأكيد · 0 غير مربوطة · 1 متخطاة · 1 بلا تاريخ');
    expect(find.text('إضافة إلى الوارد'), findsOneWidget);
    await key(tester, 'imp-skip-3');
    expect(find.text('أكمل المواد الصفراء والحمراء أو تخطَّها'), findsOneWidget);

    // the red row: «ربط بمادة من المخزن», nothing proposed, found by its name
    await key(tester, 'imp-link-3');
    expect(find.text('اختر المادة من المخزن'), findsOneWidget);
    expect(find.text('لا نتائج'), findsOneWidget);
    expect(find.text('مادة جديدة'), findsOneWidget);
    await type(tester, 'imp-q', 'brufn');
    await key(tester, 'imp-cand-97');
    expect(find.byKey(const Key('imp-link-3')), findsNothing);
    expect(foot(tester), '4 مؤكدة · 0 للتأكيد · 0 غير مربوطة · 2 بلا تاريخ');
    expect(writer.listChanged, 0);

    // «إضافة إلى الوارد»
    await key(tester, 'imp-go');
    expect(find.text('مراجعة فاتورة «$supName»'), findsNothing);
    expect(find.text('أُضيفت 4 مادة إلى الوارد'), findsOneWidget);
    expect(find.text('راجع البنود ثم احفظ الوارد كالمعتاد.'), findsOneWidget);
    await settle(tester, 8);
    final items = await draftItems(state, tester);
    expect(items.map((x) => [x['pid'], x['qty'], x['bonus'], x['cost'], x['expiry']]), [
      [100, '13', '', '4000', '2029-03'],
      [99, '2', '', '20000', '2028-12'],
      [96, '4', '', '3000', ''],
      [97, '1', '', '5000', ''],
    ]);
    // the memory: what was linked by hand or by memory, through the guard, in one write
    expect(writer.listChanged, 1);
    final m = (server.col('pharmacy_suppliers')[supId]!['impMap'] as Map).cast<String, dynamic>();
    expect(m.keys.toSet(), {'ventolin inhaler|1', 'kept elsewhere|3', 'augmentin 1 g sample brand|30', 'unknownol 99 mg q|10'});
    expect(m['ventolin inhaler|1'], {'pid': 96, 'n': 'Ventolin Inhaler', 'c': 3, 'ts': state.outbox.serverNow.millisecondsSinceEpoch});
    expect((m['unknownol 99 mg q|10'] as Map)['pid'], 97);
    expect(server.col('pharmacy_suppliers')[supId]!['name'], supName);
    expect(state.showProgress, isFalse);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('import: a shared PDF opens «وارد جديد», waits for the supplier, then is read; «نسيان هذا الربط»; «نعم، أغلق» adds nothing', (tester) async {
    final (state, server, writer) = await open(tester, memory: memory, section: false);
    final asked = reader(tester, () => invoice);
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(importChannel.name, importChannel.codec.encodeMethodCall(const MethodCall('shared', '/tmp/shared.pdf')), (_) {});
    await settle(tester, 10);
    expect(find.text('اختر المذخر أولاً'), findsOneWidget);
    await key(tester, 'alert-ok');
    expect(find.byKey(const Key('pe-import')), findsOneWidget);
    expect(asked, isEmpty);
    await type(tester, 'pe-supplier', supName);
    // the file kept: no sheet, straight to the reading
    await key(tester, 'pe-import');
    expect(find.byKey(const Key('imp-sheet')), findsNothing);
    expect(asked, ['pdf:/tmp/shared.pdf']);
    expect(find.text('مراجعة فاتورة «$supName»'), findsOneWidget);

    // forgetting the link: saved at once, the row matched again without it
    await key(tester, 'imp-forget-2');
    expect(writer.listChanged, 1);
    expect((server.col('pharmacy_suppliers')[supId]!['impMap'] as Map).keys, ['kept elsewhere|3']);
    expect(find.byKey(const Key('imp-forget-2')), findsNothing);
    expect(find.byKey(const Key('imp-link-2')), findsOneWidget);
    expect(foot(tester), '1 مؤكدة · 1 للتأكيد · 2 غير مربوطة · 3 بلا تاريخ');

    await key(tester, 'imp-close');
    await tap(tester, find.text('نعم، أغلق'));
    expect(find.text('مراجعة فاتورة «$supName»'), findsNothing);
    expect(await draftItems(state, tester), isEmpty);
    expect(writer.listChanged, 1);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });
}
