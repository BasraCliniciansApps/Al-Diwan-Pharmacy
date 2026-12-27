// The controls of the sales screen that are pressed and checked, one by one.
// Runs headless: no phone, no camera, no printer.
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/sale.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/web/overlays.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    await settle(tester);
  }

  Future<TestState> open(WidgetTester tester) async {
    ScannerScreen.camera = false;
    tester.view.physicalSize = const Size(1080, 2316);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    await tester.runAsync(() => db.setDevice('dev_tag', 'ABC'));
    final state = TestState(db);
    final d = sampleData();
    state.seed(Role.owner(ownerUid), pub: d.pub, stock: d.stock, cost: d.cost);
    await tester.pumpWidget(DiwanApp(state));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await settle(tester);
    Navigator.of(tester.element(find.byKey(const Key('tile-pos')))).push(MaterialPageRoute<void>(builder: (_) => const SaleScreen()));
    await settle(tester);
    return state;
  }

  Future<void> close(WidgetTester tester, TestState state) async {
    webToastClear();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    state.dispose();
    await tester.pump(const Duration(seconds: 1));
    ScannerScreen.camera = true;
  }

  final search = find.byType(TextField).first;
  Future<void> add(WidgetTester tester, int id, String name) async {
    await tester.enterText(search, name);
    await settle(tester);
    await tap(tester, find.byKey(Key('result-$id')));
    webToastClear();
  }

  Future<void> enter(WidgetTester tester, String text) async {
    await tester.enterText(search, text);
    await settle(tester);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
  }

  Finder line(int id) => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('line-$id-'));
  Future<void> openMenu(WidgetTester tester) => tap(tester, find.bySemanticsLabel('القائمة'));

  testWidgets('Enter: a barcode adds, an unknown number asks, a name takes the first, nothing is silent', (tester) async {
    final state = await open(tester);
    await enter(tester, '6291041500213');
    expect(line(100), findsOneWidget);
    webToastClear();
    await enter(tester, 'augmentin');
    expect(line(99), findsOneWidget);
    webToastClear();
    await enter(tester, 'zzzzzz');
    expect(find.byType(Dialog), findsNothing);
    expect(find.textContaining('لا توجد مادة'), findsNothing);
    expect(find.text('باركود غير مسجّل'), findsNothing);
    // a short number is no barcode question
    await enter(tester, '9999');
    expect(find.text('باركود غير مسجّل'), findsNothing);
    await enter(tester, '999999999');
    expect(find.text('باركود غير مسجّل'), findsOneWidget);
    expect(find.text('صنف جديد'), findsOneWidget);
    await tap(tester, find.text('إضافته لمادة موجودة'));
    expect(find.byType(ScannerScreen), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('held bills: park, list, resume, delete after a question', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('hold-bar')));
    await tap(tester, find.text('تعليق الفاتورة').last);
    webToastClear();
    expect(line(99), findsNothing);
    await add(tester, 97, 'brufen');
    await tap(tester, find.byKey(const Key('hold-bar')));
    await tap(tester, find.byKey(const Key('held-0')));
    // the held one is back, the other took its place
    expect(line(99), findsOneWidget);
    expect(line(97), findsNothing);
    await tap(tester, find.byKey(const Key('hold-bar')));
    await tap(tester, find.bySemanticsLabel('حذف الفاتورة المعلّقة'));
    expect(find.text('حذف الفاتورة المعلّقة؟'), findsOneWidget);
    await tap(tester, find.text('حذف'));
    expect(find.byKey(const Key('held-0')), findsNothing);
    await close(tester, state);
  });

  testWidgets('auto camera is remembered; delete and cancel ask first', (tester) async {
    final state = await open(tester);
    await tap(tester, find.bySemanticsLabel('فتح الكاميرا تلقائياً'));
    expect(await state.pref('p2AutoCam'), '1');
    await tap(tester, find.bySemanticsLabel('فتح الكاميرا تلقائياً'));
    expect(await state.pref('p2AutoCam'), '0');
    webToastClear();
    await add(tester, 99, 'augmentin');
    await add(tester, 97, 'brufen');
    await tap(tester, find.bySemanticsLabel('حذف المادة').first);
    await tap(tester, find.text('رجوع'));
    expect(line(99), findsOneWidget);
    await tap(tester, find.bySemanticsLabel('حذف المادة').first);
    await tap(tester, find.text('حذف'));
    expect(line(99), findsNothing);
    await tap(tester, find.byKey(const Key('cancel-sale')));
    await tap(tester, find.text('رجوع'));
    expect(line(97), findsOneWidget);
    await tap(tester, find.byKey(const Key('cancel-sale')));
    await tap(tester, find.text('إلغاء الفاتورة'));
    expect(line(97), findsNothing);
    await close(tester, state);
  });

  testWidgets('batch window: more units, a price, saved to the bill', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('batch-99-0')));
    expect(find.text('حفظ التعديل'), findsOneWidget);
    await tap(tester, find.byKey(const Key('batch-plus')));
    await tester.enterText(find.byKey(const Key('batch-price')), '6000');
    await settle(tester);
    expect(find.text('12,000 د.ع'), findsOneWidget);
    await tap(tester, find.byKey(const Key('batch-save')));
    expect(find.text('حفظ التعديل'), findsNothing);
    expect(tester.widget<Text>(find.byKey(const Key('total'))).data, '12,000');
    await close(tester, state);
  });

  testWidgets('issue and print: the data page, a remembered name, the way of printing; nothing saved when given up', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('issue-print')));
    await tester.enterText(find.byKey(const Key('info-company')), 'شركة تجريبية');
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون تجريبي');
    await settle(tester);
    await tap(tester, find.byKey(const Key('info-ok')));
    expect(find.text('طريقة الطباعة'), findsOneWidget);
    for (final k in ['pdf', 'normal', 'thermal', 'thermal-usb']) {
      expect(find.byKey(Key('mode-$k')), findsOneWidget);
    }
    await tap(tester, find.byKey(const Key('mode-cancel')));
    expect(state.invoices.list, isEmpty);
    expect(line(99), findsOneWidget);
    expect(await state.pref('qi_names'), contains('زبون تجريبي'));
    await tap(tester, find.byKey(const Key('issue-print')));
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون');
    await settle(tester);
    expect(find.text('زبون تجريبي'), findsOneWidget, reason: 'the name typed before is offered');
    await close(tester, state);
  });

  testWidgets('menu: the entries that lead to a screen open it; sign out asks', (tester) async {
    final state = await open(tester);
    Future<void> goes(String label) async {
      await openMenu(tester);
      await tap(tester, find.text(label));
      expect(find.byType(SaleScreen), findsNothing, reason: '$label covers the sale');
      Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
      await settle(tester);
      expect(find.byType(SaleScreen), findsOneWidget);
    }

    await goes('الفواتير');
    await goes('المخزن');
    await goes('الوارد');
    await goes('الإعدادات');
    await openMenu(tester);
    await tap(tester, find.text('بيع سريع'));
    expect(find.byType(SaleScreen), findsOneWidget);
    await openMenu(tester);
    await tap(tester, find.text('حاسبة الأسعار'));
    expect(find.byType(Dialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    await openMenu(tester);
    await tap(tester, find.text('تسجيل الخروج'));
    expect(find.text('تسجيل الخروج؟'), findsOneWidget);
    await tap(tester, find.text('رجوع'));
    expect(find.byType(SaleScreen), findsOneWidget);
    await openMenu(tester);
    await tap(tester, find.text('الرئيسية'));
    expect(find.byType(SaleScreen), findsNothing);
    expect(find.byKey(const Key('tile-pos')), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('invoice date: the picker is Arabic; a new sale is still dated today, as on the web', (tester) async {
    final state = await open(tester);
    state.printer = FakePrinter();
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('issue-print')));
    await tap(tester, find.byKey(const Key('info-date')));
    expect(find.text('إلغاء'), findsOneWidget);
    final today = state.today;
    final day = today.day == 1 ? 2 : 1;
    final arabic = '$day'.replaceAllMapped(RegExp(r'\d'), (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)]);
    await tap(tester, find.byWidgetPredicate((w) => w is Text && (w.data == '$day' || w.data == arabic)).first);
    await tap(tester, find.text('تعيين'));
    expect(find.text('${today.month}/$day/${today.year}'), findsOneWidget);
    await tap(tester, find.byKey(const Key('info-ok')));
    await tap(tester, find.byKey(const Key('mode-pdf')));
    for (var i = 0; i < 40 && state.outbox.ops.isEmpty; i++) {
      await settle(tester);
    }
    // as the web (billFreshDate): a new sale is dated the day it is issued
    final iso = '${today.year}-${'${today.month}'.padLeft(2, '0')}-${'${today.day}'.padLeft(2, '0')}';
    expect(state.outbox.ops.single.invoice['date'], iso);
    await close(tester, state);
  });

  testWidgets('batch window: a typed count is taken by «حفظ التعديل» without «تم»', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('batch-99-0')));
    await tester.enterText(find.descendant(of: find.byKey(const Key('batch-count')), matching: find.byType(EditableText)), '3');
    await tap(tester, find.byKey(const Key('batch-save')));
    expect(state.cart.bill.items.fold<num>(0, (s, l) => s + l.qty), 3);
    await close(tester, state);
  });

  testWidgets('a quantity typed on the card is what «إصدار» issues', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tester.enterText(find.descendant(of: find.byKey(const Key('qty-99')), matching: find.byType(EditableText)), '3');
    await tap(tester, find.byKey(const Key('issue')));
    for (var i = 0; i < 40 && state.outbox.ops.isEmpty; i++) {
      await settle(tester);
    }
    final items = state.outbox.ops.single.invoice['items'] as List;
    expect(items.fold<num>(0, (s, l) => s + ((l as Map)['qty'] as num)), 3);
    await close(tester, state);
  });

  testWidgets('data page: «إلغاء» and «تخطي» keep nothing typed; a credit sale never goes on without a name', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('issue-print')));
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون ملغى');
    await tap(tester, find.byKey(const Key('info-cancel')));
    await tap(tester, find.byKey(const Key('issue-print')));
    expect(find.text('زبون ملغى'), findsNothing);
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون تجريبي');
    await tap(tester, find.byKey(const Key('info-ok')));
    await tap(tester, find.byKey(const Key('mode-cancel')));
    // now the name is prefilled: emptied on a credit sale it is still refused
    await tap(tester, find.text('بيع آجل').last);
    await tap(tester, find.byKey(const Key('credit-zero')));
    await tap(tester, find.byKey(const Key('issue')));
    await tap(tester, find.text('متابعة'));
    await tester.enterText(find.byKey(const Key('info-customer')), '');
    await tap(tester, find.byKey(const Key('info-ok')));
    expect(find.text('اسم الزبون مطلوب للبيع الآجل'), findsOneWidget);
    expect(state.outbox.ops, isEmpty);
    // «تخطي» leaves the name that was there
    await tap(tester, find.byKey(const Key('info-skip')));
    for (var i = 0; i < 40 && state.outbox.ops.isEmpty; i++) {
      await settle(tester);
    }
    expect(state.outbox.ops.single.invoice['customer'], 'زبون تجريبي');
    await close(tester, state);
  });

  testWidgets('share of an issued bill hands a PDF to Android; preview shows the receipt', (tester) async {
    final state = await open(tester);
    final printer = FakePrinter();
    state.printer = printer;
    await add(tester, 99, 'augmentin');
    await tap(tester, find.bySemanticsLabel('معاينة الفاتورة'));
    expect(find.text('معاينة الفاتورة'), findsOneWidget);
    for (var i = 0; i < 40 && find.byType(RawImage).evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(find.byType(RawImage), findsOneWidget, reason: 'the receipt is drawn');
    await tap(tester, find.byKey(const Key('peek-pdf')));
    for (var i = 0; i < 40 && printer.shared.isEmpty; i++) {
      await settle(tester);
    }
    expect(printer.shared, hasLength(1), reason: 'the preview shares its PDF');
    printer.shared.clear();
    await tap(tester, find.byKey(const Key('peek-back')));
    expect(find.byKey(const Key('peek-back')), findsNothing);
    await tap(tester, find.byKey(const Key('issue')));
    for (var i = 0; i < 40 && find.byKey(const Key('done-share')).evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(find.byKey(const Key('done-share')), findsOneWidget, reason: 'after issuing, on screen: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).whereType<String>().join(' | ')}');
    webToastClear();
    await tap(tester, find.byKey(const Key('done-share')));
    for (var i = 0; i < 40 && printer.shared.isEmpty; i++) {
      await settle(tester);
    }
    expect(printer.shared, hasLength(1));
    await close(tester, state);
  });
}
