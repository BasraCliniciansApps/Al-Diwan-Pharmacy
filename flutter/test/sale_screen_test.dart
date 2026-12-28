// The controls of the sales screen that are pressed and checked, one by one.
// Runs headless: no phone, no camera, no printer.
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/sale.dart';
import 'package:diwan_next/ui/screens/sale_camera.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/selling.dart';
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

  Future<TestState> open(WidgetTester tester, {Role? role, void Function(Map<String, Map<String, dynamic>> pub, Map<String, Map<String, dynamic>> stock)? data}) async {
    ScannerScreen.camera = false;
    tester.view.physicalSize = const Size(1080, 2316);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final db = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    await tester.runAsync(() => db.setDevice('dev_tag', 'ABC'));
    final state = TestState(db);
    final d = sampleData();
    data?.call(d.pub, d.stock);
    state.seed(role ?? Role.owner(ownerUid), pub: d.pub, stock: d.stock, cost: role == null ? d.cost : const {});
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

  final search = find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField));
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

  num qtyOf(TestState state, int id) => state.cart.bill.items.where((i) => i.pid == id).fold<num>(0, (a, i) => a + i.qty);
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
    // typed and parked without leaving the field
    await tester.enterText(find.descendant(of: find.byKey(const Key('qty-99')), matching: find.byType(TextField)), '2');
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
    expect(qtyOf(state, 99), 2);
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
    await tap(tester, find.text('طلب غير متوفر'));
    expect(tester.widget<TextField>(find.byKey(const Key('miss-item'))).controller!.text, '');
    await tap(tester, find.byKey(const Key('miss-cancel')));
    expect(find.byType(SaleScreen), findsOneWidget);
    // the phone's selling settings, by their switches
    await openMenu(tester);
    await tap(tester, find.text('الإعدادات'));
    final list = find.byType(Scrollable).last;
    for (final k in ['sg-on', 'sg-own', 'sg-alert']) {
      await tester.scrollUntilVisible(find.byKey(Key(k)), 150, scrollable: list);
      await settle(tester);
      if (k != 'sg-alert') await tap(tester, find.byKey(Key(k)));
    }
    await tester.enterText(find.byKey(const Key('sg-alert')), '5');
    await settle(tester);
    expect([state.sgOn, state.sgOwnOver, state.sgAlert], [false, true, 5]);
    Navigator.of(tester.element(find.byType(Scaffold).last)).pop();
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
    // the picker's own button, not the one of the page behind it
    expect(find.descendant(of: find.byType(DatePickerDialog), matching: find.text('إلغاء')), findsOneWidget);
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

  testWidgets('batch window: a count typed for one unit does not survive a switch to the other', (tester) async {
    final state = await open(tester);
    await add(tester, 100, 'panadol');
    await tap(tester, find.byKey(const Key('batch-100-0')));
    await tester.enterText(find.descendant(of: find.byKey(const Key('batch-count')), matching: find.byType(EditableText)), '3');
    await tap(tester, find.byKey(const Key('batch-unit-part')));
    await tap(tester, find.byKey(const Key('batch-save')));
    expect(state.cart.bill.items.where((l) => l.unit == 'part').fold<num>(0, (s, l) => s + l.qty), 1);
    await close(tester, state);
  });

  testWidgets('held bills: a quantity typed and not left goes with the bill being parked', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.byKey(const Key('hold-bar')));
    await tap(tester, find.text('تعليق الفاتورة').last);
    webToastClear();
    await add(tester, 97, 'brufen');
    await tester.enterText(find.descendant(of: find.byKey(const Key('qty-97')), matching: find.byType(EditableText)), '3');
    await tap(tester, find.byKey(const Key('hold-bar')));
    await tap(tester, find.byKey(const Key('held-0')));
    expect([qtyOf(state, 99), qtyOf(state, 97)], [1, 0]);
    await tap(tester, find.byKey(const Key('hold-bar')));
    await tap(tester, find.byKey(const Key('held-0')));
    expect([qtyOf(state, 99), qtyOf(state, 97)], [0, 3]);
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
    // «تخطي» on a cash sale leaves the name that was there
    await tap(tester, find.byKey(const Key('issue-print')));
    await tap(tester, find.byKey(const Key('info-skip')));
    await tap(tester, find.byKey(const Key('mode-cancel')));
    expect(find.text('اسم الزبون مطلوب للبيع الآجل'), findsNothing);
    // now the name is prefilled: emptied on a credit sale it is still refused
    await tap(tester, find.text('بيع آجل').last);
    await tap(tester, find.byKey(const Key('credit-zero')));
    await tap(tester, find.byKey(const Key('issue')));
    await tap(tester, find.text('متابعة'));
    await tester.enterText(find.byKey(const Key('info-customer')), '');
    await tap(tester, find.byKey(const Key('info-ok')));
    expect(find.text('اسم الزبون مطلوب للبيع الآجل'), findsOneWidget);
    expect(state.outbox.ops, isEmpty);
    // a credit sale cannot be skipped (web v1277)
    expect(find.byKey(const Key('info-skip')), findsNothing);
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون تجريبي');
    await tap(tester, find.byKey(const Key('info-ok')));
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

  Future<void> read(WidgetTester tester, String code) async {
    await tester.runAsync(() => tester.state<SaleCameraState>(find.byType(SaleCamera)).detected(code));
    await settle(tester);
  }

  Future<void> wait(WidgetTester tester) => tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));

  testWidgets('camera: stays open and adds again and again; an unknown code is offered after a second reading', (tester) async {
    final state = await open(tester);
    await tap(tester, find.bySemanticsLabel('مسح باركود'));
    expect(find.byType(SaleCamera), findsOneWidget);
    await read(tester, '6291041500213');
    expect(qtyOf(state, 100), 1);
    expect(find.byType(SaleCamera), findsOneWidget);
    // the same code still in view is one reading
    await read(tester, '6291041500213');
    expect(qtyOf(state, 100), 1);
    await wait(tester);
    await read(tester, '6291041500213');
    expect(qtyOf(state, 100), 2);
    // two readings to accept a code with no check digit, then two more to believe it is unknown
    final camera = tester.state<SaleCameraState>(find.byType(SaleCamera));
    await wait(tester);   // past the pause after the last accepted code
    await tester.runAsync(() async {
      await camera.detected('999999999');
      await camera.detected('999999999');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await camera.detected('999999999');
      await camera.detected('999999999');
    });
    await settle(tester);
    expect(find.textContaining('باركود غير مسجّل'), findsOneWidget);
    await tap(tester, find.byKey(const Key('cam-add')));
    expect(find.byType(SaleCamera), findsNothing);
    expect(find.text('صنف جديد'), findsOneWidget);
    await tap(tester, find.text('إغلاق').last);
    // typed by hand: the window closes and the item is added
    await tap(tester, find.bySemanticsLabel('مسح باركود'));
    await tester.enterText(find.byKey(const Key('cam-code')), '6291041500213');
    await tap(tester, find.byKey(const Key('cam-search')));
    expect(find.byType(SaleCamera), findsNothing);
    expect(qtyOf(state, 100), 3);
    await tap(tester, find.bySemanticsLabel('مسح باركود'));
    await tap(tester, find.byKey(const Key('cam-close')));
    expect(find.byType(SaleCamera), findsNothing);
    await close(tester, state);
  });

  testWidgets('an item with no price opens the batch window; «إضافة ومسح التالي» goes on to the camera', (tester) async {
    final state = await open(tester, data: (pub, stock) => pub['99']!['price'] = 0);
    await add(tester, 99, 'augmentin');
    expect(find.byKey(const Key('batch-save')), findsOneWidget);
    expect(state.cart.bill.items, isEmpty);
    await tap(tester, find.byKey(const Key('batch-save')));
    expect(find.text('أدخل سعر المادة أولاً'), findsOneWidget);
    expect(state.cart.bill.items, isEmpty);
    await tester.enterText(find.byKey(const Key('batch-price')), '3500');
    await tap(tester, find.byKey(const Key('batch-save')));
    expect(state.cart.bill.items.single.price, 3500);
    webToastClear();
    await add(tester, 99, 'augmentin');
    await tester.enterText(find.byKey(const Key('batch-price')), '3500');
    await tap(tester, find.byKey(const Key('batch-next')));
    expect(qtyOf(state, 99), 2);
    expect(find.byType(SaleCamera), findsOneWidget);
    await tap(tester, find.byKey(const Key('cam-close')));
    await close(tester, state);
  });

  testWidgets('«يوجد بديل ينتهي أبكر»: kept or replaced, and not asked for what is already on the bill', (tester) async {
    // 99 ends in 2029, 100 (same substitute group) in 2027
    final state = await open(tester, data: (pub, stock) {
      pub['99']!['subGid'] = 'g1';
      pub['100']!['subGid'] = 'g1';
    });
    await add(tester, 99, 'augmentin');
    expect(find.text('يوجد بديل ينتهي أبكر'), findsOneWidget);
    await tap(tester, find.text('كلا'));
    expect(qtyOf(state, 99), 1);
    await add(tester, 99, 'augmentin');
    expect(find.text('يوجد بديل ينتهي أبكر'), findsNothing);
    expect(qtyOf(state, 99), 2);
    await tap(tester, find.bySemanticsLabel('حذف المادة'));
    await tap(tester, find.text('حذف').last);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.text('نعم، استبدل'));
    expect(qtyOf(state, 99), 0);
    expect(qtyOf(state, 100), 1);
    await close(tester, state);
  });

  testWidgets('phone settings: the stock guard, the owner over-stock switch and the low-stock number are obeyed', (tester) async {
    // 99 is counted, two on the shelf
    final state = await open(tester, data: (pub, stock) => stock['99']!['counted'] = true);
    final shelf = state.product('99')!['qty'] as num;
    final beyond = shelf.toInt() + 3;
    Future<void> ask(int n) async {
      await tester.enterText(find.descendant(of: find.byKey(const Key('qty-99')), matching: find.byType(TextField)), '$n');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);
    }

    await add(tester, 99, 'augmentin');
    await ask(beyond);
    expect(qtyOf(state, 99), shelf, reason: 'the owner is blocked by default');
    await tester.runAsync(() => state.setGuard(ownOver: true));
    await settle(tester);
    await ask(beyond);
    expect(qtyOf(state, 99), beyond);
    await ask(1);
    await tester.runAsync(() => state.setGuard(on: false, ownOver: false, alert: 7));
    await settle(tester);
    await ask(beyond);
    expect(qtyOf(state, 99), beyond, reason: 'the guard is off');
    expect([state.saleEnv().sgOn, state.saleEnv().ownOver, state.saleEnv().lowAt], [false, false, 7]);
    // kept on the phone
    state.sgOn = true;
    state.sgAlert = 2;
    await tester.runAsync(state.loadGuard);
    expect([state.sgOn, state.sgAlert], [false, 7]);
    await close(tester, state);
  });

  testWidgets('a seller gets no «تسجيل المنتهي» on the expired warning; the manager does', (tester) async {
    void expired(Map<String, Map<String, dynamic>> pub, Map<String, Map<String, dynamic>> stock) => stock['99']!.addAll({
          'qty': 2,
          'bt': {'2020_01': {'q': 2, 'l': 0}},
          'expiryDates': ['2020-01'],
        });
    for (final seller in [false, true]) {
      final state = await open(tester, data: expired, role: seller ? Role(uid: 'u1', name: 'بائع', perms: const {'sell': true, 'stockView': true}) : null);
      await add(tester, 99, 'augmentin');
      expect(find.text('موافق، انتبهت'), findsOneWidget);
      expect(find.text('تسجيل المنتهي'), seller ? findsNothing : findsOneWidget);
      await tap(tester, find.text('موافق، انتبهت'));
      expect(state.cart.bill.items, isEmpty);
      await close(tester, state);
    }
  });

  Future<void> press(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await settle(tester);
    await tap(tester, f);
  }

  String total(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('total'))).data!;
  Finder field(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField));

  testWidgets('manager: part switch, batch arrows, discount chips, rounding, credit and the change calculator are pressed', (tester) async {
    // «تسوية السعر» is offered for a computed or free price only (quickinv.js qiEligible)
    final state = await open(tester, data: (pub, stock) => pub['99']!['pricing'] = 'free');
    await add(tester, 100, 'panadol');
    await press(tester, find.bySemanticsLabel('الدفعة التالية'));
    expect(state.cart.bill.items.single.exp, '2029-03');
    await press(tester, find.bySemanticsLabel('الدفعة السابقة'));
    expect(state.cart.bill.items.single.exp, '2027-02');
    await press(tester, find.descendant(of: line(100), matching: find.text('حبة')));
    expect(state.cart.bill.items.single.unit, 'part');
    await press(tester, find.descendant(of: line(100), matching: find.text('علبة')));
    expect(state.cart.bill.items.single.unit, 'pack');
    await press(tester, find.bySemanticsLabel('حذف المادة'));
    await tap(tester, find.text('حذف'));

    await add(tester, 99, 'augmentin');
    await press(tester, find.text('خصم').last);
    await press(tester, find.text('سعر الكلفة'));
    // as on the web (posDiscForCost, posDiscForMax): from 5,000 up the net is a
    // whole thousand above the cost of 4,500
    expect(total(tester), '5,000');
    await tester.enterText(field('discount'), '');
    await settle(tester);
    await press(tester, find.textContaining('أعلى خصم بدون خسارة'));
    expect(total(tester), '5,000');
    await tester.enterText(field('discount'), '100');
    await settle(tester);
    expect(total(tester), '5,650');
    await press(tester, find.text('تسوية السعر'));
    expect(state.cart.roundActive, true);
    expect(total(tester), isNot('5,650'));
    await press(tester, find.text('إلغاء التسوية'));
    expect(total(tester), '5,650');
    await tester.enterText(field('discount'), '');
    await settle(tester);

    await press(tester, find.text('بيع آجل').last);
    await press(tester, find.byKey(const Key('credit-zero')));
    expect(state.cart.credit, true);
    await tester.enterText(field('paid'), '');
    await settle(tester);

    await press(tester, find.text('حاسبة الباقي').last);
    if (find.byKey(const Key('received')).evaluate().isEmpty) await press(tester, find.byKey(const Key('calc-switch')));
    await press(tester, find.image(const AssetImage('assets/notes/n5000.jpg')));
    await press(tester, find.image(const AssetImage('assets/notes/n1000.jpg')));
    expect(state.cart.received, '6000');
    expect(find.text('250 د.ع'), findsOneWidget);
    await press(tester, find.text('مسح'));
    expect(state.cart.received, '');
    await press(tester, find.text('مطابق'));
    expect(state.cart.received, '5750');
    await close(tester, state);
  });

  testWidgets('seller: the controls a seller gets are pressed; the manager-only ones are absent; limits refuse', (tester) async {
    final state = await open(tester, role: const Role(uid: 'u1', name: 'بائع', perms: {'sell': true, 'stockView': true}), data: (pub, stock) => stock['99']!['counted'] = true);
    await add(tester, 99, 'augmentin');
    // the stock line is shown to read, without the pencil and opens nothing
    await press(tester, find.byKey(const Key('stock-99')));
    expect(find.text('مخزن المادة'), findsNothing);
    expect(find.byKey(const Key('count-99')), findsNothing);
    await press(tester, find.bySemanticsLabel('زيادة'));
    expect(qtyOf(state, 99), 2);
    // two on the shelf: a third is refused
    await press(tester, find.bySemanticsLabel('زيادة'));
    expect(qtyOf(state, 99), 2);
    webToastClear();
    await press(tester, find.bySemanticsLabel('إنقاص'));
    expect(qtyOf(state, 99), 1);
    await press(tester, find.byKey(const Key('batch-99-0')));
    expect(find.text('حفظ التعديل'), findsOneWidget);
    await press(tester, find.byKey(const Key('batch-save')));

    await press(tester, find.text('خصم').last);
    expect(find.text('سعر الكلفة'), findsNothing);
    await tester.enterText(field('discount'), '5000');
    await settle(tester);
    await press(tester, find.byKey(const Key('issue')));
    expect(find.textContaining(RegExp('الخصم يتجاوز الحد المسموح|لا يُسمح بخصم')), findsOneWidget);
    expect(state.outbox.ops, isEmpty, reason: 'nothing was issued');
    await tap(tester, find.text('حسناً'));
    await tester.enterText(field('discount'), '');
    await settle(tester);

    await press(tester, find.bySemanticsLabel('معاينة الفاتورة'));
    await press(tester, find.byKey(const Key('peek-back')));
    await press(tester, find.bySemanticsLabel('فتح الكاميرا تلقائياً'));
    expect(await state.pref('p2AutoCam'), '1');
    await press(tester, find.bySemanticsLabel('فتح الكاميرا تلقائياً'));
    webToastClear();
    await press(tester, find.bySemanticsLabel('مسح باركود'));
    await press(tester, find.byKey(const Key('cam-close')));
    await press(tester, find.byKey(const Key('hold-bar')));
    await press(tester, find.text('تعليق الفاتورة').last);
    webToastClear();
    await press(tester, find.byKey(const Key('hold-bar')));
    await press(tester, find.byKey(const Key('held-0')));
    expect(qtyOf(state, 99), 1);
    webToastClear();
    await press(tester, find.byKey(const Key('issue')));
    for (var i = 0; i < 40 && find.text('صدرت الفاتورة').evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(find.text('صدرت الفاتورة'), findsOneWidget);
    expect(state.outbox.ops.length, 1, reason: 'stored to be sent');
    await press(tester, find.byKey(const Key('done-print')));
    await press(tester, find.byKey(const Key('mode-cancel')));
    await press(tester, find.byKey(const Key('done-new')));
    expect(find.text('صدرت الفاتورة'), findsNothing);
    expect(state.cart.bill.items, isEmpty);
    await close(tester, state);
  });

  testWidgets('«بيع سريع» from the menu: the screen as new again, the bill kept', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    await tap(tester, find.text('بيع آجل').last);
    await tester.enterText(find.descendant(of: find.byKey(const Key('paid')), matching: find.byType(TextField)), '1000');
    await settle(tester);
    expect(state.cart.credit, true);
    await openMenu(tester);
    await tap(tester, find.text('بيع سريع'));
    expect([state.cart.credit, state.cart.paidNow, qtyOf(state, 99)], [false, '', 1]);
    await close(tester, state);
  });

  testWidgets('«لم تجد المادة؟»: the form, its checks, and nothing while writing is off', (tester) async {
    final state = await open(tester);
    // this phone has no cloud: what is sent stays waiting
    await tester.enterText(search, 'zzzz');
    await settle(tester);
    await tap(tester, find.byKey(const Key('miss-link')));
    expect(find.text('تسجيل طلب غير متوفر'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('miss-item')), '');
    await tap(tester, find.byKey(const Key('miss-save')));
    expect(find.text('اكتب اسم المادة'), findsOneWidget);
    // a close name in the catalogue is offered first
    await tester.enterText(find.byKey(const Key('miss-item')), 'augmentin');
    await settle(tester);
    await tap(tester, find.byKey(const Key('miss-save')));
    expect(find.textContaining('توجد مادة مشابهة'), findsOneWidget);
    await tap(tester, find.byKey(const Key('miss-sug-99')));
    expect(find.textContaining('تم اختيار المادة'), findsOneWidget);
    await tap(tester, find.byKey(const Key('miss-alt-other')));
    await tap(tester, find.byKey(const Key('miss-why-price')));
    await tester.ensureVisible(find.byKey(const Key('miss-rx')));
    await tap(tester, find.byKey(const Key('miss-rx')));
    await tester.ensureVisible(find.byKey(const Key('miss-phone')));
    await tester.enterText(find.byKey(const Key('miss-phone')), '0770 000 0000');
    await tap(tester, find.byKey(const Key('miss-save')));
    expect(find.byKey(const Key('miss-save')), findsNothing);
    final kept = state.missed.waiting.single['rec'] as Map;
    expect([kept['pid'], kept['alt'], kept['reason'], kept['rx'], kept['phone'], kept['status'], kept['qty'], kept['by']], [99, 'other', 'price', true, '07700000000', 'open', 1, 'المدير']);
    // the switch off: nothing is kept or sent
    await tester.runAsync(() => state.outbox.setSelling(false));
    await settle(tester);
    webToastClear();
    await tap(tester, find.byKey(const Key('miss-link')));
    await tester.enterText(find.byKey(const Key('miss-item')), 'مادة أخرى');
    await tap(tester, find.byKey(const Key('miss-save')));
    expect(find.textContaining('يحتاج تفعيل'), findsOneWidget);
    expect(state.missed.waiting.length, 1);
    await tap(tester, find.byKey(const Key('miss-cancel')));
    await close(tester, state);
  });
}
