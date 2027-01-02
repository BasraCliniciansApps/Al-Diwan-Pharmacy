// RTL home and item card, owner against staff, with a large system font forced.
// Also saves screenshots (real fonts) to build/screenshots for comparison.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:diwan_next/ui/web/overlays.dart';
import 'package:diwan_next/core/discount.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/stock.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/purchase_entry.dart';
import 'package:diwan_next/ui/screens/list_pay_form.dart';
import 'package:diwan_next/ui/screens/supplier_pay_form.dart';
import 'package:diwan_next/ui/screens/calc.dart';
import 'package:diwan_next/ui/screens/item_form.dart';
import 'package:diwan_next/ui/screens/item_sheet.dart';
import 'package:diwan_next/ui/screens/sale.dart';
import 'package:diwan_next/ui/widgets/common.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diwan_next/data/image_store.dart';
import 'package:diwan_next/data/image_upload.dart';
import 'package:diwan_next/ui/image_queue.dart';

import 'package:diwan_next/ui/print/job.dart';
import 'package:diwan_next/ui/screens/stock_forms.dart';
import 'package:diwan_next/ui/widgets/payments.dart';
import 'package:diwan_next/ui/stock_changes.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/screens/issued.dart';
import 'support.dart';
import 'purchases_test.dart' show seedPurchases, buyer;

final owner = Role.owner(ownerUid);
const editor = Role(uid: 's1', name: 'موظف', perms: {'sell': true, 'stockView': true, 'stockEdit': true, 'scan': true, 'scanDisc': true});
const seller = Role(uid: 's2', name: 'بائع', perms: {'sell': true, 'stockView': true});

void main() {
  late LocalDb db;
  setUpAll(() async {
    await loadAppFonts();
    db = await tempDb(noIsolate: true);
  });

  final shotKey = GlobalKey();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<TestState> open(WidgetTester tester, Role? role, {LocalDb? own, CloudWriter? writer, DateTime Function()? now, FakeRemote? server, Map<String, Json> stockOver = const {}, Map<String, Json> pubOver = const {}, ImageStore? images}) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final state = TestState(own ?? db, writer: writer, now: now, server: server, images: images);
    final d = sampleData();
    if (role == null) {
      state.booting = false;
    } else {
      state.seed(role, pub: {...d.pub, for (final e in pubOver.entries) e.key: {...?d.pub[e.key], ...e.value}}, stock: {...d.stock, ...stockOver}, cost: role.owner ? d.cost : const {});
    }
    await tester.pumpWidget(RepaintBoundary(key: shotKey, child: DiwanApp(state)));
    await settle(tester);
    return state;
  }

  Future<void> shot(WidgetTester tester, String name) async {
    await settle(tester);
    await tester.runAsync(() async {
      final boundary = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('build/screenshots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  /// Ends a test: flushes timers so none stays pending.
  Future<void> close(WidgetTester tester, TestState state) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
    state.dispose();
    await tester.pump(const Duration(seconds: 1));
    debugDisableShadows = true;
  }

  Future<void> longSettle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await settle(tester);
    }
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(); // the scroll has to be laid out before the tap
    await tester.tap(f);
    await longSettle(tester);
  }

  /// Rendering and the PDF run on real time.
  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue);
    await longSettle(tester);
  }

  testWidgets('login screen', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, null);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    await shot(tester, 'login');
    await close(tester, state);
  });

  testWidgets('owner home is RTL, fixed font size, unbuilt tiles disabled', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, owner);
    final context = tester.element(find.text('مخزن'));
    expect(Directionality.of(context), TextDirection.rtl);
    expect(MediaQuery.textScalerOf(context), TextScaler.noScaling);
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-pos'))).onTap, isNotNull);
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-bill'))).onTap, isNotNull);
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-purch'))).onTap, isNotNull);
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-stock'))).onTap, isNotNull);
    expect(find.text('مبيعات اليوم'), findsOneWidget);
    expect(find.byKey(const Key('tile-gear')), findsOneWidget);
    // RTL: the first tile is on the right
    expect(tester.getCenter(find.byKey(const Key('tile-pos'))).dx, greaterThan(tester.getCenter(find.byKey(const Key('tile-bill'))).dx));
    expect(tester.takeException(), isNull);
    await shot(tester, 'owner_home');
    await close(tester, state);
  });

  testWidgets('staff home hides what the role cannot use', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, seller);
    expect(find.byKey(const Key('tile-gear')), findsNothing);
    expect(find.byKey(const Key('tile-scan')), findsNothing);
    expect(find.byKey(const Key('tile-calc')), findsNothing);
    expect(find.byKey(const Key('tile-stock')), findsOneWidget);
    expect(find.text('مبيعات اليوم'), findsNothing);
    expect(tester.takeException(), isNull);
    await shot(tester, 'staff_home');
    await close(tester, state);
  });

  Future<void> openStock(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('tile-stock')));
    await settle(tester);
  }

  testWidgets('stock list: price at a fixed place, search narrows', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, owner);
    await openStock(tester);
    final prices = find.byKey(const Key('price'));
    expect(prices, findsWidgets);
    expect(tester.getTopLeft(prices.at(0)).dy, tester.getTopLeft(prices.at(1)).dy);
    expect(find.text('عبوة'), findsWidgets);
    expect(tester.takeException(), isNull);
    await shot(tester, 'owner_stock');
    await tester.enterText(find.byType(TextField).first, 'panadol');
    await settle(tester);
    expect(find.byKey(const Key('price')), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('item card for the owner shows cost and profit', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, owner);
    await openStock(tester);
    await tester.tap(find.text('Panadol Extra 500mg'));
    await settle(tester);
    expect(find.byKey(const Key('adminBox')), findsOneWidget);
    for (final word in ['2', 'عبوة', '3', 'جزء']) {
      expect(find.descendant(of: find.byKey(const Key('qty-count')), matching: find.text(word)), findsOneWidget);
    }
    await shot(tester, 'owner_sheet');
    await tester.ensureVisible(find.byKey(const Key('pricing')));
    await tester.tap(find.byKey(const Key('pricing')));
    await settle(tester);
    expect(find.text('سعر الشراء'), findsOneWidget);
    expect(find.text('الربح'), findsOneWidget);
    expect(find.textContaining('آخر وارد'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shot(tester, 'owner_sheet_pricing');
    await close(tester, state);
  });

  testWidgets('item card for staff shows no cost or profit', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, editor);
    await openStock(tester);
    await tester.tap(find.text('Panadol Extra 500mg'));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('pricing')));
    await tester.tap(find.byKey(const Key('pricing')));
    await settle(tester);
    expect(find.text('طريقة التسعير'), findsOneWidget);
    expect(find.text('سعر الشراء'), findsNothing);
    expect(find.text('سعر الشراء الحالي'), findsNothing);
    expect(find.text('الربح'), findsNothing);
    // as the web: whoever edits the stock sees the last receipt line
    expect(find.text('آخر وارد'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shot(tester, 'staff_sheet');
    await close(tester, state);
  });

  testWidgets('staff without stock editing gets no admin box', (tester) async {
    final state = await open(tester, seller);
    await openStock(tester);
    expect(find.text('عبوة'), findsNothing);
    await tester.tap(find.text('Panadol Extra 500mg'));
    await settle(tester);
    expect(find.byKey(const Key('adminBox')), findsNothing);
    expect(find.byKey(const Key('sheetPrice')), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('alternatives open in the same sheet', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, owner);
    final d = sampleData();
    d.pub['99']!['activeIngredient'] = 'caffeine / paracetamol';
    d.pub['98']!['activeIngredient'] = 'Caffeine and Paracetamol 65 mg';
    state.seed(owner, pub: d.pub, stock: d.stock, cost: d.cost);
    await openStock(tester);
    await tester.tap(find.text('Panadol Extra 500mg'));
    await settle(tester);
    Future<void> scrollTo(String key) async {
      final list = find.descendant(of: find.byType(ItemCard), matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.byKey(Key(key)), 200, scrollable: list);
      await settle(tester);
    }

    await scrollTo('alt-99');
    expect(find.text('بدائل بنفس المادة الفعالة (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shot(tester, 'alternatives');
    await tester.tap(find.byKey(const Key('alt-99')));
    await settle(tester);
    await scrollTo('alt-100');
    expect(find.byKey(const Key('alt-99')), findsNothing);
    await close(tester, state);
  });

  testWidgets('labels tile: chooses the items itself and offers codes for those without', (tester) async {
    debugDisableShadows = false;
    await open(tester, owner);
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('tile-lbl')));
    await tester.tap(find.byKey(const Key('tile-lbl')));
    await settle(tester);
    expect(find.byKey(const Key('lb-src')), findsOneWidget);
    expect(find.byKey(const Key('lb-add')), findsOneWidget);
    debugDisableShadows = true;
  });

  testWidgets('price calculator', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, owner);
    showPriceCalc(tester.element(find.byKey(const Key('tile-calc'))));
    await settle(tester);
    await tester.enterText(find.byType(TextField).first, '12000');
    await settle(tester);
    expect(find.text('15,500 د.ع'), findsOneWidget);
    await shot(tester, 'calc');
    await close(tester, state);
  });


  testWidgets('invoices page: tabs, search, a date, deleting, debt, reports, settings and the header tools', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    for (final (id, date, more) in [
      ('a', '2026-12-26', <String, Object>{'customer': 'زبون تجريبي', 'paid': '0'}),
      ('c', '2026-12-10', <String, Object>{'cancelled': true}),
    ]) {
      server.put('pharmacy_invoices', id, {'id': id, 'no': 'INV-1ABC-000$id', 'issued': true, 'date': date, 'items': [{'name': 'Sample $id', 'qty': 2, 'price': 1000}], 'total': 2000, 'paid': '', 'byUid': 'u9', '_su': 1, ...more});
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-bill')));
    expect(find.text('المعروض 2 فاتورة.'), findsOneWidget);
    await shot(tester, 'bill_issued');

    await tester.enterText(find.byKey(const Key('bill-search')), 'زبون تجريبي');
    await longSettle(tester);
    expect(find.byKey(const Key('inv-a')), findsOneWidget);
    expect(find.byKey(const Key('inv-c')), findsNothing);
    await tester.enterText(find.byKey(const Key('bill-search')), 'zzz');
    await longSettle(tester);
    expect(find.text('لا توجد فواتير صادرة بعد.'), findsOneWidget);
    // an outside reader: the whole number and Enter
    await tester.enterText(find.byKey(const Key('bill-search')), 'inv-1abc-000a');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('bill-popup')), findsOneWidget);
    await shot(tester, 'bill_popup');
    // the phone's back button closes the pop-up, and only it
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.byKey(const Key('bill-popup')), findsNothing);
    expect(find.byKey(const Key('bill-search')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('bill-search')), '');
    await longSettle(tester);

    // no date chosen: said, nothing loaded
    // a notice leaves by itself: look before the long settle
    await tester.ensureVisible(find.byKey(const Key('bill-older-load')));
    await tester.tap(find.byKey(const Key('bill-older-load')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('اختر التاريخ أولاً'), findsOneWidget);
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bill-older-from')));
    await shot(tester, 'date_card');
    await tap(tester, find.text('تعيين'));
    await tester.tap(find.byKey(const Key('bill-older-load')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('تم التحميل'), findsOneWidget);
    await longSettle(tester);

    // deleting: with writing off it is refused; then asked, and «تراجع» keeps it
    await tap(tester, find.byKey(const Key('card-delete-c')));
    await tap(tester, find.text('احذف نهائياً'));
    expect(find.text('البيع غير مفعّل على هذا الهاتف'), findsOneWidget);
    expect(writer.calls, 0);
    await tap(tester, find.text('حسناً'));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('card-delete-c')));
    await shot(tester, 'bill_delete');
    await tap(tester, find.text('تراجع'));
    expect(find.byKey(const Key('inv-c')), findsOneWidget);
    await tap(tester, find.byKey(const Key('card-delete-c')));
    await tap(tester, find.text('احذف نهائياً'));
    await longSettle(tester);
    expect(find.byKey(const Key('inv-c')), findsNothing);
    expect(server.col('pharmacy_invoices')['c']!['deleted'], true);
    expect(server.col('pharmacy_trash')['invoice_c'], isNotNull);

    // the debt tab and its window
    await tester.ensureVisible(find.byKey(const Key('bill-tab-debt')));
    await tap(tester, find.byKey(const Key('bill-tab-debt')));
    expect(find.text('2,000 د.ع'), findsOneWidget);
    await shot(tester, 'bill_debt');
    await tap(tester, find.byKey(const Key('debt-pay-a')));
    await shot(tester, 'bill_pay');
    await tap(tester, find.byKey(const Key('pay-cancel')));
    expect(state.outbox.ops, isEmpty);

    await tester.ensureVisible(find.byKey(const Key('bill-tab-reports')));
    await tap(tester, find.byKey(const Key('bill-tab-reports')));
    await tap(tester, find.byKey(const Key('range-all')));
    expect(find.descendant(of: find.byKey(const Key('rep-الفواتير')), matching: find.text('1')), findsOneWidget);
    await shot(tester, 'bill_reports');

    await tester.ensureVisible(find.byKey(const Key('bill-tab-settings')));
    await tap(tester, find.byKey(const Key('bill-tab-settings')));
    await tap(tester, find.text('محتوى الفاتورة'));
    await shot(tester, 'bill_settings');

    // the header's search, on any page
    await tap(tester, find.bySemanticsLabel('بحث شامل'));
    await tester.enterText(find.byKey(const Key('global-q')), 'brufen');
    await longSettle(tester);
    await shot(tester, 'global_search');
    expect(find.textContaining('Brufen'), findsWidgets);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('invoices page of a seller: no bar, and the eye opens the receipt in a pop-up', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', {'id': 'a', 'no': 'INV-1ABC-000a', 'issued': true, 'date': '2026-12-26', 'items': [{'name': 'Sample', 'qty': 1, 'price': 1000}], 'total': 1000, 'paid': '', 'byUid': 's2', '_su': 1});
    final state = await open(tester, seller, own: own, server: server, writer: FakeWriter(server));
    unawaited(state.invoices.start(seller));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-bill')));
    for (final name in ['issued', 'debt', 'reports', 'settings']) {
      expect(find.byKey(Key('bill-tab-$name')), findsNothing);
    }
    // the state in the card's corner
    expect(find.descendant(of: find.byKey(const Key('card-state-a')), matching: find.text('متزامنة')), findsOneWidget);
    await tap(tester, find.byKey(const Key('card-view-a')));
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('bill-popup')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  Json invoice(String id, String by, {num paid = -1, bool cancelled = false, String no = '', String customer = '', int at = 0}) => {
        'id': id, 'no': no.isEmpty ? 'INV-1ABC-000$id' : no, 'issued': true, 'cancelled': cancelled, 'date': '2026-12-20', 'issuedTs': '2026-12-20T09:00:${'${at % 60}'.padLeft(2, '0')}.000Z', 'customer': customer,
        'items': [{'pid': 99, 'name': 'Augmentin 1g', 'qty': 1, 'price': 1000}], 'total': 1000, 'paid': paid < 0 ? '' : paid, 'byUid': by, '_su': 1 + at,
      };

  testWidgets('invoices page of a seller: unsent sales, the header tools, a refused cancel and signing out', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final data = sampleData();
    for (final e in data.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(data.stock[e.key]!));
    }
    server.put('pharmacy_invoices', 'a', invoice('a', 's2'));
    final writer = FakeWriter(server);
    final state = await open(tester, seller, own: own, server: server, writer: writer);
    unawaited(state.invoices.start(seller));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-bill')));

    // no «scan» right: no scan button; the search opens an item and closes
    expect(find.bySemanticsLabel('مسح باركود'), findsNothing);
    await tap(tester, find.bySemanticsLabel('بحث شامل'));
    await tester.enterText(find.byKey(const Key('global-q')), 'brufen');
    await longSettle(tester);
    await tap(tester, find.textContaining('Brufen').last);
    expect(find.byKey(const Key('global-q')), findsNothing);
    expect(find.textContaining('Brufen'), findsWidgets);
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    await tap(tester, find.bySemanticsLabel('بحث شامل'));
    await tap(tester, find.bySemanticsLabel('إغلاق').last);
    expect(find.byKey(const Key('global-q')), findsNothing);

    // a sale the server refuses
    Future<String> refused() async {
      final before = {for (final o in state.outbox.ops) o.inv};
      writer.mode = Mode.deny;
      state.cart.clear();
      state.cart.add(99, 'pack', 1);
      unawaited(state.issue(state.cart.bill).then((_) {}, onError: (Object _) {}));
      await longSettle(tester);
      final op = state.outbox.ops.firstWhere((o) => !before.contains(o.inv));
      expect(op.failed, isTrue);
      writer.mode = Mode.ok;
      return op.inv;
    }

    var id = await refused();
    // issued while the page was open: listed without leaving it, «لم تُزامن» in its corner
    expect(find.byKey(Key('inv-$id')), findsOneWidget);
    expect(find.descendant(of: find.byKey(Key('card-state-$id')), matching: find.text('لم تُزامن')), findsOneWidget);
    await shot(tester, 'bill_unsynced_card');
    // it asks before showing or printing what the server does not have
    await tap(tester, find.byKey(Key('card-view-$id')));
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    await tap(tester, find.byKey(const Key('print')));
    expect(find.text('الفاتورة مرفوضة'), findsOneWidget);
    await tap(tester, find.text('إلغاء'));
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.byKey(const Key('bill-popup')), findsNothing);
    // the arrows send this phone's own sale again at once
    await tap(tester, find.byKey(Key('card-state-$id')));
    expect(state.outbox.ops, isEmpty);
    expect(server.col('pharmacy_invoices')[id], isNotNull);
    expect(find.descendant(of: find.byKey(Key('card-state-$id')), matching: find.text('متزامنة')), findsOneWidget);

    // solved by hand: from the pending line, every list of what waits
    id = await refused();
    await tap(tester, find.byKey(const Key('pending')));
    await tap(tester, find.text('تم حلها يدوياً'));
    await tap(tester, find.text('نعم، حُلّت'));
    expect(state.outbox.ops, isEmpty);
    await tester.binding.handlePopRoute();
    await longSettle(tester);

    // «إلغاء الفاتورة» is in the edit only, and not there without «cancelOwn»
    expect(find.text('إلغاء الفاتورة'), findsNothing);
    await tap(tester, find.byKey(const Key('card-edit-a')));
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isNotEmpty);
    expect(find.byKey(const Key('cancel-invoice-edit')), findsNothing);
    Object? refusal;
    unawaited(state.cancelInvoice('a').then((_) {}, onError: (Object e) => refusal = e));
    await longSettle(tester);
    expect('$refusal', contains('لا تملك صلاحية إلغاء'));
    expect(server.col('pharmacy_invoices')['a']!['cancelled'], isFalse);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('invoices page: «فواتيره فقط» shows the own invoices, and signing out asks first', (tester) async {
    debugDisableShadows = false;
    const mine = Role(uid: 's3', name: 'بائع', perms: {'sell': true, 'ownInv': true});
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', invoice('a', 's3'));
    server.put('pharmacy_invoices', 'b', invoice('b', 'someone-else'));
    final state = await open(tester, mine, own: own, server: server, writer: FakeWriter(server));
    unawaited(state.invoices.start(mine));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-bill')));
    expect(find.byKey(const Key('inv-a')), findsOneWidget);
    expect(find.byKey(const Key('inv-b')), findsNothing);
    // no «stockView»: neither search nor bell
    expect(find.bySemanticsLabel('بحث شامل'), findsNothing);
    expect(find.bySemanticsLabel('التنبيهات'), findsNothing);
    await tap(tester, find.bySemanticsLabel('القائمة'));
    expect(find.text('الإعدادات'), findsWidgets);
    await tap(tester, find.text('تسجيل الخروج'));
    await tap(tester, find.text('تسجيل الخروج').last);
    expect(state.role, isNull);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('invoices page: search, debts and reports reach past the newest 300', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'old', {...invoice('old', ownerUid, no: 'INV-OLD-7777'), 'issuedTs': '2025-01-01T09:00:00.000Z', 'date': '2025-01-01'});
    for (var i = 0; i < 301; i++) {
      server.put('pharmacy_invoices', 'n$i', invoice('n$i', ownerUid, at: i));
    }
    server.put('pharmacy_invoices', 'owed', invoice('owed', ownerUid, paid: 0, customer: 'زبون تجريبي', at: 59));
    server.put('pharmacy_invoices', 'olddebt', {...invoice('olddebt', ownerUid, paid: 0, customer: 'زبون قديم'), 'issuedTs': '2025-01-02T09:00:00.000Z', 'date': '2025-01-02'});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    state.engine.seedRole(owner);
    unawaited(state.invoices.start(owner));
    await tester.runAsync(() => state.outbox.setSelling(true));
    for (var i = 0; i < 20 && state.invoiceView.length < 304; i++) {
      await longSettle(tester);
    }
    expect(state.invoiceView.length, 304);
    await tap(tester, find.byKey(const Key('tile-bill')));
    await tester.enterText(find.byKey(const Key('bill-search')), 'OLD-7777');
    await longSettle(tester);
    expect(find.byKey(const Key('inv-old')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('bill-tab-debt')));
    await tap(tester, find.byKey(const Key('bill-tab-debt')));
    // older than the newest 300, and still owed
    expect(find.text('2,000 د.ع'), findsOneWidget);
    expect(find.byKey(const Key('debt-pay-olddebt')), findsOneWidget);
    await tap(tester, find.byKey(const Key('debt-pay-owed')));
    await tester.enterText(find.byKey(const Key('pay-amount')), '400');
    await tap(tester, find.byKey(const Key('pay-ok')));
    expect('${server.col('pharmacy_invoices')['owed']!['paid']}', '400');
    await tester.ensureVisible(find.byKey(const Key('bill-tab-reports')));
    await tap(tester, find.byKey(const Key('bill-tab-reports')));
    await tap(tester, find.byKey(const Key('range-all')));
    expect(find.descendant(of: find.byKey(const Key('rep-الفواتير')), matching: find.text('304')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('invoices page: deleting with no answer, and with an unsent operation', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final data = sampleData();
    for (final e in data.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(data.stock[e.key]!));
    }
    server.put('pharmacy_invoices', 'a', invoice('a', ownerUid));
    server.put('pharmacy_invoices', 'c', invoice('c', ownerUid, cancelled: true));
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    unawaited(state.invoices.start(owner));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-bill')));

    writer.mode = Mode.hang;
    await tap(tester, find.byKey(const Key('card-delete-c')));
    await tap(tester, find.text('احذف نهائياً'));
    await tester.pump(const Duration(seconds: 13));
    await longSettle(tester);
    expect(find.textContaining('قد تكون الفاتورة حُذفت أو لم تُحذف'), findsOneWidget);
    await tap(tester, find.text('حسناً'));

    // a cancel that has not been sent holds the delete back
    writer.mode = Mode.offline;
    unawaited(state.cancelInvoice('a').then((_) {}, onError: (Object _) {}));
    await longSettle(tester);
    expect(state.outbox.cancelPending('a'), isTrue);
    await tap(tester, find.byKey(const Key('card-delete-a')));
    await tap(tester, find.text('احذف نهائياً'));
    expect(find.textContaining('عملية لم تُرسل بعد'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    expect(server.col('pharmacy_invoices')['a']!['deleted'], isNot(true));
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('invoices page: the live settings, the excluded items and the stock report', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final data = sampleData();
    for (final e in data.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
    }
    server.put('pharmacy_moves', 'm1', {'key': 'm1', 'kind': 'sale', 'no': 'INV-1', 'by': 'بائع', 'ts': '2026-12-25T09:00:00.000Z', 'lines': [{'p': 97, 'q': 5, 'l': 0, 'dq': -1, 'dl': 0}]});
    server.put('pharmacy_moves', 'm2', {'key': 'm2', 'kind': 'sale', 'no': 'INV-2', 'by': 'بائع', 'ts': '2026-12-26T09:00:00.000Z', 'lines': [{'p': 97, 'q': 2, 'l': 0, 'dq': -1, 'dl': 0}]});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    state.engine.seedRole(owner);
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-bill')));
    await tester.ensureVisible(find.byKey(const Key('bill-tab-settings')));
    await tap(tester, find.byKey(const Key('bill-tab-settings')));
    for (final title in ['هوية الفاتورة', 'التوقيع والختم', 'محتوى الفاتورة', 'شاشة البيع']) {
      await tap(tester, find.text(title));
    }
    // writing is off: the box does not take typing, the switch only says so
    expect(tester.widget<TextField>(find.byKey(const Key('meta-addr'))).readOnly, isTrue);
    await tap(tester, find.byKey(const Key('sw-exp')));
    expect(server.col('pharmacy')['metadata'], isNull);
    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);

    // nothing saved by the web yet: refused, so that the other fields are not lost
    await tap(tester, find.byKey(const Key('sw-exp')));
    expect(find.textContaining('احفظها مرة واحدة من الموقع'), findsOneWidget);
    expect(server.col('pharmacy')['metadata'], isNull);
    await tap(tester, find.text('حسناً'));
    server.put('pharmacy', 'metadata', {'invMeta': {'foot': 'سطر تجريبي'}, 'scan': {'posCount': false}});

    await tester.ensureVisible(find.byKey(const Key('meta-addr')));
    await tester.enterText(find.byKey(const Key('meta-addr')), 'البصرة - عنوان تجريبي');
    await tester.pump(const Duration(milliseconds: 1600));
    await longSettle(tester);
    expect((server.col('pharmacy')['metadata']!['invMeta'] as Map)['addr'], 'البصرة - عنوان تجريبي');
    expect(state.invMeta.addr, 'البصرة - عنوان تجريبي');
    await tap(tester, find.byKey(const Key('sw-exp')));
    expect(state.invMeta.showExpiry, isFalse);
    await tap(tester, find.byKey(const Key('sw-count')));
    expect((server.col('pharmacy')['metadata']!['scan'] as Map)['posCount'], true);

    await tap(tester, find.byKey(const Key('sign-clear')));
    await tap(tester, find.text('إلغاء'));

    await tester.ensureVisible(find.byKey(const Key('rn-q')));
    await tester.enterText(find.byKey(const Key('rn-q')), 'brufen');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('rn-add-97')));
    expect(server.col('pharmacy_products')['97']!['noRound'], true);
    await tap(tester, find.byKey(const Key('rn-x-97')));
    await shot(tester, 'bill_exclude_ask');
    await tap(tester, find.text('نعم، أزل'));
    expect(server.col('pharmacy_products')['97']!.containsKey('noRound'), isFalse);

    await tester.ensureVisible(find.byKey(const Key('bill-tab-reports')));
    await tap(tester, find.byKey(const Key('bill-tab-reports')));
    await tap(tester, find.text('تقرير تطابق المخزون'));
    expect(find.textContaining('فروقات بين الحركات (1)'), findsOneWidget);
    await shot(tester, 'bill_recon');
    await tap(tester, find.text('إغلاق'));
    // left before the second and a half is over: still saved
    await tester.ensureVisible(find.byKey(const Key('bill-tab-settings')));
    await tap(tester, find.byKey(const Key('bill-tab-settings')));
    await tester.ensureVisible(find.byKey(const Key('meta-phone')));
    await tester.enterText(find.byKey(const Key('meta-phone')), '0700 000 0000');
    Navigator.of(tester.element(find.byKey(const Key('meta-phone')))).pop();
    await longSettle(tester);
    expect((server.col('pharmacy')['metadata']!['invMeta'] as Map)['phone'], '0700 000 0000');
    expect((server.col('pharmacy')['metadata']!['invMeta'] as Map)['foot'], 'سطر تجريبي');
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('the header never throws away a form without its own question', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    seedPurchases(server);
    final state = await open(tester, owner, own: own, server: server, writer: FakeWriter(server));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);
    await tester.runAsync(() => state.purchases.open());
    await longSettle(tester);
    final navigator = Navigator.of(tester.element(find.byKey(const Key('tile-bill'))));
    Future<void> push(Widget form) async {
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => form)));
      await longSettle(tester);
    }

    Future<void> goHome() async {
      await tap(tester, find.bySemanticsLabel('القائمة'));
      await tap(tester, find.text('الرئيسية'));
    }

    // the two payment forms ask, keep their page on «رجوع», and go when agreed
    for (final Widget form in [const SupplierPayScreen(), const ListPayScreen(supplier: 'Sample Store')]) {
      await push(form);
      await goHome();
      expect(find.text('إلغاء التسديد؟'), findsOneWidget, reason: '${form.runtimeType}');
      await tap(tester, find.text('رجوع'));
      expect(find.byType(form.runtimeType), findsOneWidget);
      // signing out walks the same way
      await tap(tester, find.bySemanticsLabel('القائمة'));
      await tap(tester, find.text('تسجيل الخروج'));
      await tap(tester, find.text('تسجيل الخروج').last);
      expect(find.text('إلغاء التسديد؟'), findsOneWidget);
      expect(state.role, isNotNull);
      await tap(tester, find.text('نعم، إلغاء'));
      expect(find.byType(form.runtimeType), findsNothing);
    }

    await push(const NewItemScreen());
    await tester.enterText(find.byKey(const Key('new-name')), 'Sample New');
    await longSettle(tester);
    await goHome();
    expect(find.text('تجاهل المادة الجديدة؟'), findsOneWidget);
    await tap(tester, find.text('متابعة الإدخال'));
    expect(find.byType(NewItemScreen), findsOneWidget);
    await goHome();
    await tap(tester, find.text('تجاهل'));
    expect(find.byType(NewItemScreen), findsNothing);

    // nothing to lose: the purchase draft is kept on the phone, the stock forms
    // hold one number; both leave at once when no save is running
    await push(const PurchaseEntryScreen());
    await goHome();
    expect(find.byType(PurchaseEntryScreen), findsNothing);
    await push(const CountScreen(97));
    await goHome();
    expect(find.byType(CountScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('selling: practice while the switch is off, then issue and see it in «الصادرة»', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final state = await open(tester, owner, own: own);
    await tester.tap(find.byKey(const Key('tile-pos')));
    await longSettle(tester);
    expect(find.text('امسح باركود أو اكتب اسم المادة للبدء'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'augmentin');
    await settle(tester);
    await tester.tap(find.byKey(const Key('result-99')));
    await longSettle(tester);
    expect(find.byKey(const Key('line-99-pack')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('total'))).data, '5,750');
    // the switch is off: practice only
    expect(find.text('البيع غير مفعّل على هذا الهاتف (للتجربة فقط)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('issue')));
    await longSettle(tester);
    expect(state.outbox.pendingCount, 0);
    await shot(tester, 'sale_practice');

    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);
    await tester.tap(find.bySemanticsLabel('زيادة'));
    await longSettle(tester);
    expect(tester.widget<Text>(find.byKey(const Key('total'))).data, '11,500');
    await shot(tester, 'sale');
    await tester.tap(find.text('خصم'));
    await longSettle(tester);
    await shot(tester, 'sale_discount');
    await tester.tap(find.byKey(const Key('issue')));
    await longSettle(tester);
    await longSettle(tester);
    expect(find.text('صدرت الفاتورة'), findsOneWidget);
    // no server in this test: it waits, and is counted in the stock
    expect(state.outbox.pendingCount, 1);
    expect(intOf(state.product('99')!['qty']), 0);
    expect(find.byKey(const Key('pending')), findsOneWidget);
    await shot(tester, 'sale_done');

    Navigator.of(tester.element(find.text('صدرت الفاتورة'))).pop();
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-bill')));
    await longSettle(tester);
    final unsent = state.outbox.ops.single.inv;
    expect(find.descendant(of: find.byKey(Key('card-state-$unsent')), matching: find.text('لم تُزامن')), findsOneWidget);
    await shot(tester, 'issued');
    await tester.tap(find.byKey(Key('inv-$unsent')));
    await longSettle(tester);
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    await shot(tester, 'invoice');
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    // an unsent invoice cannot be edited or cancelled yet
    await tap(tester, find.byKey(Key('card-edit-$unsent')));
    expect(find.text('لهذه الفاتورة عملية لم تُرسل بعد. انتظر إرسالها أولاً.'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    // no server: the arrows try, and say it has not gone yet
    await tester.tap(find.byKey(Key('card-state-$unsent')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 100));
    expect(state.outbox.ops.single.inv, unsent);
    await longSettle(tester);
    expect(find.descendant(of: find.byKey(Key('card-state-$unsent')), matching: find.text('لم تُزامن')), findsOneWidget);
    await shot(tester, 'issued_sync');
    await close(tester, state);
  });

  testWidgets('selling: split over two batches, then a credit sale with a name', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final state = await open(tester, owner, own: own);
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tester.tap(find.byKey(const Key('tile-pos')));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'panadol');
    await settle(tester);
    await tester.tap(find.byKey(const Key('result-100')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('batch-100-0')));
    await longSettle(tester);
    // the web's window: one more row takes a unit from the next batch
    await tester.tap(find.byKey(const Key('batch-add')));
    await longSettle(tester);
    await shot(tester, 'sale_split');
    await tester.tap(find.text('حفظ التعديل'));
    await longSettle(tester);
    expect(tester.widget<TextField>(find.descendant(of: find.byKey(const Key('qty-100')), matching: find.byType(TextField))).controller!.text, '2');
    expect(state.cart.bill.items.map((i) => i.exp), ['2027-02', '2029-03']);

    await tester.tap(find.text('بيع آجل'));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('credit-zero')));
    await longSettle(tester);
    await shot(tester, 'sale_credit');
    await tester.tap(find.byKey(const Key('issue')));
    await longSettle(tester);
    await tester.tap(find.text('متابعة'));
    await longSettle(tester);
    // the web's full page: no skipping on a credit sale, and the name is needed
    expect(find.byKey(const Key('info-skip')), findsNothing);
    await tester.tap(find.byKey(const Key('info-ok')));
    await longSettle(tester);
    expect(find.text('اسم الزبون مطلوب للبيع الآجل'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون تجريبي');
    await tester.tap(find.byKey(const Key('info-ok')));
    await longSettle(tester);
    await longSettle(tester);
    expect(find.text('صدرت الفاتورة'), findsOneWidget);
    final inv = state.outbox.ops.single.invoice;
    expect(inv['paid'], 0);
    expect(inv['customer'], 'زبون تجريبي');
    await close(tester, state);
  });

  testWidgets('selling: money received below the total becomes a credit sale, kept across screens', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final state = await open(tester, owner, own: own);
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tester.tap(find.byKey(const Key('tile-pos')));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'augmentin');
    await settle(tester);
    await tester.tap(find.byKey(const Key('result-99')));
    await longSettle(tester);
    // «حاسبة الباقي» is on by default, as in the web
    await tester.tap(find.text('حاسبة الباقي'));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('received')), '5000');
    await longSettle(tester);
    // leave and come back
    Navigator.of(tester.element(find.byKey(const Key('issue')))).pop();
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-pos')));
    await longSettle(tester);
    await tester.tap(find.text('حاسبة الباقي'));
    await longSettle(tester);
    expect(find.text('5000'), findsOneWidget);
    await tester.tap(find.byKey(const Key('issue')));
    await longSettle(tester);
    await tester.tap(find.text('متابعة'));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون تجريبي');
    await tester.tap(find.byKey(const Key('info-ok')));
    await longSettle(tester);
    await longSettle(tester);
    expect(state.outbox.ops.single.invoice['paid'], 5000);
    expect(state.outbox.ops.single.invoice['customer'], 'زبون تجريبي');
    await close(tester, state);
  });

  testWidgets('selling: back does nothing while issuing; a sale stuck for a day turns red', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    var time = DateTime(2026, 12, 26, 12);
    final state = await open(tester, owner, own: own, writer: FakeWriter(FakeRemote())..mode = Mode.hang, now: () => time);
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tester.tap(find.byKey(const Key('tile-pos')));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'augmentin');
    await settle(tester);
    await tester.tap(find.byKey(const Key('result-99')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('issue')));
    await settle(tester);
    // stored, still waiting for the server
    expect(state.outbox.pendingCount, 1);
    expect(state.cart.bill.isEmpty, isTrue);
    expect(find.text('صدرت الفاتورة'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(SaleScreen), findsOneWidget);
    await longSettle(tester);
    await longSettle(tester);
    expect(find.text('صدرت الفاتورة'), findsOneWidget);
    expect(find.textContaining('بانتظار الإرسال'), findsOneWidget);

    time = time.add(const Duration(hours: 25));
    state.refresh();
    await longSettle(tester);
    expect(find.textContaining('لم تتزامن: اضغط للمراجعة'), findsOneWidget);
    expect(find.textContaining('بانتظار الإرسال'), findsNothing);
    Navigator.of(tester.element(find.text('صدرت الفاتورة'))).pop();
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-bill')));
    await longSettle(tester);
    // the phone's card says «لم تُزامن» in its corner; the reason is behind the pending line
    final stuck = state.outbox.ops.single.inv;
    expect(find.descendant(of: find.byKey(Key('card-state-$stuck')), matching: find.text('لم تُزامن')), findsOneWidget);
    await tap(tester, find.byKey(const Key('pending')));
    expect(find.text('مرّ عليها أكثر من يوم دون إرسال'), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('customers: badge, list, statement, a payment waiting to be sent', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    for (final (id, name, paid) in [('a', 'زبون تجريبي', '5000'), ('b', 'زبون تجريبي', '0'), ('c', 'آخر مسدَّد', '')]) {
      server.put('pharmacy_invoices', id, {'id': id, 'no': 'INV-1ABC-000$id', 'issued': true, 'customer': name, 'date': '2026-12-0${id == 'a' ? 1 : 2}', 'items': [{'name': 'Sample', 'qty': 10, 'price': 1000}], 'paid': paid, 'byUid': 'u9', '_su': 1});
    }
    final state = await open(tester, owner, own: own, server: server, writer: FakeWriter(server)..mode = Mode.offline);
    await tester.runAsync(() => state.outbox.setSelling(true));
    // in the test's own zone: the screens chain on the same queue
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    printOnFailure('step: started, complete=${state.invoices.complete} listed=${state.invoices.list.length}');
    expect(find.descendant(of: find.byKey(const Key('badge-cus')), matching: find.text('1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('tile-cus')));
    await longSettle(tester);
    expect(tester.widget<Text>(find.byKey(const Key('owed-all'))).data, '15,000 د.ع');
    expect(find.text('آخر مسدَّد'), findsNothing);
    expect(find.byKey(const Key('incomplete')), findsNothing);
    await shot(tester, 'customers');
    await tester.tap(find.byKey(const Key('cu-زبون تجريبي')));
    await longSettle(tester);
    // printing the statement exists now
    expect(tester.widget<AppButton>(find.byKey(const Key('print-statement'))).onTap, isNotNull);
    await shot(tester, 'statement');
    printOnFailure('step: statement');
    await tester.tap(find.byKey(const Key('pay-customer')));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('pay-amount')), '٧٠٠٠');
    await tester.tap(find.text('متابعة'));
    await longSettle(tester);
    expect(find.textContaining('INV-1ABC-000a  :  5,000\nINV-1ABC-000b  :  2,000'), findsOneWidget);
    await shot(tester, 'payment_confirm');
    printOnFailure('step: confirm');
    await tester.tap(find.text('تسجيل الدفعة'));
    final queued = find.text('حُفظت على الهاتف وستُرسل عند توفر الاتصال');
    for (var i = 0; i < 16 && queued.evaluate().isEmpty; i++) {
      await settle(tester);
    }
    expect(queued, findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('owed'))).data, '8,000 د.ع');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await longSettle(tester);
    expect(find.textContaining('لم تُرسل بعد'), findsWidgets);
    await shot(tester, 'statement_pending');
    expect(tester.takeException(), isNull);
    printOnFailure('step: closing');
    await close(tester, state);
  });

  testWidgets('a refused payment shows on the customer and invoice pages and blocks cancelling', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', {'id': 'a', 'no': 'INV-1ABC-000a', 'issued': true, 'customer': 'زبون تجريبي', 'date': '2026-12-01', 'items': [{'name': 'Sample', 'qty': 10, 'price': 1000}], 'paid': '0', 'byUid': 'u9', '_su': 1});
    final state = await open(tester, owner, own: own, server: server, writer: FakeWriter(server)..mode = Mode.deny);
    await tester.runAsync(() => state.outbox.setSelling(true));
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-cus')));
    await longSettle(tester);
    // nothing heard from the server yet
    expect(find.byKey(const Key('stale')), findsOneWidget);
    server.emit('pharmacy_invoices', {});
    await longSettle(tester);
    expect(find.byKey(const Key('stale')), findsNothing);
    unawaited(state.pay('زبون تجريبي', [(invoice: state.invoiceView.single, take: 2000.0)]));
    await longSettle(tester);
    await longSettle(tester);
    expect(find.text('دفعة زبون تجريبي'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cu-زبون تجريبي')));
    await longSettle(tester);
    expect(find.textContaining('يلزم أن يسجّلها المدير'), findsOneWidget);
    await shot(tester, 'payment_refused');
    // another device collected meanwhile: the confirmation says what is owed now
    server.col('pharmacy_invoices')['a']!['paid'] = 4000;
    await tester.tap(find.text('إعادة المحاولة'));
    await longSettle(tester);
    expect(find.textContaining('المتبقي حالياً على الفاتورة INV-1ABC-000a: 6,000 د.ع، والدفعة 2,000 د.ع'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('cu-inv-a')));
    await longSettle(tester);
    // cancelling is inside the edit, which the unsent payment keeps shut
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    // a payment is not simply sent again: its card opens, with what is owed now
    await tap(tester, find.byKey(const Key('card-state-a')));
    expect(find.byKey(const Key('bill-popup')), findsOneWidget);
    expect(find.text('دفعة زبون تجريبي'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('card-edit-a')));
    expect(find.text('على الفاتورة دفعة لم تُرسل أو رُفضت. عالجها أولاً.'), findsOneWidget);
    expect(find.byKey(const Key('cancel-invoice-edit')), findsNothing);
    await shot(tester, 'invoice_cancel_blocked');
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('a refused cancel shows on the customers page', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', {'id': 'a', 'no': 'INV-1ABC-000a', 'issued': true, 'customer': 'زبون تجريبي', 'date': '2026-12-01', 'items': [{'name': 'Sample', 'qty': 10, 'price': 1000}], 'total': 10000, 'paid': 0, 'byUid': 'u9', '_su': 1});
    final state = await open(tester, owner, own: own, server: server, writer: FakeWriter(server)..mode = Mode.deny);
    await tester.runAsync(() => state.outbox.setSelling(true));
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    String? message;
    unawaited(state.cancelInvoice('a').then((m) => message = m));
    await longSettle(tester);
    await longSettle(tester);
    expect(message, 'رفض الخادم الإلغاء، ولم تُلغَ الفاتورة');
    await tester.tap(find.byKey(const Key('tile-cus')));
    await longSettle(tester);
    expect(find.text('إلغاء فاتورة INV-1ABC-000a'), findsOneWidget);
    // the debt is still there
    expect(find.byKey(const Key('cu-زبون تجريبي')), findsOneWidget);
    await shot(tester, 'cancel_refused');
    // paid stored as the number 0 (v1273): still shown as owed
    await tester.tap(find.byKey(const Key('cu-زبون تجريبي')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('cu-inv-a')));
    await longSettle(tester);
    expect(find.byKey(const Key('bill-popup')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.text('آجل 10,000'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('printing: preview, share, print, statement, and a failure changes nothing', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', {'id': 'a', 'no': 'INV-1ABC-000a', 'issued': true, 'customer': 'زبون تجريبي', 'date': '2026-12-01', 'items': [{'name': 'Sample', 'qty': 10, 'price': 1000}], 'total': 10000, 'paid': 0, 'byUid': 'u9', '_su': 1});
    final state = await open(tester, owner, own: own, server: server);
    final printer = FakePrinter();
    state.printer = printer;
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-cus')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('cu-زبون تجريبي')));
    await longSettle(tester);

    // the statement
    await tester.tap(find.byKey(const Key('print-statement')));
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    await shot(tester, 'print_statement');
    await tester.tap(find.byKey(const Key('preview-share')));
    await waitFor(tester, () => printer.shared.isNotEmpty);
    expect(printer.shared.single, ('customer-statement-2026-12-26.pdf', 'كشف حساب زبون تجريبي'));
    Navigator.of(tester.element(find.byKey(const Key('preview-share')))).pop();
    await longSettle(tester);

    // the invoice: preview follows the phone's type (thermal 80 by default)
    await tester.tap(find.byKey(const Key('cu-inv-a')));
    await longSettle(tester);
    await shot(tester, 'print_invoice_buttons');
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    await shot(tester, 'print_preview');
    await tester.tap(find.byKey(const Key('print')));
    await longSettle(tester);
    await shot(tester, 'print_method');
    // thermal paper: the two printers and the PDF, as the web offers
    expect(find.byKey(const Key('mode-thermal')), findsOneWidget);
    expect(find.byKey(const Key('mode-thermal-usb')), findsOneWidget);
    expect(find.byKey(const Key('mode-normal')), findsNothing);
    await tester.tap(find.byKey(const Key('mode-pdf')));
    await waitFor(tester, () => printer.saved.isNotEmpty);
    expect(printer.saved.single, 'INV-1ABC-000a.pdf');
    await waitFor(tester, () => printer.shared.length == 2);
    // the «saved» notice covers the buttons until it leaves
    await tester.pump(const Duration(seconds: 5));
    await longSettle(tester);
    // shared as previewed: the receipt, not an A4 sheet
    await tester.tap(find.byKey(const Key('print-share')));
    await waitFor(tester, () => printer.shared.length == 3);
    expect(printer.shared.last.$1, 'INV-1ABC-000a.pdf');
    expect(latin1.decode(printer.files['INV-1ABC-000a.pdf']!), isNot(contains('/MediaBox [0 0 595.28 841.89]')));

    // a failure is said, and nothing else happens
    printer.fail = true;
    await tester.tap(find.byKey(const Key('print-share')));
    await waitFor(tester, () => find.text('تعذّر تجهيز الملف').evaluate().isNotEmpty);
    expect(printer.printed, isEmpty);
    expect(state.outbox.pendingCount, 0);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('printing: settings stay on the phone; a cancelled invoice has no print', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'c', {'id': 'c', 'no': 'INV-1ABC-000c', 'issued': true, 'cancelled': true, 'customer': 'زبون تجريبي', 'date': '2026-12-01', 'items': [{'name': 'Sample', 'qty': 1, 'price': 1000}], 'total': 1000, 'paid': '', 'byUid': 'u9', '_su': 1});
    final state = await open(tester, owner, own: own, server: server);
    final printer = FakePrinter();
    state.printer = printer;
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-gear')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('print-settings')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('print-a4')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('width-58')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('preview-first')));
    await longSettle(tester);
    await shot(tester, 'print_settings');
    final saved = (await tester.runAsync(state.printSettings))!;
    expect((saved.a4, saved.width, saved.previewFirst), (true, 384, true));
    Navigator.of(tester.element(find.byKey(const Key('print-a4')))).pop();
    await longSettle(tester);
    Navigator.of(tester.element(find.byKey(const Key('print-settings')))).pop();
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-bill')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('inv-c')));
    await longSettle(tester);
    expect(find.byKey(const Key('print')), findsNothing);
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);
    await tester.tap(find.byKey(const Key('print-save')));
    await waitFor(tester, () => printer.saved.isNotEmpty);
    expect(printer.saved.single, 'INV-1ABC-000c.pdf');
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('thermal: choose once, send ESC/POS, say what failed, test print', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    server.put('pharmacy_invoices', 'a', {'id': 'a', 'no': 'INV-1ABC-000a', 'issued': true, 'customer': 'زبون تجريبي', 'date': '2026-12-01', 'items': [{'name': 'Sample', 'qty': 10, 'price': 1000}], 'total': 10000, 'paid': 0, 'byUid': 'u9', '_su': 1});
    final state = await open(tester, owner, own: own, server: server);
    final printer = FakePrinter();
    state.printer = printer;
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-bill')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('inv-a')));
    await waitFor(tester, () => find.byKey(const Key('page-0')).evaluate().isNotEmpty);

    Future<void> printBy(String method) async {
      await tester.tap(find.byKey(const Key('print')));
      await longSettle(tester);
      await tester.tap(find.byKey(Key('mode-${method == 'bt' ? 'thermal' : 'thermal-usb'}')));
      await longSettle(tester);
    }

    // nothing paired: said, nothing sent
    await printBy('bt');
    expect(find.text('لم يُعثر على طابعة'), findsOneWidget);
    await tester.tap(find.text('حسناً'));
    await longSettle(tester);
    expect(printer.sent, isEmpty);

    // chosen once, then remembered
    printer.found[Link.bt] = const [PrinterDevice('00:11:22:33:44:55', 'HOP-H801'), PrinterDevice('66:77:88:99:AA:BB', 'سماعة')];
    await printBy('bt');
    await shot(tester, 'print_choose_printer');
    await tester.tap(find.byKey(const Key('device-00:11:22:33:44:55')));
    await waitFor(tester, () => printer.sent.length == 1);
    final (link, key, data) = printer.sent.single;
    expect((link, key), (Link.bt, '00:11:22:33:44:55'));
    expect(data.sublist(0, 11), [0x1B, 0x40, 0x1B, 0x61, 1, 0x1D, 0x76, 0x30, 0, 72, 0]);
    await longSettle(tester);
    await printBy('bt');
    await waitFor(tester, () => printer.sent.length == 2);
    await longSettle(tester);

    // a failure is said in words and changes nothing
    printer.refuse = const PrinterError('connect');
    await printBy('bt');
    await waitFor(tester, () => find.text('تعذّرت الطباعة').evaluate().isNotEmpty);
    expect(find.text(const PrinterError('connect').message(Link.bt)), findsOneWidget);
    await shot(tester, 'print_failed');
    await tester.tap(find.text('حسناً'));
    await longSettle(tester);
    expect(state.outbox.pendingCount, 0);
    printer.refuse = null;

    // test print from the settings, on 58 mm paper over USB
    Navigator.of(tester.element(find.byKey(const Key('print')))).popUntil((r) => r.isFirst);
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('tile-gear')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('print-settings')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('width-58')));
    await longSettle(tester);
    printer.found[Link.usb] = const [PrinterDevice('1155:22339', 'HOP-H801 USB')];
    await tester.ensureVisible(find.byKey(const Key('test-usb')));
    await tester.tap(find.byKey(const Key('test-usb')));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('device-1155:22339')));
    await waitFor(tester, () => printer.sent.length == 3);
    await longSettle(tester);
    expect((printer.sent.last.$1, printer.sent.last.$2), (Link.usb, '1155:22339'));
    expect(printer.sent.last.$3.sublist(9, 11), [48, 0]);
    final saved = (await tester.runAsync(state.printSettings))!;
    expect((saved.bt?.name, saved.usb?.name), ('HOP-H801', 'HOP-H801 USB'));
    await shot(tester, 'print_settings_thermal');
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('settings: the switch is for the manager only and asks first', (tester) async {
    debugDisableShadows = false;
    var state = await open(tester, seller);
    await tester.tap(find.bySemanticsLabel('القائمة'));
    await longSettle(tester);
    await tester.tap(find.text('الإعدادات').last);
    await longSettle(tester);
    expect(find.byKey(const Key('selling-switch')), findsNothing);
    await close(tester, state);
    debugDisableShadows = false;
    state = await open(tester, owner);
    await tester.tap(find.bySemanticsLabel('القائمة'));
    await longSettle(tester);
    await tester.tap(find.text('الإعدادات').last);
    await longSettle(tester);
    expect(tester.widget<Switch>(find.byKey(const Key('selling-switch'))).value, isFalse);
    await shot(tester, 'settings');
    await tester.tap(find.byKey(const Key('selling-switch')));
    await longSettle(tester);
    expect(find.text('خاص بهذا الهاتف. تصل مبيعاته إلى المدير عبر الإنترنت، ولا يرسل ملفات واتساب. ويشمل ذلك تسجيل دفعات الآجل وتسديد القوائم والمذاخر وإدخال القوائم واستلام الكميات وتصحيح الأرصدة.'), findsOneWidget);
    expect(find.text('البيع وتعديل المخزون'), findsOneWidget);
    expect(
      find.text('سيكتب هذا التطبيق فواتير حقيقية ويخصم من مخزن الصيدلية الفعلي.\n'
          'ويسمح للمدير ولمن يملك تعديل المخزون باستلام الكميات وتصحيح الأرصدة وتعديل السعر والباركود، ويسمح للمدير بتسديد المذاخر وإدخال قوائم الشراء.\n'
          'لا تحتاج مبيعاته إلى ملف واتساب، فلا تُدخلها مرة ثانية في التطبيق الحالي، وإلا خُصمت مرتين.\n'
          'لا تفعّله على هاتف يعمل بوضع واتساب أو المزامنة عبر الحاسوب، ولا على هاتف بلا إنترنت.\n'
          'فعّله على هذا الهاتف؟'),
      findsOneWidget,
    );
    await shot(tester, 'selling_confirm');
    await tester.tap(find.text('إلغاء'));
    await longSettle(tester);
    expect(state.sellingOn, isFalse);
    await close(tester, state);
  });

  testWidgets('stock: the buttons need the right and the switch; receive, count and edit', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final d = sampleData();
    for (final id in d.pub.keys) {
      server.put('pharmacy_products', id, d.pub[id]!);
      server.put('pharmacy_stock', id, Map.of(d.stock[id]!));
    }
    final writer = FakeWriter(server);
    var state = await open(tester, seller, own: own, server: server, writer: writer);
    await tester.runAsync(() => state.outbox.setSelling(true));
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    expect(find.byKey(const Key('adminBox')), findsNothing, reason: 'a seller');
    await close(tester, state);

    await tester.runAsync(() => state.db.setDevice('selling', '0'));
    debugDisableShadows = false;
    state = await open(tester, owner, own: own, server: server, writer: writer);
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    expect(find.byKey(const Key('adminBox')), findsOneWidget, reason: 'the web shows the box to whoever edits the stock');
    await tester.runAsync(() => state.outbox.setSelling(true));
    await longSettle(tester);
    expect(find.byKey(const Key('act-edit')), findsOneWidget);
    await shot(tester, 'stock_card');

    unawaited(Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const ReceiveScreen(100))));
    await longSettle(tester);
    expect(find.text(receiveNote), findsOneWidget);
    await tester.enterText(find.byKey(const Key('receive-packs')), '٣');
    await tester.tap(find.byKey(const Key('receive-month')));
    await longSettle(tester);
    await shot(tester, 'expiry_pick');
    await tester.tap(find.byKey(const Key('mp-3')));
    await longSettle(tester);
    expect(find.text(oldMonthNote), findsOneWidget, reason: '03/2026 has passed');
    expect(find.text('الرصيد من 2 عبوة + 3 حبة إلى 5 عبوة + 3 حبة'), findsOneWidget);
    await shot(tester, 'stock_receive');
    await tester.tap(find.byKey(const Key('stock-save')));
    await waitFor(tester, () => intOf(server.col('pharmacy_stock')['100']!['qty']) == 5);
    expect(find.text(receiveNote), findsNothing, reason: 'no confirmation, no popup: the screen closes');

    unawaited(Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const CountScreen(100))));
    await longSettle(tester);
    expect(find.text(countNote), findsOneWidget);
    // the fake engine keeps the old copy: the screen is opened on it, so the
    // save finds the server changed and loads it again
    await tester.enterText(find.byKey(const Key('row-packs-0')), '4');
    await longSettle(tester);
    await shot(tester, 'stock_count');
    await tester.ensureVisible(find.byKey(const Key('stock-save')));
    await tester.tap(find.byKey(const Key('stock-save')));
    await longSettle(tester);
    expect(find.text('حفظ الرصيد الجديد؟'), findsOneWidget);
    await shot(tester, 'stock_count_confirm');
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, () => find.text('تغيّر المخزون').evaluate().isNotEmpty);
    expect(intOf(server.col('pharmacy_stock')['100']!['qty']), 5);
    await tester.tap(find.text('حسناً'));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('row-delete-0')));
    await longSettle(tester);
    expect(find.text('حذف الدفعة؟'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await longSettle(tester);
    Navigator.pop(tester.element(find.text(countNote)));
    await longSettle(tester);

    unawaited(Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const EditItemScreen(100))));
    await longSettle(tester);
    await shot(tester, 'stock_edit');
    await tester.enterText(find.byKey(const Key('edit-min')), '7');
    writer.mode = Mode.offline;
    await tester.tap(find.byKey(const Key('stock-save')));
    await waitFor(tester, () => state.outbox.pendingCount == 1 && find.byKey(const Key('edit-min')).evaluate().isEmpty);
    // the pending change is listed by item
    Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const UnsyncedScreen()));
    await longSettle(tester);
    expect(find.textContaining('تعديل مادة: '), findsOneWidget);
    await shot(tester, 'stock_unsynced');
    await close(tester, state);
  });


  /// The owner with selling on, a fake server holding the same items.
  Future<(TestState, FakeRemote, FakeWriter)> stockPhone(WidgetTester tester, {Map<String, Json> pubExtra = const {}, Map<String, Json> stockExtra = const {}, ImageStore? images}) async {
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final d = sampleData();
    for (final id in d.pub.keys) {
      server.put('pharmacy_products', id, {...d.pub[id]!, ...?pubExtra[id]});
      server.put('pharmacy_stock', id, {...d.stock[id]!, ...?stockExtra[id]});
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, images: images, pubOver: pubExtra, stockOver: {for (final e in stockExtra.entries) e.key: {...d.stock[e.key]!, ...e.value}});
    await tester.runAsync(() => state.outbox.setSelling(true));
    return (state, server, writer);
  }

  testWidgets('stock: the part price follows the pack price; nothing closes a screen while it saves', (tester) async {
    debugDisableShadows = false;
    final (state, server, _) = await stockPhone(tester);
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    String part() => tester.widget<TextField>(find.descendant(of: find.byKey(const Key('edit-part')), matching: find.byType(TextField))).controller!.text;

    /// Back while the server is still being asked leaves the screen open.
    Future<void> saveHeld(Key screen, {bool confirm = false}) async {
      server.stockGate = Completer<void>();
      await tester.ensureVisible(find.byKey(const Key('stock-save')));
      await tester.tap(find.byKey(const Key('stock-save')));
      await longSettle(tester);
      if (confirm) {
        await tester.tap(find.text('حفظ').last);
        await longSettle(tester);
      }
      await tester.binding.handlePopRoute();
      await longSettle(tester);
      expect(find.byKey(screen), findsOneWidget);
      server.stockGate!.complete();
      server.stockGate = null;
      await waitFor(tester, () => find.byKey(screen).evaluate().isEmpty);
    }

    unawaited(Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const CountScreen(100))));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('row-packs-0')), '4');
    await saveHeld(const Key('count-note'), confirm: true);

    unawaited(Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const EditItemScreen(100))));
    await longSettle(tester);
    final before = part();
    await tester.enterText(find.byKey(const Key('edit-price')), '7000');
    await longSettle(tester);
    expect(part(), '750');
    await tester.enterText(find.byKey(const Key('edit-price')), '5000');
    await longSettle(tester);
    expect(part(), before, reason: 'the old price again, the old part price');
    await tester.enterText(find.byKey(const Key('edit-part')), '900');
    await tester.enterText(find.byKey(const Key('edit-price')), '8000');
    await longSettle(tester);
    expect(part(), '900', reason: 'typed by hand');
    await saveHeld(const Key('edit-price'));
    final pub = server.col('pharmacy_products')['100']!;
    expect([pub['price'], pub['subPrice'], pub['subManual']], [8000, 900, 8000]);

    unawaited(Navigator.push(tester.element(find.byKey(const Key('item-sheet'))), MaterialPageRoute<void>(builder: (_) => const ReceiveScreen(100))));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('receive-packs')), '1');
    await saveHeld(const Key('receive-note'));
    await close(tester, state);
  });

  testWidgets('stock list: a card shows packs and parts, without −/+', (tester) async {
    debugDisableShadows = false;
    final (state, _, _) = await stockPhone(tester);
    await tap(tester, find.byKey(const Key('tile-stock')));
    final count = find.byKey(const Key('qs-100'));
    for (final word in ['2', 'عبوة', '3']) {
      expect(find.descendant(of: count, matching: find.text(word)), findsOneWidget);
    }
    expect(find.byKey(const Key('qtyup-100')), findsNothing);
    expect(find.byKey(const Key('qtydown-100')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('item sheet: the count window saves one difference; delete asks first', (tester) async {
    debugDisableShadows = false;
    final (state, server, _) = await stockPhone(tester);
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    for (final word in ['2', 'عبوة', '3', 'جزء']) {
      expect(find.descendant(of: find.byKey(const Key('qty-count')), matching: find.text(word)), findsOneWidget);
    }
    expect(find.byKey(const Key('sheet-plus')), findsNothing);
    expect(find.byKey(const Key('sheet-minus')), findsNothing);

    // the count window (packs and parts): the total in parts moves both
    await tester.tap(find.byKey(const Key('qty-count')));
    await longSettle(tester);
    expect(find.byKey(const Key('count-page')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('ct-total')), '47');
    await longSettle(tester);
    expect(find.text('= 4 عبوة + 7 حبة'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ct-save')));
    await waitFor(tester, () => intOf(server.data['pharmacy_stock']!['100']!['loose']) == 7);
    expect(intOf(server.data['pharmacy_stock']!['100']!['qty']), 4);
    final logs = server.data['pharmacy_log']!.values.where((l) => l['action'] == 'qty').toList();
    expect(logs.any((l) => jsonEncode(l['changes']).contains('4 عبوة + 7')), isTrue, reason: jsonEncode([for (final l in logs) l['changes']]));

    // delete: the question first; «إلغاء» leaves the item
    await tester.dragUntilVisible(find.byKey(const Key('act-del')), find.byKey(const Key('item-sheet')), const Offset(0, -200));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('act-del')));
    await longSettle(tester);
    expect(find.text('هل أنت متأكد؟'), findsOneWidget);
    await tester.tap(find.text('إلغاء').last);
    await longSettle(tester);
    expect(server.data['pharmacy_products']!['100'], isNotNull);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('item sheet: the picture large with «حذف الصورة» after its question; «نفاذ» adds the last receipt month', (tester) async {
    debugDisableShadows = false;
    const url = 'https://raw.githubusercontent.com/BasraCliniciansApps/Al-Diwan-Pharmacy/main/images/med_1798700000000.jpg';
    final (state, server, _) = await stockPhone(tester, pubExtra: {
      '100': {'img': url},
    });
    state.engine.seedRole(owner);
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('sheet-img')));
    await longSettle(tester);
    expect(find.byKey(const Key('zoom-swap')), findsOneWidget);
    await tester.tap(find.byKey(const Key('zoom-del')));
    await longSettle(tester);
    expect(find.text('حذف صورة المادة؟'), findsOneWidget, reason: 'every delete asks first');
    await tester.tap(find.text('نعم، احذف'));
    await waitFor(tester, () => server.data['pharmacy_products']!['100']!['img'] == '');
    final log = server.data['pharmacy_log']!.values.where((l) => l['action'] == 'edit').single;
    expect(log['changes'], [{'f': 'الصورة', 'from': url, 'to': ''}]);
    await longSettle(tester);
    Navigator.of(tester.element(find.byKey(const Key('item-sheet')))).pop();
    await longSettle(tester);
    // «📅 نفاذ»: the month joins the item's dates
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '99'));
    await longSettle(tester);
    await tester.dragUntilVisible(find.byKey(const Key('lp-exp')), find.byKey(const Key('item-sheet')), const Offset(0, -200));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('lp-exp')));
    await longSettle(tester);
    expect(find.text('تاريخ نفاذ آخر وارد'), findsOneWidget, reason: 'the receipt has no month: asked');
    await tester.enterText(find.byKey(const Key('input-input')), '2028-04');
    await tester.tap(find.byKey(const Key('input-ok')));
    await waitFor(tester, () => (server.data['pharmacy_stock']!['99']!['expiryDates'] as List?)?.contains('2028-04') ?? false);
    await longSettle(tester);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('item sheet: a new picture shows on the item at once; sent now, or when the internet is back', (tester) async {
    debugDisableShadows = false;
    final (state, server, _) = await stockPhone(tester, images: _PhoneImages());
    state.engine.seedRole(owner);
    await tester.runAsync(() => state.db.setDevice(imgKeyName, 'ghp_abcdefghijklmnopqrstuvwxyz0123'));
    final sent = <String>[];
    var online = false;
    imageSender = ({required key, required path, required jpeg}) async {
      if (!online) throw ImageUploadFailed(true);
      sent.add(path);
      return '$imageRaw$path';
    };
    addTearDown(() => imageSender = ({required key, required path, required jpeg}) => uploadImage(key: key, path: path, jpeg: jpeg));
    // no internet: on the item at once, kept for later, nothing on the server
    unawaited(state.queueImage(100, Uint8List.fromList([1, 2, 3])));
    await waitFor(tester, () => state.pendingImg.isNotEmpty);
    final url = str(state.product('100')!['img']);
    expect(url, startsWith('${imageRaw}images/med_'));
    expect(state.pendingImg.keys, ['100']);
    expect(server.data['pharmacy_products']!['100']!['img'], isNull);
    expect((state.images! as _PhoneImages).kept[url], [1, 2, 3], reason: 'shown from this phone');
    // kept across a restart of the app
    state.pendingImg.clear();
    unawaited(state.loadImages());
    await waitFor(tester, () => state.pendingImg.isNotEmpty);
    expect(state.pendingImg.keys, ['100']);
    // the internet is back: sent, then its address saved on the item
    online = true;
    unawaited(state.sendImages());
    await waitFor(tester, () => server.data['pharmacy_products']!['100']!['img'] == url);
    expect(sent.single, url.substring(imageRaw.length));
    expect(state.pendingImg, isEmpty);
    expect(str(state.product('100')!['img']), url);
    await longSettle(tester);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('item sheet: «حذف الصنف» after its question: the copy in the trash, the item gone here and on the server', (tester) async {
    debugDisableShadows = false;
    final (state, server, writer) = await stockPhone(tester);
    state.engine.seedRole(owner);
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    await tester.dragUntilVisible(find.byKey(const Key('act-del')), find.byKey(const Key('item-sheet')), const Offset(0, -200));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('act-del')));
    await longSettle(tester);
    await tester.tap(find.text('نعم، احذف!'));
    var toast = false;
    for (var i = 0; i < 40 && !toast; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
      toast = find.text('تم الحذف بنجاح').evaluate().isNotEmpty;
    }
    expect(toast, isTrue, reason: 'the web says so at the bottom');
    await longSettle(tester);
    expect(find.byKey(const Key('item-sheet')), findsNothing, reason: 'the sheet closes');
    expect(server.data['pharmacy_products']!['100'], isNull);
    expect(server.data['pharmacy_stock']!['100'], isNull);
    final bin = server.data['pharmacy_trash']!['100']!;
    expect(bin['id'], 100);
    expect((bin['product'] as Map)['qty'], 2);
    expect(server.data['pharmacy_tomb']!['100']!['c'], 'products');
    final log = server.data['pharmacy_log']!.values.where((l) => l['action'] == 'delete').single;
    expect(log['productId'], 100);
    expect(log['changes'], isEmpty);
    await waitFor(tester, () => state.product('100') == null);
    // offline: refused, nothing sent
    writer.mode = Mode.offline;
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '99'));
    await longSettle(tester);
    await tester.dragUntilVisible(find.byKey(const Key('act-del')), find.byKey(const Key('item-sheet')), const Offset(0, -200));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('act-del')));
    await longSettle(tester);
    await tester.tap(find.text('نعم، احذف!'));
    await longSettle(tester);
    expect(find.text('الحذف يحتاج اتصالاً بالإنترنت'), findsOneWidget);
    expect(server.data['pharmacy_products']!['99'], isNotNull);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('item sheet: «ضم لمادة أخرى»: the item merged away goes to the trash, the one kept takes its count and barcode', (tester) async {
    debugDisableShadows = false;
    final (state, server, _) = await stockPhone(tester);
    state.engine.seedRole(owner);
    server.data['pharmacy_products']!['100']!['barcodes'] = ['6291041500213'];
    unawaited(showItemSheet(tester.element(find.text('مخزن')), '100'));
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('sheet-merge')));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('merge-search')), 'Augmentin');
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('merge-row-99')));
    await longSettle(tester);
    expect(find.text('تأكيد الضم'), findsOneWidget);
    await tester.tap(find.text('نعم، ضمّ'));
    await waitFor(tester, () => find.text('تم الضم').evaluate().isNotEmpty);
    expect(server.data['pharmacy_products']!['100'], isNull);
    expect(server.data['pharmacy_stock']!['100'], isNull);
    expect(server.data['pharmacy_trash']!['100']!['id'], 100);
    expect(server.data['pharmacy_ledger']!['alias-100']!['to'], 99);
    expect(server.data['pharmacy_tomb']!['100'], isNotNull);
    expect(intOf(server.data['pharmacy_stock']!['99']!['qty']), 2 + intOf(sampleData().stock['99']!['qty']));
    expect((server.data['pharmacy_products']!['99']!['barcodes'] as List), contains('6291041500213'));
    final logs = server.data['pharmacy_log']!.values.where((l) => l['productId'] == 100 || l['productId'] == 99).map((l) => l['action']).toSet();
    expect(logs, {'delete', 'edit'});
    await tester.tap(find.byKey(const Key('alert-ok')));
    await longSettle(tester);
    expect(find.byKey(const Key('item-sheet')), findsNothing, reason: 'the sheet of the item merged away closes');
    await waitFor(tester, () => state.product('100') == null);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('stock list: the filter sheet narrows the list, its chips and badge', (tester) async {
    debugDisableShadows = false;
    final state = await open(tester, owner);
    await openStock(tester);
    final all = state.search('').length;
    await tester.tap(find.byKey(const Key('filter-btn')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('fs-instock')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('fs-apply')));
    await settle(tester);
    final inStock = state.search('').where(isInStock).length;
    expect(find.text('${fmtNum(inStock)} صنف'), findsOneWidget);
    expect(find.byKey(const Key('filter-count')), findsOneWidget);
    expect(find.byKey(const Key('chip-stock')), findsOneWidget);
    await tester.tap(find.byKey(const Key('chip-clear')));
    await settle(tester);
    expect(find.text('${fmtNum(all)} صنف'), findsOneWidget);
    expect(find.byKey(const Key('filter-count')), findsNothing);
    // the order is kept, and the sheet shows it
    await tester.tap(find.byKey(const Key('sort-btn')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('sort-priceHigh')));
    await settle(tester);
    final prices = [for (final e in find.byKey(const Key('price')).evaluate()) (e.widget as Text).data!];
    expect(prices.first, '${fmtNum(state.search('', sort: 'priceHigh').first['price'])} د.ع');
    await tester.enterText(find.byType(TextField).first, 'zzzz');
    await settle(tester);
    expect(find.text('لا توجد نتائج لـ «zzzz»'), findsOneWidget);
    await tester.tap(find.byKey(const Key('empty-btn')));
    await settle(tester);
    expect(find.byKey(const Key('stock-empty')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, state);
  });

  testWidgets('stock: the pending bar shows a refused sale next to a waiting change', (tester) async {
    debugDisableShadows = false;
    final (state, _, writer) = await stockPhone(tester);
    // no runAsync here: the outbox's work must stay in the test's own zone
    writer.mode = Mode.deny;
    state.cart.add(99, 'pack', 1);
    Object? refused;
    unawaited(state.issue(state.cart.bill).then<void>((_) {}, onError: (Object e) {
      refused = e;
    }));
    await waitFor(tester, () => refused != null);
    expect(refused, isA<SaleNotSynced>());
    writer.mode = Mode.offline;
    unawaited(state.saveStock(pid: 98, type: 'receive', body: {
      'receive': {'q': 1, 'l': 0, 'e': '', 'pr': 0}
    }));
    await waitFor(tester, () => state.outbox.pendingCount == 2);
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('pending')));
    await longSettle(tester);
    expect(find.textContaining('فاتورة INV'), findsOneWidget);
    expect(find.textContaining('استلام كمية: '), findsOneWidget);
    await close(tester, state);
  });


  const taxonomy = {
    'departments': ['Sample'],
    'subCategories': ['Sample cat'],
  };
  String typed(WidgetTester tester, String key) =>
      tester.widget<TextField>(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField))).controller!.text;

  testWidgets('new item: the form, its warnings, one item for two presses', (tester) async {
    debugDisableShadows = false;
    final (state, server, writer) = await stockPhone(tester);
    state.engine.settings = taxonomy;
    await tap(tester, find.byKey(const Key('tile-stock')));
    await tap(tester, find.byKey(const Key('new-item')));
    await shot(tester, 'new_item');
    // tall enough for the whole list to be built
    tester.view.physicalSize = const Size(824, 7000);
    await longSettle(tester);
    expect(find.text(openingNote), findsOneWidget);
    expect(find.text(noCostNote), findsOneWidget);

    // leaving asks first
    await tester.enterText(find.byKey(const Key('new-name')), 'Panadol Extra');
    await longSettle(tester);
    expect(find.byKey(const Key('new-open-100')), findsOneWidget, reason: 'a similar name');
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.text('تجاهل المادة الجديدة؟'), findsOneWidget);
    await tap(tester, find.text('متابعة الإدخال'));
    expect(typed(tester, 'new-name'), 'Panadol Extra');

    await tester.enterText(find.byKey(const Key('new-name')), 'Sample New Syrup');
    await tap(tester, find.byKey(const Key('new-dept')));
    await tap(tester, find.byKey(const Key('pick-Sample')));
    await tap(tester, find.byKey(const Key('new-cat')));
    await tap(tester, find.byKey(const Key('pick-Sample cat')));
    await tester.enterText(find.byKey(const Key('new-meta')), '30');
    await tester.enterText(find.byKey(const Key('new-parts')), '3');
    await longSettle(tester);
    expect(typed(tester, 'new-size'), '10');
    await tester.enterText(find.byKey(const Key('new-price')), '٥٠٠٠');
    await tester.enterText(find.byKey(const Key('new-packs-0')), '2');
    await tester.enterText(find.byKey(const Key('new-code')), '6291041500220');
    await longSettle(tester);
    await shot(tester, 'new_item_filled');
    final before = server.col('pharmacy_products').length;
    server.stockGate = Completer<void>();
    await tester.tap(find.byKey(const Key('stock-save')));
    await tester.tap(find.byKey(const Key('stock-save')), warnIfMissed: false);
    await longSettle(tester);
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.byKey(const Key('new-name')), findsOneWidget, reason: 'no leaving while saving');
    expect(find.text('تجاهل المادة الجديدة؟'), findsNothing);
    server.stockGate!.complete();
    server.stockGate = null;
    await waitFor(tester, () => find.text('أُضيفت المادة').evaluate().isNotEmpty);
    await shot(tester, 'new_item_saved');
    await tap(tester, find.text('حسناً'));
    expect(find.byKey(const Key('new-name')), findsNothing);
    expect(server.col('pharmacy_products'), hasLength(before + 1));
    expect(writer.calls, 1);
    final added = server.col('pharmacy_products').values.singleWhere((p) => p['name'] == 'Sample New Syrup');
    expect([added['price'], added['subCount'], added['subType'], added['subPrice'], added['barcodes']], [5000, 3, '10', 1750, ['6291041500220']]);
    await close(tester, state);
  });

  testWidgets('item form: a scanned code is added at once, or named as already there, and the camera closes', (tester) async {
    ScannerScreen.camera = false;
    addTearDown(() => ScannerScreen.camera = true);
    final (state, _, _) = await stockPhone(tester);
    final toasts = <String>[];
    webToastSink = (text, _) {
      toasts.add(text);
      return true;
    };
    addTearDown(() => webToastSink = null);
    unawaited(openItemForm(tester.element(find.byKey(const Key('tile-stock'), skipOffstage: false)), 99));
    await longSettle(tester);
    Future<void> scan(String code) async {
      await tap(tester, find.byKey(const Key('bc-scan')));
      await tester.enterText(find.byKey(const Key('scan-code')), code);
      await tap(tester, find.text('بحث'));
      expect(find.byKey(const Key('scan-code')), findsNothing);
    }

    await scan('6291041500220');
    expect(toasts.last, 'أُضيف الباركود (1)');
    expect(find.textContaining('6291041500220'), findsWidgets);
    await scan('6291041500220');
    expect(toasts.last, 'الباركود مضاف أصلاً لهذه المادة');
    await scan('6291041500213');
    expect(find.text('الباركود مستعمل'), findsOneWidget);
    expect(find.textContaining('Panadol Extra 500mg'), findsWidgets);
    expect(toasts, hasLength(2));
    await close(tester, state);
  });

  testWidgets('item form: saves what changed and nothing else', (tester) async {
    final (state, server, writer) = await stockPhone(tester);
    // the cost in its own document, as after the manager split it
    server.put('pharmacy_cost', '100', {'id': 100, 'costPrice': 4000});
    server.put('pharmacy_cost', '_meta', {'on': true});
    final was = {...server.col('pharmacy_products')['100']!}, stock = '${server.col('pharmacy_stock')['100']}';
    Future<void> openForm() async {
      unawaited(openItemForm(tester.element(find.byKey(const Key('tile-stock'), skipOffstage: false)), 100));
      await longSettle(tester);
    }

    Future<void> type(String key, String value) async {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 250, scrollable: find.descendant(of: find.byKey(const Key('item-form')), matching: find.byType(Scrollable)).first, maxScrolls: 60);
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), value);
      await longSettle(tester);
    }

    Future<void> save() async {
      await tester.tap(find.byKey(const Key('fm-save')));
      await longSettle(tester);
      await waitFor(tester, () => find.byKey(const Key('fm-save')).evaluate().isEmpty);
    }

    await openForm();
    await type('fName', 'Renamed item');
    await type('fPrice', '8000');
    await save();
    final now = server.col('pharmacy_products')['100']!;
    expect([now['name'], now['price'], now['subManual']], ['Renamed item', 8000, false]);
    expect([now['brand'], now['meta'], '${now['barcodes']}'], [was['brand'], was['meta'], '${was['barcodes']}']);
    expect('${server.col('pharmacy_stock')['100']}', stock, reason: 'no quantity, batch or date was touched');
    await close(tester, state);
  });

  testWidgets('item form: a made barcode and a companion item are saved with the item', (tester) async {
    final (state, server, writer) = await stockPhone(tester);
    // the cost in its own document, as after the manager split it
    server.put('pharmacy_cost', '100', {'id': 100, 'costPrice': 4000});
    server.put('pharmacy_cost', '_meta', {'on': true});
    unawaited(openItemForm(tester.element(find.byKey(const Key('tile-stock'), skipOffstage: false)), 100));
    await longSettle(tester);
    final other = state.products.firstWhere((p) => p['id'] != 100 && p['arch'] != true);
    final otherId = int.parse('${other['id']}');
    Future<void> press(String key) async {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 250, scrollable: find.descendant(of: find.byKey(const Key('item-form')), matching: find.byType(Scrollable)).first, maxScrolls: 60);
      await tester.ensureVisible(find.byKey(Key(key)));
      await longSettle(tester);
      await tester.tap(find.byKey(Key(key)));
      await longSettle(tester);
    }

    final had = '${server.col('pharmacy_products')['100']!['barcode']}';
    // the barcode part is closed on an item that already has a code
    if (find.byKey(const Key('bc-gen')).evaluate().isEmpty) await press('fx-bch');
    await press('bc-gen');
    await press('lk-add');
    await tester.enterText(find.byKey(const Key('lk-q')), '${other['name']}');
    await longSettle(tester);
    await tester.tap(find.byKey(Key('lk-found-$otherId')));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(Key('lk-q-$otherId')), matching: find.byType(TextField)), '2');
    await longSettle(tester);
    await tester.tap(find.byKey(const Key('fm-save')));
    await longSettle(tester);
    await waitFor(tester, () => find.byKey(const Key('fm-save')).evaluate().isEmpty);

    final now = server.col('pharmacy_products')['100']!;
    expect(now['links'], [{'pid': otherId, 'qty': 2}]);
    expect(now['link'], {'pid': otherId, 'qty': 2});
    final codes = now['barcodes'] as List;
    expect([codes.length, codes.first], [2, had], reason: 'the code it had stays, the made one is added');
    expect('${codes.last}', matches(RegExp(r'^2\d{12}$')));
    expect(state.outbox.pendingCount, 0);
    await close(tester, state);
  });

  testWidgets('item form: an alternative chosen with no network goes up to both items, and is taken off both', (tester) async {
    final (state, server, writer) = await stockPhone(tester);
    // so that what arrives on the server is taken into the phone's copy
    state.engine.seedRole(owner);
    server.put('pharmacy_cost', '100', {'id': 100, 'costPrice': 4000});
    server.put('pharmacy_cost', '_meta', {'on': true});
    final other = state.products.firstWhere((p) => p['id'] != 100 && p['arch'] != true);
    final otherId = int.parse('${other['id']}');
    Future<void> openForm() async {
      unawaited(openItemForm(tester.element(find.byKey(const Key('tile-stock'), skipOffstage: false)), 100));
      await longSettle(tester);
    }

    Future<void> press(String key) async {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 250, scrollable: find.descendant(of: find.byKey(const Key('item-form')), matching: find.byType(Scrollable)).first, maxScrolls: 60);
      await tester.ensureVisible(find.byKey(Key(key)));
      await longSettle(tester);
      await tester.tap(find.byKey(Key(key)));
      await longSettle(tester);
    }

    Future<void> save() async {
      await tester.tap(find.byKey(const Key('fm-save')));
      await longSettle(tester);
      await waitFor(tester, () => find.byKey(const Key('fm-save')).evaluate().isEmpty);
    }

    Object? gid(Object id) => server.col('pharmacy_products')['$id']!['subGid'];

    server.down = true;
    writer.mode = Mode.offline;
    await openForm();
    await press('alt-add');
    await tester.enterText(find.byKey(const Key('lk-q')), '${other['name']}');
    await longSettle(tester);
    await tester.tap(find.byKey(Key('lk-found-$otherId')));
    await longSettle(tester);
    await save();
    expect(state.outbox.pendingCount, 1);
    expect([gid(100), gid(otherId)], [null, null]);
    // the phone shows the group while it waits
    expect(state.product('$otherId')!['subGid'], state.product('100')!['subGid']);
    expect(state.product('100')!['subGid'], isNotNull);
    server.down = false;
    writer.mode = Mode.ok;
    unawaited(state.outbox.pump());
    await waitFor(tester, () => state.outbox.pendingCount == 0);
    expect(gid(100), isNotNull);
    expect(gid(otherId), gid(100));

    await openForm();
    await press('alt-x-$otherId');
    await tester.tap(find.text('إزالة').last);
    await longSettle(tester);
    await save();
    await waitFor(tester, () => state.outbox.pendingCount == 0);
    expect([gid(100), gid(otherId)], [null, null], reason: 'a group of one is no group');
    await close(tester, state);
  });

  testWidgets('item form: with no network the change waits on the phone, then goes up', (tester) async {
    final (state, server, writer) = await stockPhone(tester);
    // the cost in its own document, as after the manager split it
    server.put('pharmacy_cost', '100', {'id': 100, 'costPrice': 4000});
    server.put('pharmacy_cost', '_meta', {'on': true});
    final was = {...server.col('pharmacy_products')['100']!}, stock = '${server.col('pharmacy_stock')['100']}';
    Future<void> openForm() async {
      unawaited(openItemForm(tester.element(find.byKey(const Key('tile-stock'), skipOffstage: false)), 100));
      await longSettle(tester);
    }

    Future<void> type(String key, String value) async {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 250, scrollable: find.descendant(of: find.byKey(const Key('item-form')), matching: find.byType(Scrollable)).first, maxScrolls: 60);
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), value);
      await longSettle(tester);
    }

    Future<void> save() async {
      await tester.tap(find.byKey(const Key('fm-save')));
      await longSettle(tester);
      await waitFor(tester, () => find.byKey(const Key('fm-save')).evaluate().isEmpty);
    }

    // neither reads nor writes reach the server
    server.down = true;
    writer.mode = Mode.offline;
    await openForm();
    await type('fName', 'Offline name');
    await type('fCost', '999');
    await save();
    expect(state.outbox.pendingCount, 1);
    expect(server.col('pharmacy_products')['100']!['name'], isNot('Offline name'));
    server.down = false;
    writer.mode = Mode.ok;
    unawaited(state.outbox.pump());
    await waitFor(tester, () => state.outbox.pendingCount == 0);
    expect(server.col('pharmacy_products')['100']!['name'], 'Offline name');
    expect(server.col('pharmacy_cost')['100']!['costPrice'], 999);
    await close(tester, state);
  });

  testWidgets('new item: an unknown code offers a new item or an existing one', (tester) async {
    debugDisableShadows = false;
    ScannerScreen.camera = false;
    addTearDown(() => ScannerScreen.camera = true);
    final (state, _, _) = await stockPhone(tester);
    state.engine.settings = taxonomy;
    Future<void> scan(String code) async {
      unawaited(scanProduct(tester.element(find.byKey(const Key('tile-stock'), skipOffstage: false)), offerNew: true));
      await longSettle(tester);
      await tester.enterText(find.byKey(const Key('scan-code')), code);
      await tap(tester, find.text('بحث'));
    }

    await scan('6291041500220');
    await shot(tester, 'scan_unknown');
    await tap(tester, find.byKey(const Key('scan-new')));
    expect(find.text('\u20666291041500220\u2069'), findsOneWidget, reason: 'the form starts with the code');
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    // nothing typed: no question
    expect(find.byKey(const Key('new-name')), findsNothing);
    await tap(tester, find.byKey(const Key('scan-attach')));
    await tester.enterText(find.byKey(const Key('scan-name')), 'brufen');
    await longSettle(tester);
    await tap(tester, find.textContaining('Brufen').last);
    expect(typed(tester, 'edit-barcode'), '6291041500220');
    await close(tester, state);
  });


  testWidgets('new item: sent a day late, the confirmation lists similar names', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final writer = FakeWriter(server)..mode = Mode.offline;
    var time = DateTime(2026, 12, 26, 12);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => time);
    await tester.runAsync(() => state.outbox.setSelling(true));
    unawaited(state.saveNewItem(id: time.millisecondsSinceEpoch, item: {'name': 'Panadol Extra', 'department': 'Sample', 'category': 'Sample cat', 'price': 4000}));
    await waitFor(tester, () => state.outbox.pendingCount == 1);
    Navigator.push(tester.element(find.byKey(const Key('tile-stock'))), MaterialPageRoute<void>(builder: (_) => const UnsyncedScreen()));
    await longSettle(tester);
    // the first day: a plain question
    await tap(tester, find.text('إرسال الآن'));
    expect(find.textContaining('Panadol Extra 500mg'), findsNothing);
    await tap(tester, find.text('إلغاء'));
    time = time.add(const Duration(hours: 25));
    state.refresh();
    await longSettle(tester);
    await tap(tester, find.text('إرسال الآن'));
    expect(find.textContaining('Panadol Extra 500mg'), findsOneWidget);
    await shot(tester, 'new_item_late_retry');
    await tap(tester, find.text('إلغاء'));
    expect(state.outbox.pendingCount, 1);
    await close(tester, state);
  });


  testWidgets('edit an issued invoice: both forms, asking before leaving, and a lost answer', (tester) async {
    debugDisableShadows = false;
    final own = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final d = sampleData();
    for (final id in d.pub.keys) {
      server.put('pharmacy_products', id, d.pub[id]!);
      server.put('pharmacy_stock', id, Map.of(d.stock[id]!));
    }
    server.put('pharmacy_invoices', 'e1', {
      'id': 'e1', 'no': 'INV-1ABC-0001', 'issued': true, 'cancelled': false, 'date': '2026-12-20', 'customer': '', 'doctor': '', 'notes': 'من الموقع', 'discount': '', 'paid': '',
      'items': [
        {'pid': 99, 'name': 'Augmentin 1g', 'qty': 2, 'price': 5750, 'unit': 'pack', 'partType': '', 'exp': '2029-03'},
        {'name': 'سطر يدوي', 'qty': 1, 'price': 500},
      ],
      'deducted': true, 'deductedLines': [{'pid': 99, 'unit': 'pack', 'n': 2, 'exp': '2029-03'}], 'total': 12000, 'byUid': ownerUid, '_su': 1,
    });
    final writer = FakeWriter(server);
    var time = DateTime(2026, 12, 26, 12);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => time = time.add(const Duration(milliseconds: 5)));
    await tester.runAsync(() => state.outbox.setSelling(true));
    unawaited(state.invoices.start(owner));
    await longSettle(tester);
    Json stored() => server.col('pharmacy_invoices')['e1']!;
    int stock() => intOf(server.col('pharmacy_stock')['99']!['qty']);
    final start = stock();
    unawaited(Navigator.of(tester.element(find.text('مخزن'))).push(MaterialPageRoute<void>(builder: (_) => const InvoiceScreen('e1'))));
    await longSettle(tester);
    await waitFor(tester, () => find.byKey(const Key('bill-popup')).evaluate().isNotEmpty);
    await tester.binding.handlePopRoute();
    await longSettle(tester);

    await tester.ensureVisible(find.byKey(const Key('card-data-e1')));
    await shot(tester, 'edit_buttons');

    // the items
    await tap(tester, find.byKey(const Key('card-edit-e1')));
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isNotEmpty);
    expect(find.text('سطر يدوي'), findsOneWidget);
    await shot(tester, 'edit_sale');
    // nothing changed: back leaves at once
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.byKey(const Key('save-edit')), findsNothing);
    await tap(tester, find.byKey(const Key('card-edit-e1')));
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isNotEmpty);
    await tap(tester, find.bySemanticsLabel('زيادة').first);
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    expect(find.text('إلغاء التعديل؟'), findsOneWidget);
    await shot(tester, 'edit_leave');
    await tap(tester, find.text('رجوع').last);
    // the header's «الرئيسية» asks the same question
    await tap(tester, find.bySemanticsLabel('القائمة'));
    await tap(tester, find.text('الرئيسية'));
    expect(find.text('إلغاء التعديل؟'), findsOneWidget);
    await tap(tester, find.text('رجوع').last);
    expect(find.byKey(const Key('save-edit')), findsOneWidget);
    await tap(tester, find.byKey(const Key('save-edit')));
    expect(find.text('حفظ تعديل الفاتورة؟'), findsOneWidget);
    expect(find.textContaining('على الزبون مبلغ إضافي'), findsOneWidget);
    await shot(tester, 'edit_confirm');
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isEmpty);
    expect((stored()['items'] as List).first['qty'], 3);
    expect(stored()['total'], 17750);
    expect(stock(), start - 1);
    // the sale being built is untouched
    expect(state.cart.bill.isEmpty, isTrue);

    // an emptied field stays empty when the app's state changes
    await tap(tester, find.byKey(const Key('card-edit-e1')));
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isNotEmpty);
    await tester.ensureVisible(find.byKey(const Key('edit-fold')));
    await tap(tester, find.byKey(const Key('edit-fold')));
    final note = find.descendant(of: find.byKey(const Key('edit-notes')), matching: find.byType(TextField));
    await tester.ensureVisible(note);
    await tester.enterText(note, 'x');
    await tester.enterText(note, '');
    await tester.runAsync(() => state.busy(() async {}));
    await longSettle(tester);
    expect(tester.widget<TextField>(note).controller!.text, '');
    // the web's three buttons; printing given up at the choice saves nothing
    expect(find.byKey(const Key('cancel-invoice-edit')), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byKey(const Key('edit-to')), matching: find.byType(TextField)), 'شركة تجريبية');
    await tap(tester, find.byKey(const Key('save-print')));
    expect(find.byKey(const Key('info-date')), findsNothing);
    await tap(tester, find.byKey(const Key('info-ok')));
    await tap(tester, find.byKey(const Key('mode-cancel')));
    expect(stored()['to'] ?? '', '');
    // the company typed in the fold is saved
    await tap(tester, find.byKey(const Key('save-edit')));
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isEmpty);
    expect(stored()['to'], 'شركة تجريبية');
    expect(stored()['total'], 17750);
    expect(stock(), start - 1);

    // the data
    await tap(tester, find.byKey(const Key('card-data-e1')));
    await waitFor(tester, () => find.byKey(const Key('save-data')).evaluate().isNotEmpty);
    await shot(tester, 'edit_data');
    await tester.enterText(find.descendant(of: find.byKey(const Key('edit-discount')), matching: find.byType(TextField)), '750');
    await settle(tester);
    await tap(tester, find.bySemanticsLabel('القائمة'));
    await tap(tester, find.text('الرئيسية'));
    expect(find.text('إلغاء التعديل؟'), findsOneWidget);
    await tap(tester, find.text('رجوع').last);
    expect(find.byKey(const Key('save-data')), findsOneWidget);
    await tap(tester, find.byKey(const Key('save-data')));
    expect(find.textContaining('أرجِع للزبون 750'), findsOneWidget);
    await shot(tester, 'edit_data_confirm');
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, () => find.byKey(const Key('save-data')).evaluate().isEmpty);
    expect(stored()['total'], 17000);
    expect(stock(), start - 1);

    // no answer and nothing arrived: waited for, then said
    await tap(tester, find.byKey(const Key('card-edit-e1')));
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isNotEmpty);
    await tap(tester, find.bySemanticsLabel('زيادة').first);
    writer.mode = Mode.offline;
    await tap(tester, find.byKey(const Key('save-edit')));
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, () => find.text('لم يصل ردّ الخادم').evaluate().isNotEmpty);
    await shot(tester, 'edit_no_answer');
    await tap(tester, find.text('حسناً').last);
    await waitFor(tester, () => find.byKey(const Key('save-edit')).evaluate().isEmpty);
    await tap(tester, find.byKey(const Key('card-state-e1')));
    expect(find.text('بانتظار التأكد من حفظه في السحابة'), findsOneWidget);
    await shot(tester, 'edit_waiting');
    time = time.add(const Duration(minutes: 5));
    unawaited(state.outbox.pump());
    await waitFor(tester, () => state.outbox.ops.length == 1 && state.outbox.ops.single.failed);
    expect(find.text('لم يُحفظ التعديل. أعده إن لزم.'), findsOneWidget);
    await shot(tester, 'edit_lost');
    await tap(tester, find.text('حسناً'));
    await waitFor(tester, () => state.outbox.ops.isEmpty);
    await tester.binding.handlePopRoute();
    await longSettle(tester);

    // «بيع آجل» while editing: the paid amount is saved, and a name is asked for
    writer.mode = Mode.ok;
    final printer = FakePrinter();
    state.printer = printer;
    bool left() => find.byKey(const Key('save-edit')).evaluate().isEmpty;
    Future<void> openEdit() async {
      await tap(tester, find.byKey(const Key('card-edit-e1')));
      await waitFor(tester, () => !left());
    }

    await openEdit();
    await tap(tester, find.text('بيع آجل').last);
    await tester.enterText(find.descendant(of: find.byKey(const Key('paid')), matching: find.byType(TextField)), '1000');
    await settle(tester);
    await tap(tester, find.byKey(const Key('save-edit')));
    expect(find.byKey(const Key('info-date')), findsNothing);
    await tester.enterText(find.byKey(const Key('info-customer')), 'زبون تجريبي');
    await tap(tester, find.byKey(const Key('info-ok')));
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, left);
    expect(stored()['paid'], 1000);
    expect(stored()['customer'], 'زبون تجريبي');

    // «حفظ وطباعة»: saved, then the chosen way of printing
    await openEdit();
    await tap(tester, find.byKey(const Key('save-print')));
    await tap(tester, find.byKey(const Key('info-ok')));
    await tap(tester, find.byKey(const Key('mode-pdf')));
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, () => printer.saved.isNotEmpty && left());
    expect(stored()['paid'], 1000, reason: 'an untouched paid amount stays');

    // «حاسبة الباقي»: less received than the total is saved as the paid amount
    await openEdit();
    await tap(tester, find.text('بيع آجل').last);
    await tester.enterText(find.descendant(of: find.byKey(const Key('paid')), matching: find.byType(TextField)), '');
    await tap(tester, find.text('حاسبة الباقي').last);
    await tester.enterText(find.descendant(of: find.byKey(const Key('received')), matching: find.byType(TextField)), '2000');
    await settle(tester);
    await tap(tester, find.byKey(const Key('save-edit')));
    await tester.tap(find.text('حفظ').last);
    await waitFor(tester, left);
    expect(stored()['paid'], 2000);

    // «إلغاء الفاتورة» from the edit: asked, then cancelled and the stock returned
    await openEdit();
    await tap(tester, find.byKey(const Key('cancel-invoice-edit')));
    await tap(tester, find.text('رجوع').last);
    expect(stored()['cancelled'], false);
    await tap(tester, find.byKey(const Key('cancel-invoice-edit')));
    await tap(tester, find.text('نعم، ألغِ'));
    await waitFor(tester, left);
    expect(stored()['cancelled'], true);
    expect(stock(), start + 2);
    await close(tester, state);
  });


  testWidgets('purchases: both balances, the lists, one list, and nothing for a seller', (tester) async {
    debugDisableShadows = false;
    // its own database: the cache must not reach the other tests
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.put('pharmacy_purchases', 'p9', {'id': 'p9', 'supplier': 'مذخر تجريبي', 'no': 'A-120', 'date': '2026-12-20', 'paid': 5000, 'notes': 'قائمة للفحص', 'payments': [{'at': '2026-12-21', 'amount': 5000}], 'items': [
      {'name': 'Total Sunblock Cream SPF 50 (Oil Free)', 'qty': 12, 'bonus': 2, 'cost': 8500, 'expiry': '2028-03', 'batch': 'B12', 'xb': [{'q': 3, 'expiry': '2027-11'}]},
    ], '_su': 2500000});
    server.put('pharmacy_ledger', 'r9', {'id': 'r9', 'kind': 'ret', 'listId': 'p9', 'amount': 8500, 'date': '2026-12-22', 'reason': 'تالف', 'mode': 'unrec', '_su': 2600000});
    final state = await open(tester, owner, own: own, server: server);
    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    String text(String key) => tester.widget<Text>(find.byKey(Key(key))).data!;
    // 9700 + 500 + 700 + (102000 - 8500 - 5000)
    expect(text('dt-total'), '99,400 د.ع');
    expect(tester.takeException(), isNull);
    await shot(tester, 'purchases_suppliers');

    // «الفواتير»: the newest month's lists, the search, one list's sheet
    await tap(tester, find.byKey(const Key('pu-tab-lists')));
    await settle(tester);
    expect(find.byKey(const Key('lg-card-p9')), findsOneWidget);
    await shot(tester, 'purchases_lists');
    await tester.enterText(find.byKey(const Key('lg-search')), 'sunblock');
    await settle(tester);
    expect(find.byKey(const Key('lg-card-p9')), findsOneWidget);
    expect(find.byKey(const Key('lg-card-p1')), findsNothing);
    await tester.enterText(find.byKey(const Key('lg-search')), '');
    await settle(tester);

    await tap(tester, find.byKey(const Key('lg-open-p9')));
    await settle(tester);
    await shot(tester, 'purchases_list');
    await tester.scrollUntilVisible(find.byKey(const Key('lg-sum-remaining')), 200, scrollable: find.descendant(of: find.byKey(const Key('lg-sheet-scroll')), matching: find.byType(Scrollable)).first);
    await settle(tester);
    String sum(String k) => tester.widget<Text>(find.byKey(Key('lg-sum-$k'))).textSpan!.toPlainText();
    expect(sum('total'), 'المجموع: 102,000');
    expect(sum('returns'), 'الاسترجاع: 8,500');
    expect(sum('net'), 'الصافي: 93,500');
    expect(sum('paid'), 'المدفوع: 5,000');
    expect(sum('remaining'), 'المتبقي: 88,500');
    expect(tester.takeException(), isNull);
    await shot(tester, 'purchases_list_totals');
    await close(tester, state);
    await tester.runAsync(() => own!.close());

    final other = await tester.runAsync(() => tempDb(noIsolate: true));
    final quiet = FakeRemote();
    seedPurchases(quiet);
    final staff = await open(tester, seller, own: other, server: quiet);
    expect(find.byKey(const Key('tile-purch')), findsNothing);
    await close(tester, staff);
    expect(quiet.pageCalls, isEmpty);
    await tester.runAsync(() => other!.close());

    final third = await tester.runAsync(() => tempDb(noIsolate: true));
    final buying = await open(tester, buyer, own: third, server: FakeRemote());
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-purch'))).onTap, isNotNull);
    await close(tester, buying);
    await tester.runAsync(() => third!.close());
  });

  testWidgets('purchases: no total until a load is complete', (tester) async {
    debugDisableShadows = false;
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote()..down = true;
    seedPurchases(server);
    final state = await open(tester, owner, own: own, server: server);
    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    expect(find.text('لا يوجد اتصال بالإنترنت.'), findsOneWidget);
    expect(find.byKey(const Key('dt-total')), findsNothing);
    server.down = false;
    await tap(tester, find.text('إعادة المحاولة'));
    await longSettle(tester);
    expect(find.byKey(const Key('dt-total')), findsOneWidget);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('supplier payment: manager only, switch on, warned, confirmed, once', (tester) async {
    debugDisableShadows = false;
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    // the form itself (the tab no longer opens it: «التسديد والحسابات» records a payment, as the web)
    Future<void> openForm() async {
      unawaited(Navigator.of(tester.element(find.byType(Scaffold).first)).push(MaterialPageRoute<void>(builder: (_) => const SupplierPayScreen())));
      await settle(tester);
    }

    await tester.runAsync(() => state.outbox.setSelling(true));
    await settle(tester);
    await openForm();

    await tap(tester, find.byKey(const Key('pay-who')));
    await settle(tester);
    await tap(tester, find.text('Sample Store').last);
    Future<void> type(String key, String text) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), text);
      await settle(tester);
    }

    await type('pay-net', '97000');
    await type('pay-pct', '3');
    expect(tester.widget<TextField>(find.descendant(of: find.byKey(const Key('pay-disc')), matching: find.byType(TextField))).controller!.text, '3000');
    expect(tester.widget<Text>(find.byKey(const Key('pay-gross'))).data, 'المبلغ قبل الخصم: 100,000 د.ع');
    expect(find.text('ينقص هذا التسديد «الرصيد التقديري».'), findsOneWidget);
    expect(find.text('ولا ينقص «المستحقات».'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await shot(tester, 'supplier_pay_form');
    await tester.ensureVisible(find.byKey(const Key('pay-warning')));
    await shot(tester, 'supplier_pay_form_end');

    await tap(tester, find.byKey(const Key('pay-save')));
    await longSettle(tester);
    expect(find.text('تأكيد التسديد'), findsOneWidget);
    await shot(tester, 'supplier_pay_confirm');
    expect(writer.calls, 0);
    await tap(tester, find.text('حفظ').last);
    await waitFor(tester, () => find.byKey(const Key('pay-save')).evaluate().isEmpty && writer.ledgered == 1);
    await longSettle(tester);
    String text(String key) => tester.widget<Text>(find.byKey(Key(key))).data!;
    // «المستحقات» stays
    expect(text('dt-total'), '10,900 د.ع');
    final saved = server.col('pharmacy_ledger').values.firstWhere((e) => e['gross'] == 100000);
    expect(saved['supplier'], 'Sample Store');
    expect(saved['net'], 97000);
    expect(tester.takeException(), isNull);
    await shot(tester, 'purchases_after_pay');

    // the same supplier, date and amount again: warned; «رجوع» sends nothing
    await openForm();
    await tap(tester, find.byKey(const Key('pay-who')));
    await settle(tester);
    await tap(tester, find.text('Sample Store').last);
    await type('pay-net', '100000');
    await tap(tester, find.byKey(const Key('pay-save')));
    await longSettle(tester);
    expect(find.text('تسديد مشابه موجود'), findsOneWidget);
    await tap(tester, find.text('رجوع'));
    expect(writer.ledgered, 1);
    // leaving a filled form asks first
    await tap(tester, find.byKey(const Key('pay-cancel')));
    await settle(tester);
    expect(find.text('إلغاء التسديد؟'), findsOneWidget);
    await tap(tester, find.text('نعم، إلغاء'));
    await longSettle(tester);
    expect(find.byKey(const Key('pay-save')), findsNothing);
    await close(tester, state);
    await tester.runAsync(() => own!.close());

    // «purchases» without being the manager: reads, no button
    final other = await tester.runAsync(() => tempDb(noIsolate: true));
    final shared = FakeRemote();
    seedPurchases(shared);
    shared.put('pharmacy_users', 'b1', {'name': 'مشتريات', 'perms': {'purchases': true}, 'active': true});
    final buying = await open(tester, buyer, own: other, server: shared);
    await tester.runAsync(() => buying.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    expect(find.byKey(const Key('dt-total')), findsOneWidget);
    expect(find.byKey(const Key('dt-paysup-sample store')), findsOneWidget, reason: 'reading: the web shows its buttons too');
    await close(tester, buying);
    await tester.runAsync(() => other!.close());
  });

  testWidgets('system Back while a payment is being sent does nothing', (tester) async {
    debugDisableShadows = false;
    for (final list in [false, true]) {
      final own = await tester.runAsync(() => tempDb(noIsolate: true));
      final server = FakeRemote();
      seedPurchases(server);
      final writer = FakeWriter(server)..mode = Mode.hang;
      final state = await open(tester, owner, own: own, server: server, writer: writer);
      await tester.runAsync(() => state.outbox.setSelling(true));
      await tap(tester, find.byKey(const Key('tile-purch')));
      // the section opens on «وارد جديد», as the web's does
      await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
      await longSettle(tester);
      final save = find.byKey(Key(list ? 'dt-list' : 'pay-save'));
      if (list) {
        await tap(tester, find.byKey(const Key('dt-paysup-sample store')));
        await settle(tester);
      } else {
        unawaited(Navigator.of(tester.element(find.byType(Scaffold).first)).push(MaterialPageRoute<void>(builder: (_) => const SupplierPayScreen())));
        await settle(tester);
        await tap(tester, find.byKey(const Key('pay-who')));
        await settle(tester);
        await tap(tester, find.text('Sample Store').last);
        await tester.enterText(find.descendant(of: find.byKey(const Key('pay-net')), matching: find.byType(TextField)), '500');
        await settle(tester);
      }
      if (list) {
        // «تسجيل» sends at once, as the web's
        await tap(tester, find.byKey(const Key('dt-payd-ok')));
      } else {
        await tap(tester, save);
        await longSettle(tester);
        await tap(tester, find.text('حفظ').last);
      }
      await waitFor(tester, () => writer.calls == 1);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text('إلغاء التسديد؟'), findsNothing);
      expect(save, findsOneWidget);
      // the send gives up: it says it is not known
      await tester.pump(const Duration(seconds: 25));
      await longSettle(tester);
      if (list) {
        expect(find.text('لم يتأكد وصول التسديد'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tap(tester, find.text('حسناً'));
      } else {
        // the form closes; the payment waits on the tab as not confirmed
        expect(save, findsNothing);
        expect(find.text('تسديد لم يتأكد وصوله.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      await close(tester, state);
      await tester.runAsync(() => own!.close());
    }
  });

  testWidgets('list payment: from a supplier, from one list, and a vanished one is reported', (tester) async {
    debugDisableShadows = false;
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final writer = FakeWriter(server);
    var clock = DateTime(2026, 12, 26, 12);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => clock);
    await tester.runAsync(() => state.outbox.setSelling(true));
    final older = Map<String, dynamic>.of(server.col('pharmacy_purchases')['p1']!);
    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    String text(String key) => tester.widget<Text>(find.byKey(Key(key))).data!;
    // «تسديد للمذخر»: the supplier's whole debt offered, spread over its lists, the oldest first
    await tap(tester, find.byKey(const Key('dt-paysup-sample store')));
    await settle(tester);
    expect(find.textContaining('إجمالي المستحق: 10,200 د.ع', findRichText: true), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const Key('dt-payd-input'))).controller!.text, '10200');
    await tester.enterText(find.byKey(const Key('dt-payd-input')), '10000');
    expect(tester.takeException(), isNull);
    await tap(tester, find.byKey(const Key('dt-payd-ok')));
    await waitFor(tester, () => writer.listPaid == 1);
    clock = clock.add(const Duration(minutes: 5));
    await longSettle(tester);
    // oldest first: p1 (9,700 after its return) and then 300 of p2
    expect([server.col('pharmacy_purchases')['p1']!['paid'], server.col('pharmacy_purchases')['p2']!['paid']], [9700, 300]);
    expect(text('dt-total'), '900 د.ع');

    // one list: «تسديد» in its sheet (puPay) pays at most what is left
    await tap(tester, find.byKey(const Key('pu-tab-lists')));
    await settle(tester);
    await tap(tester, find.byKey(const Key('lg-open-p2')));
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('lg-do-pay')), 200, scrollable: find.descendant(of: find.byKey(const Key('lg-sheet-scroll')), matching: find.byType(Scrollable)).first);
    await tap(tester, find.byKey(const Key('lg-do-pay')));
    await settle(tester);
    expect(find.textContaining('المتبقي: 200 د.ع', findRichText: true), findsOneWidget);
    await tester.enterText(find.byKey(const Key('lg-payd-input')), '201');
    await tap(tester, find.byKey(const Key('lg-payd-ok')));
    await waitFor(tester, () => writer.listPaid == 2);
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['p2']!['paid'], 500);
    expect(writer.calls, 2);

    // an old web copy saves p1 over the payment
    server.put('pharmacy_purchases', 'p1', {...older, '_su': 99000000});
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await settle(tester);
    // the purchases read again (the old tab's «تحديث»: the app reads them again by itself)
    unawaited(state.purchases.refresh(full: true));
    await longSettle(tester);
    expect(find.text('دفعة اختفت من القائمة'), findsOneWidget);
    expect(find.text('راجع القائمة في التطبيق الحالي'), findsOneWidget);
    expect(find.text('26/12/2026'), findsWidgets);
    await shot(tester, 'list_pay_lost');
    await tap(tester, find.byKey(const Key('lost-ok-p1')));
    await settle(tester);
    await tap(tester, find.text('إخفاء'));
    await longSettle(tester);
    expect(find.text('دفعة اختفت من القائمة'), findsNothing);
    expect(writer.calls, 2, reason: 'nothing is rewritten');
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('list payment over more than 100 lists: a smaller amount is asked for, nothing is kept', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    for (var i = 0; i < 101; i++) {
      server.put('pharmacy_purchases', 'm$i', {'id': 'm$i', 'no': '$i', 'date': '2026-12-01', 'supplier': 'Many', 'items': [{'qty': 1, 'cost': 10}], 'paid': 0, '_su': i + 1});
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('dt-paysup-many')));
    await settle(tester);
    await tap(tester, find.byKey(const Key('dt-payd-ok')));
    await longSettle(tester);
    expect(find.textContaining('سدّد مبلغاً أصغر'), findsOneWidget);
    expect((writer.calls, state.listPay.pending), (0, null));
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«المستحقات»: «تسديد» pays one list; none starts with writing off; a large total fits at 320 px', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.put('pharmacy_purchases', 'big', {'id': 'big', 'no': 'B-1', 'date': '2026-11-01', 'supplier': 'Big', 'items': [{'qty': 1, 'cost': 25000000}], 'paid': 0, '_su': 50});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    // the largest owed first; the sum card stays inside its edges
    expect(tester.takeException(), isNull);
    expect(tester.widget<Text>(find.byKey(const Key('dt-total'))).data, '25,010,900 د.ع');
    // with writing off, «تسديد» says so before any amount is asked for
    await tester.runAsync(() => state.outbox.setSelling(false));
    await settle(tester);
    await tap(tester, find.byKey(const Key('dt-pay-p2')));
    await longSettle(tester);
    expect(find.textContaining('الكتابة متوقفة'), findsOneWidget);
    expect(find.byKey(const Key('lg-payd-input')), findsNothing);
    await tap(tester, find.text('حسناً').last);
    await tester.runAsync(() => state.outbox.setSelling(true));
    await settle(tester);
    // «تسديد»: that list's remaining offered; 200 of its 500 paid
    await tap(tester, find.byKey(const Key('dt-pay-p2')));
    await settle(tester);
    expect(tester.widget<TextField>(find.byKey(const Key('lg-payd-input'))).controller!.text, '500');
    await tester.enterText(find.byKey(const Key('lg-payd-input')), '200');
    await tap(tester, find.byKey(const Key('lg-payd-ok')));
    await waitFor(tester, () => writer.listPaid == 1);
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['p2']!['paid'], 200);
    expect(writer.calls, 1);
    // a small phone, the text at its normal size
    tester.view.physicalSize = const Size(640, 1500);
    tester.platformDispatcher.textScaleFactorTestValue = 1.0;
    await settle(tester);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('new purchase list: typed, price reviewed, confirmed, saved once; the draft survives leaving', (tester) async {
    debugDisableShadows = false;
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    await tester.runAsync(() => state.outbox.setSelling(true));
    Future<void> type(String key, String v) async {
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), v);
      await settle(tester);
    }

    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      await tap(tester, f);
      await settle(tester);
    }

    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-lists')));
    await tap(tester, find.byKey(const Key('pu-new')));
    await longSettle(tester);
    await type('pe-supplier', 'Sample Store');
    await type('pe-no', '77');
    await tester.scrollUntilVisible(find.byKey(const Key('pe-find')), 250, scrollable: find.byType(Scrollable).first);
    await type('pe-find', 'Augmentin');
    await reach(find.byKey(const Key('found-99')));
    // the price is on the cards (the quick table has none)
    await reach(find.byKey(const Key('pe-view-cards')));
    await tester.scrollUntilVisible(find.byKey(const Key('price-99')), 200, scrollable: find.byType(Scrollable).first);
    await type('qty-99', '٤');
    await type('cost-99', '3000');
    await type('price-99', '7000');
    expect(tester.takeException(), isNull);
    await shot(tester, 'entry_line');

    // leaving keeps the draft
    await tester.binding.handlePopRoute();
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-new')));
    await longSettle(tester);
    expect(find.text('77'), findsOneWidget);
    await reach(find.byKey(const Key('pe-save')));
    await longSettle(tester);
    // no expiry date on the line
    expect(find.text('مواد بلا تاريخ نفاذ'), findsOneWidget);
    await tap(tester, find.text('حفظ كما هي'));
    await longSettle(tester);
    expect(find.text('مراجعة أسعار الوارد'), findsOneWidget);
    await shot(tester, 'entry_review');
    // as the web: no question after the review, the list is saved
    expect(writer.calls, 0);
    await tap(tester, find.text('اعتماد'));
    await waitFor(tester, () => writer.purchased == 1);
    await longSettle(tester);
    expect(server.col('pharmacy_stock')['99']!['qty'], (d.stock['99']!['qty'] as int) + 4);
    expect(server.col('pharmacy_products')['99']!['price'], 7000);
    final list = server.col('pharmacy_purchases').values.singleWhere((r) => r['no'] == '77');
    expect((list['supplier'], list['seq'], list['paid']), ('Sample Store', 1, 0));
    expect(state.outbox.ops, isEmpty);
    // a new one starts empty
    await tap(tester, find.byKey(const Key('pu-new')));
    await longSettle(tester);
    expect(find.text('77'), findsNothing);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('incoming: the bar, the form, the quick table, the cards and the totals as the web', (tester) async {
    debugDisableShadows = false;
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    final state = await open(tester, owner, own: own, server: server, writer: FakeWriter(server));
    await tester.runAsync(() => state.outbox.setSelling(true));
    Future<void> type(String key, String v) async {
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), v);
      await settle(tester);
    }

    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      await tap(tester, f);
      await settle(tester);
    }

    Future<Json> draft() async => (await tester.runAsync(() => state.purchases.readDraft()))!;

    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    // the web opens on «وارد جديد», its quick table first
    for (final k in ['pu-new', 'pu-tab-lists', 'pu-tab-hub', 'pu-tab-suppliers', 'pu-tab-sup', 'pu-tab-pull']) {
      expect(find.byKey(Key(k)), findsOneWidget);
    }
    expect(find.byKey(const Key('pt-add')), findsOneWidget);
    expect(find.text('اكتب اسم المادة فوق، وبعدها العدد والسعر، واضغط Enter.'), findsOneWidget);
    await shot(tester, 'incoming_new');

    // the three switches are kept with the draft
    await tap(tester, find.byKey(const Key('pe-stmt')));
    await tap(tester, find.byKey(const Key('pe-entry')));
    await longSettle(tester);
    expect(((await draft())['stmt'], (await draft())['useEntry'], (await draft())['cash']), (true, true, false));

    // a line from the quick table: name, count, bonus, cost and MMYY
    await reach(find.byKey(const Key('pt-name')));
    await type('pt-name', 'Augmentin');
    await reach(find.byKey(const Key('pt-found-99')));
    await type('pt-qty', '3');
    await type('pt-bonus', '1');
    await type('pt-cost', '2000');
    await type('pt-exp', '13');
    await tester.ensureVisible(find.byKey(const Key('pt-commit')));
    await tester.tap(find.byKey(const Key('pt-commit')));
    // a notice leaves by itself: look before the long settle
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('الانتهاء غير صحيح — اكتبه بصيغة 0627'), findsOneWidget);
    await longSettle(tester);
    await type('pt-exp', '0627');
    await reach(find.byKey(const Key('pt-commit')));
    await longSettle(tester);
    expect(find.byKey(const Key('line-99')), findsOneWidget);
    expect(find.textContaining('3 × 2,000 = '), findsOneWidget);
    expect(find.text('عدد المواد في الفاتورة: 1'), findsOneWidget);
    final line = ((await draft())['items'] as List).single as Map;
    expect((line['qty'], line['bonus'], line['cost'], line['expiry']), ('3', '1', '2000', '2027-06'));
    await shot(tester, 'incoming_table');

    // the totals open onto the return, the net and what is paid
    await reach(find.byKey(const Key('pe-totals-open')));
    await type('pe-return', '1000');
    expect(tester.widget<Text>(find.byKey(const Key('pe-net'))).data, '5,000');
    await type('pe-paid', '2000');
    expect(find.descendant(of: find.byKey(const Key('pe-totals')), matching: find.text('3,000')), findsOneWidget);
    // cash: the paid is the net and cannot be typed
    await reach(find.byKey(const Key('pe-cash')));
    await longSettle(tester);
    expect((await draft())['cash'], true);
    await shot(tester, 'incoming_totals');

    // the cards show the same line
    await reach(find.byKey(const Key('pe-view-cards')));
    await longSettle(tester);
    expect(find.byKey(const Key('card-99')), findsOneWidget);
    await reach(find.byKey(const Key('card-bar-99')));
    expect(find.byKey(const Key('price-99')), findsOneWidget);
    await shot(tester, 'incoming_cards');

    // «＋ جديد» asks, then empties
    await reach(find.byKey(const Key('pe-clear')));
    expect(find.text('وارد جديد؟'), findsOneWidget);
    await tap(tester, find.text('نعم'));
    await longSettle(tester);
    expect(find.byKey(const Key('card-99')), findsNothing);
    expect(find.text('ابحث عن دواء أو امسح باركوده لإضافته إلى الفاتورة الواردة.'), findsOneWidget);
    await shot(tester, 'incoming_cards_empty');
    await tester.drag(find.byKey(const Key('pe-list')), const Offset(0, 3000));
    await longSettle(tester);
    await shot(tester, 'incoming_cards_top');

    // the last tab: «حركات المواد»
    await tap(tester, find.byKey(const Key('pu-tab-pull')));
    await longSettle(tester);
    expect(find.byKey(const Key('pl-find')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«الفواتير»: a list edited (the stock by the difference), then cancelled (the stock back)', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    server.put('pharmacy_purchases', 'puabcdef1', {
      'id': 'puabcdef1', 'seq': 3, 'supplier': 'Sample Store', 'no': '15', 'date': '2026-12-20', 'cash': false, 'stmt': false, 'paid': 0, 'payments': [], 'returnAmt': 0, 'notes': '', 'cancelled': false,
      'createdTs': '2026-12-20T08:00:00.000Z',
      'items': [
        {'pid': 99, 'name': 'Augmentin 1g', 'qty': 4, 'bonus': 0, 'cost': 3000, 'expiry': '2029-03', 'batch': '', 'prevQty': 0, 'prevCost': 4500, 'expAdded': false, 'salePrice': 5750, 'bonusSale': 0, 'applied': true},
      ],
      '_su': 3000000,
    });
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    Future<void> openList() async {
      await tap(tester, find.byKey(const Key('lg-open-puabcdef1')));
      await settle(tester);
    }

    Future<void> doIt(String what) async {
      await tester.scrollUntilVisible(find.byKey(Key('lg-do-$what')), 200, scrollable: find.descendant(of: find.byKey(const Key('lg-sheet-scroll')), matching: find.byType(Scrollable)).first);
      await tap(tester, find.byKey(Key('lg-do-$what')));
      await longSettle(tester);
    }

    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-lists')));
    await longSettle(tester);
    await openList();
    // every line already in the stock: «تحديث المخزن» greyed out, nothing on a press
    expect(tester.widget<Opacity>(find.ancestor(of: find.byKey(const Key('lg-do-apply')), matching: find.byType(Opacity)).first).opacity, .45);
    await tap(tester, find.byKey(const Key('lg-do-apply')));
    expect(find.byKey(const Key('lg-do-apply')), findsOneWidget);
    await doIt('edit');
    // «وارد جديد» with the list in it, and the bar that says so
    expect(find.byKey(const Key('pe-editbar')), findsOneWidget);
    expect(find.text('حفظ التعديلات'), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    final page = find.descendant(of: find.byKey(const Key('pe-list')), matching: find.byType(Scrollable)).first;
    await tap(tester, find.byKey(const Key('pe-view-cards')));
    await settle(tester);
    // the card opens on its bar
    await tap(tester, find.byKey(const Key('card-bar-99')));
    await settle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('qty-99')), matching: find.byType(TextField)), '6');
    await settle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('pe-save')), 250, scrollable: page, maxScrolls: 60);
    await tap(tester, find.byKey(const Key('pe-save')));
    await longSettle(tester);
    await waitFor(tester, () => writer.purchased == 1);
    await longSettle(tester);
    final list = server.col('pharmacy_purchases')['puabcdef1']!;
    expect(((list['items'] as List).single as Map)['qty'], 6);
    expect(list['seq'], 3);
    expect(list['editedAt'], isNotNull);
    expect(server.col('pharmacy_stock')['99']!['qty'], 2 + 2, reason: 'the difference only');
    // back on «الفواتير», as the web's puTab('log')
    expect(find.byKey(const Key('lg-card-puabcdef1')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await openList();
    await doIt('cancel');
    expect(find.text('إلغاء الوارد؟'), findsOneWidget);
    await tap(tester, find.text('نعم، إلغاء'));
    await waitFor(tester, () => writer.listChanged == 1);
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['puabcdef1']!['cancelled'], true);
    expect(server.col('pharmacy_stock')['99']!['qty'], 0);
    expect(server.col('pharmacy_moves').keys, contains('pu:puabcdef1:cancel'));
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('a list whose answer was lost: once found on the server its draft goes', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer);
    await tester.runAsync(() => state.outbox.setSelling(true));
    writer.mode = Mode.lost;
    Future<void> type(String key, String v) async {
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), v);
      await settle(tester);
    }

    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: find.byType(Scrollable).first, maxScrolls: 60);
      await tap(tester, f);
      await settle(tester);
    }

    await tap(tester, find.byKey(const Key('tile-purch')));
    // the section opens on «وارد جديد», as the web's does
    await tap(tester, find.byKey(const Key('pu-tab-suppliers')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-lists')));
    await tap(tester, find.byKey(const Key('pu-new')));
    await longSettle(tester);
    await type('pe-supplier', 'Sample Store');
    await type('pe-no', '78');
    await tester.scrollUntilVisible(find.byKey(const Key('pe-find')), 250, scrollable: find.byType(Scrollable).first);
    await type('pe-find', 'Augmentin');
    await reach(find.byKey(const Key('found-99')));
    // the price is on the cards (the quick table has none)
    await reach(find.byKey(const Key('pe-view-cards')));
    await tester.scrollUntilVisible(find.byKey(const Key('price-99')), 200, scrollable: find.byType(Scrollable).first);
    // the count is read as the web's parseInt: «2.5» is 2
    await type('qty-99', '2.5');
    await type('cost-99', '3000');
    await reach(find.byKey(const Key('pe-save')));
    await longSettle(tester);
    await tap(tester, find.text('حفظ كما هي'));
    await waitFor(tester, () => writer.purchased == 1);
    await longSettle(tester);
    // the list is in the queue with what was typed, so the draft is not needed
    expect(state.outbox.ops, hasLength(1));
    expect(await tester.runAsync(() => own!.getMeta('pu_draft')), isNull);
    unawaited(state.outbox.pump());
    await waitFor(tester, () => state.outbox.ops.isEmpty);
    // found on the server by its move: not sent a second time
    expect(writer.calls, 1);
    expect(writer.purchased, 1);
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-new')));
    await longSettle(tester);
    expect(find.text('78'), findsNothing);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('sales card: the stock window saves counts and price, and «لم تُجرد بعد» opens it', (tester) async {
    debugDisableShadows = false;
    ScannerScreen.camera = false;
    addTearDown(() => ScannerScreen.camera = true);
    final (state, server, writer) = await stockPhone(tester);
    // as on a started phone: what the save reads back from the server is shown
    state.engine.seedRole(owner);
    unawaited(Navigator.of(tester.element(find.byKey(const Key('tile-pos')))).push(MaterialPageRoute<void>(builder: (_) => const SaleScreen())));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'augmentin');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('result-99')));
    webToastClear();
    Map<String, dynamic> stock() => server.col('pharmacy_stock')['99']!;

    await tap(tester, find.byKey(const Key('stock-99')));
    expect(find.text('مخزن المادة'), findsOneWidget);
    // «إلغاء» leaves without writing
    await tester.enterText(find.byKey(const Key('card-price')), '9000');
    await tap(tester, find.byKey(const Key('card-cancel')));
    expect(writer.calls, 0);

    await tap(tester, find.byKey(const Key('stock-99')));
    await tester.enterText(find.byKey(const Key('card-price')), '');
    await tap(tester, find.byKey(const Key('card-save')));
    expect(find.text('أدخل سعر المادة'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('card-price')), '9000');
    // «+ دفعة» adds a row that has to be filled or deleted (asked)
    await tap(tester, find.byKey(const Key('card-add')));
    final n = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('card-q-')).evaluate().length;
    await tap(tester, find.byKey(const Key('card-save')));
    expect(find.text('دفعة بلا تاريخ ولا عدد: احذفها أو عبّئها'), findsOneWidget);
    await tap(tester, find.byKey(Key('card-del-${n - 1}')));
    expect(find.text('حذف الدفعة؟'), findsOneWidget);
    await tap(tester, find.text('حذف').last);
    await tester.enterText(find.byKey(const Key('card-q-0')), '6');
    await longSettle(tester);
    expect(writer.calls, 0);
    await tap(tester, find.byKey(const Key('card-save')));
    await waitFor(tester, () => find.byKey(const Key('card-save')).evaluate().isEmpty);
    expect(intOf(stock()['qty']), 6);
    expect(stock()['counted'], true);
    expect(server.col('pharmacy_products')['99']!['price'], 9000);
    expect(server.col('pharmacy_moves').length, 1);
    expect(state.cart.bill.items.single.price, 9000, reason: 'the line is allocated again at the new price');

    // the button of an item never counted: only with setup mode and the setting
    expect(find.byKey(const Key('count-98')), findsNothing);
    state.engine.setupMode = true;
    state.scan = scanCfg({'posCount': true});
    webToastClear();
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'sunblock');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('result-98')));
    webToastClear();
    await tap(tester, find.byKey(const Key('count-98')));
    expect(find.text('مخزن المادة'), findsOneWidget);
    await tap(tester, find.byKey(const Key('card-cancel')));

    // the switch off: the window saves nothing
    await tester.runAsync(() => state.outbox.setSelling(false));
    await longSettle(tester);
    final calls = writer.calls;
    await tap(tester, find.byKey(const Key('stock-99')));
    await tester.enterText(find.byKey(const Key('card-price')), '7000');
    await tap(tester, find.byKey(const Key('card-save')));
    expect(find.text('لا تملك صلاحية تعديل المخزون من هذا الهاتف'), findsOneWidget);
    expect(writer.calls, calls);
    await close(tester, state);
  });

  testWidgets('sales card: a count-only save keeps a price changed elsewhere meanwhile', (tester) async {
    debugDisableShadows = false;
    ScannerScreen.camera = false;
    addTearDown(() => ScannerScreen.camera = true);
    final (state, server, _) = await stockPhone(tester);
    state.engine.seedRole(owner);
    unawaited(Navigator.of(tester.element(find.byKey(const Key('tile-pos')))).push(MaterialPageRoute<void>(builder: (_) => const SaleScreen())));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)), 'augmentin');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('result-99')));
    webToastClear();

    await tap(tester, find.byKey(const Key('stock-99')));
    // another device prices it while the window is open
    final pricing = server.col('pharmacy_products')['99']!['pricing'];
    server.col('pharmacy_products')['99'] = {...server.col('pharmacy_products')['99']!, 'price': 7000};
    await tester.enterText(find.byKey(const Key('card-q-0')), '6');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('card-save')));
    await waitFor(tester, () => find.byKey(const Key('card-save')).evaluate().isEmpty);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), greaterThanOrEqualTo(6));
    expect(server.col('pharmacy_products')['99']!['price'], 7000);
    expect(server.col('pharmacy_products')['99']!['pricing'], pricing);
    await close(tester, state);
  });

  testWidgets('«السجلات»: the hub, then «سجل الطلبيات»: a statement mark on a list and on a return, a line moved, the month closed', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.put('pharmacy_purchases', 'puabcdef1', {
      'id': 'puabcdef1', 'seq': 3, 'supplier': 'Sample Store', 'no': '15', 'date': '2026-12-20', 'cash': false, 'stmt': false, 'paid': 0, 'payments': [], 'returnAmt': 0, 'notes': '', 'cancelled': false,
      'createdTs': '2026-12-20T08:00:00.000Z', 'items': [{'pid': 99, 'name': 'Augmentin 1g', 'qty': 4, 'cost': 3000}], '_su': 3000000,
    });
    // lists of this app's own ids only (a move writes every line)
    server.col('pharmacy_purchases')
      ..remove('p1')
      ..remove('p2');
    server.put('pharmacy_ledger', 'rg1', {'id': 'rg1', 'kind': 'ret', 'mode': 'net', 'supplier': 'Sample Store', 'amount': 400, 'reason': 'تالف', 'date': '2026-12-05', 'createdTs': '2026-12-05T08:00:00.000Z', 'items': [], '_su': 3100000});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    // two returns wait for their credit note: on the card and on the tab
    expect(find.descendant(of: find.byKey(const Key('hb-card-ret')), matching: find.text('2')), findsOneWidget);
    expect(find.text('السجلات (2)'), findsOneWidget);
    await tap(tester, find.byKey(const Key('hb-card-month')));
    await longSettle(tester);
    // the month's lines by date: the general return, the list of the 20th
    for (final (i, id) in ['rg1', 'puabcdef1'].indexed) {
      expect(find.byKey(Key('pm-row-$id')), findsOneWidget, reason: id);
      expect(tester.getTopLeft(find.byKey(Key('pm-seq-${i + 1}'))).dy, lessThan(tester.getTopLeft(find.byKey(Key('pm-row-$id'))).dy + 60));
    }
    expect(find.text('اقتطاع مردود غير مقطوع'), findsNothing);
    expect(find.text('مردود عام — تالف'), findsOneWidget);
    final page = find.descendant(of: find.byKey(const Key('pm-list')), matching: find.byType(Scrollable)).first;
    Future<void> show(String k) => tester.scrollUntilVisible(find.byKey(Key(k)), 150, scrollable: page, maxScrolls: 40);
    // «الكشف» on the list, then on the return
    await show('pm-ck-2');
    await tap(tester, find.byKey(const Key('pm-ck-2')));
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['puabcdef1']!['stmt'], true);
    await show('pm-ck-1');
    await tap(tester, find.byKey(const Key('pm-ck-1')));
    await longSettle(tester);
    expect(server.col('pharmacy_ledger')['rg1']!['stmt'], true);
    expect(server.col('pharmacy_ledger')['rg1']!['amount'], 400, reason: 'merged, the rest kept');
    // the 2nd line to the top: every line gets its place
    await show('pm-seq-2');
    await tap(tester, find.byKey(const Key('pm-seq-2')));
    await settle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('pm-seq-input')), matching: find.byType(EditableText)).first, '1');
    await tap(tester, find.byKey(const Key('pm-seq-ok')));
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['puabcdef1']!['ord_stmt'], 1);
    expect(server.col('pharmacy_ledger')['rg1']!['ord_stmt'], 2);
    // closing the month, asked first
    await tester.scrollUntilVisible(find.byKey(const Key('pm-close')), -150, scrollable: page, maxScrolls: 40);
    await tap(tester, find.byKey(const Key('pm-close')));
    await settle(tester);
    expect(find.text('إغلاق شهر 12/2026؟'), findsOneWidget);
    await tap(tester, find.text('إغلاق'));
    await longSettle(tester);
    final closed = server.col('pharmacy_ledger')['close-2026-12']!;
    expect([closed['kind'], closed['month'], closed['del'], closed['date']], ['close', '2026-12', false, '2026-12-26']);
    await waitFor(tester, () => find.text('هذا الشهر مُغلق (أُرسل للحسابات)').evaluate().isNotEmpty);
    expect(find.text('إعادة فتح الشهر'), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('«المردود للمذاخر»: a credit note, then the return deleted with its stock given back', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    final before = intOf(server.col('pharmacy_stock')['99']!['qty']);
    server.put('pharmacy_ledger', 'rg9', {
      'id': 'rg9', 'kind': 'ret', 'mode': 'net', 'supplier': 'Sample Store', 'listId': '', 'listNo': '', 'amount': 6000, 'reason': 'تالف', 'date': '2026-12-05',
      'createdTs': '2026-12-05T08:00:00.000Z', 'stockOut': true, 'items': [{'pid': 99, 'name': 'Augmentin 1g', 'qty': 2, 'cost': 3000, 'bq': 0}], '_su': 3100000,
    });
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-ret')));
    await longSettle(tester);
    expect(find.text('بانتظار فاتورة المردود · 21 يوم'), findsOneWidget);
    // «تسجيل فاتورة المردود»
    await tap(tester, find.byKey(const Key('rt-open-rg9')));
    await tap(tester, find.byKey(const Key('rt-do-cn')));
    await tester.enterText(find.descendant(of: find.byKey(const Key('rt-cn-no')), matching: find.byType(EditableText)), 'CN-11');
    await tap(tester, find.byKey(const Key('sw-ok')));
    await longSettle(tester);
    final ev = server.col('pharmacy_ledger')['rg9']!;
    expect([ev['cnNo'], ev['cnDate'], ev['amount']], ['CN-11', '2026-12-26', 6000]);
    await waitFor(tester, () => find.text('فاتورة مردود CN-11').evaluate().isNotEmpty);
    // «حذف», the stock given back
    await tap(tester, find.byKey(const Key('rt-open-rg9')));
    await tap(tester, find.byKey(const Key('rt-do-delete')));
    expect(find.text('إعادة الكميات إلى المخزن'), findsOneWidget);
    await tap(tester, find.byKey(const Key('ask-ok')));
    await longSettle(tester);
    final gone = server.col('pharmacy_ledger')['rg9']!;
    expect([gone['del'], gone['cnNo']], [true, 'CN-11']);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before + 2);
    expect(server.col('pharmacy_moves').keys, contains('lgdel:rg9'));
    await waitFor(tester, () => find.byKey(const Key('rt-card-rg9')).evaluate().isEmpty);
    await close(tester, state);
  });

  testWidgets('«＋ تسجيل مردود»: a new supplier, an item from the stock taken out (asked first when short), the journal and the supplier written', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-ret')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('rt-new')));
    await longSettle(tester);
    // nothing typed: the supplier is asked for, nothing written
    await tap(tester, find.byKey(const Key('rn-save')));
    expect(find.text('اكتب اسم المذخر'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    await tester.enterText(find.descendant(of: find.byKey(const Key('rn-sup')), matching: find.byType(EditableText)), 'مذخر الاختبار');
    await tester.enterText(find.descendant(of: find.byKey(const Key('rn-search')), matching: find.byType(EditableText)), 'Augmentin');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('rn-found-99')));
    await tester.enterText(find.descendant(of: find.byKey(const Key('rn-qty-0')), matching: find.byType(EditableText)), '3');
    await tester.enterText(find.descendant(of: find.byKey(const Key('rn-cost-0')), matching: find.byType(EditableText)), '2500');
    await longSettle(tester);
    final ledgerBefore = server.col('pharmacy_ledger').length;
    await tap(tester, find.byKey(const Key('rn-save')));
    // 3 back, 2 in the stock: asked first, then the stock goes to 0
    expect(find.text('الكمية أكبر من الموجود في المخزن'), findsOneWidget);
    await tap(tester, find.text('متابعة'));
    await longSettle(tester);
    final added = server.col('pharmacy_ledger').values.where((e) => e['supplier'] == 'مذخر الاختبار').toList();
    expect(server.col('pharmacy_ledger').length, ledgerBefore + 1);
    final ev = added.single;
    expect([ev['kind'], ev['amount'], ev['stockOut'], ev['mode'], ev['listId'], ev['deductMonth'], ev['upd'], ev['_u']], ['ret', 7500, true, 'net', '', '', ev['upd'], ev['upd']]);
    expect(ev['items'], [{'pid': 99, 'name': ev['items'][0]['name'], 'qty': 3, 'cost': 2500, 'bq': 0}]);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), 0);
    expect(server.col('pharmacy_moves').keys, contains('lgret:${ev['id']}'));
    expect(server.col('pharmacy_suppliers').values.where((x) => x['name'] == 'مذخر الاختبار'), hasLength(1));
    final log = server.col('pharmacy_log')['lr_${ev['id']}_99']!;
    expect([log['action'], log['changes']], ['qty', [{'f': 'الكمية (مردود إلى مذخر الاختبار)', 'from': '2', 'to': '0'}]]);
    await waitFor(tester, () => find.byKey(Key('rt-card-${ev['id']}')).evaluate().isNotEmpty);
    await close(tester, state);
  });

  testWidgets('«المردود غير المقطوع»: only those, the piled-up and the planned sums, the year kept on the phone', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    Json ret(String id, String date, double amount, {String mode = 'unrec', String deduct = ''}) => {
          'id': id, 'kind': 'ret', 'mode': mode, 'supplier': 'Sample Store', 'listId': '', 'listNo': '', 'amount': amount, 'reason': 'تالف', 'date': date,
          'createdTs': '${date}T08:00:00.000Z', 'deductMonth': deduct, 'items': [], '_su': 3100000,
        };
    server.put('pharmacy_ledger', 'u1', ret('u1', '2026-12-05', 1200));
    server.put('pharmacy_ledger', 'u2', ret('u2', '2025-11-02', 800, deduct: '2026-01'));
    server.put('pharmacy_ledger', 'n1', ret('n1', '2026-12-06', 5000, mode: 'net'));
    final state = await open(tester, owner, own: own, server: server, now: () => DateTime(2026, 12, 26, 12));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-unrec')));
    await longSettle(tester);
    expect(find.text('مجموع المردود غير المقطوع'), findsOneWidget);
    expect(find.byKey(const Key('rt-card-u1')), findsOneWidget);
    expect(find.byKey(const Key('rt-card-u2')), findsOneWidget);
    expect(find.byKey(const Key('rt-card-n1')), findsNothing);
    expect(find.byKey(const Key('rt-new')), findsNothing);
    expect(find.textContaining('متراكم: 1,200 • مُحدَّد اقتطاعه: 800'), findsOneWidget);
    await tap(tester, find.byKey(const Key('reg-opts-head')));
    await tester.enterText(find.descendant(of: find.byKey(const Key('ur-year')), matching: find.byType(EditableText)), '2025');
    await longSettle(tester);
    expect(find.byKey(const Key('rt-card-u1')), findsNothing);
    expect(find.byKey(const Key('rt-card-u2')), findsOneWidget);
    final raw = await tester.runAsync<String?>(() => state.db.getDevice('lg_opts'));
    final saved = jsonDecode(raw ?? '{}') as Map;
    expect(saved['lgunrec-y'], '2025');
    await tester.enterText(find.descendant(of: find.byKey(const Key('ur-year')), matching: find.byType(EditableText)), '2024');
    await longSettle(tester);
    expect(find.text('لا يوجد مردود غير مقطوع.'), findsOneWidget);
    await close(tester, state);
  });

  testWidgets('«تحديث المواد»: the changes listed first, «إلغاء» writes nothing, «تحديث» writes cost and last purchase, no quantity', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.col('pharmacy_products')['99'] ??= {'id': 99, 'name': 'Backfill Item', 'price': 9000, 'inStock': true};
    server.col('pharmacy_stock')['99'] ??= {'id': 99, 'qty': 4};
    server.col('pharmacy_purchases')['pu1700000000002'] = {'id': 'pu1700000000002', 'supplier': 'مذخر', 'no': '2', 'date': '2026-12-20', 'items': [{'pid': 99, 'qty': 1, 'cost': 1234, 'expiry': '2028-01'}]};
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-sup')));
    await longSettle(tester);
    String stock() => jsonEncode(server.col('pharmacy_stock'));
    Map<String, Object?> quantities() => {for (final e in server.col('pharmacy_stock').entries) e.key: e.value['qty']};
    final before = stock(), had = quantities();
    await tap(tester, find.byKey(const Key('sp-backfill')));
    await longSettle(tester);
    expect(find.byKey(const Key('sp-bf-list')), findsOneWidget);
    await tap(tester, find.text('إلغاء'));
    await longSettle(tester);
    expect(stock(), before);
    await tap(tester, find.byKey(const Key('sp-backfill')));
    await longSettle(tester);
    await tap(tester, find.text('تحديث'));
    await longSettle(tester);
    expect(stock(), isNot(before));
    expect(quantities(), had);
    expect((server.col('pharmacy_stock')['99']!['costPrice'], server.col('pharmacy_stock')['99']!['qty']), (1234, 4));
    await close(tester, state);
  });

  testWidgets('«حركات المواد»: an item found by its name or its barcode opens its report', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.col('pharmacy_purchases')['pu1700000000001'] = {
      'id': 'pu1700000000001', 'supplier': 'Alpha', 'no': 'A-7', 'date': '2025-03-02',
      'items': [{'pid': 100, 'qty': 6, 'cost': 100}]
    };
    await open(tester, owner, own: own, server: server, writer: FakeWriter(server), now: () => DateTime(2026, 12, 26, 12));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    expect(find.text('حركات المواد'), findsOneWidget);
    await tap(tester, find.byKey(const Key('pu-tab-pull')));
    await longSettle(tester);
    await tester.enterText(find.byKey(const Key('pl-find')), '6291041500213');
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('pl-found-100')));
    await longSettle(tester);
    expect(find.byKey(const Key('pl-report')), findsOneWidget);
    expect(find.text('A-7'), findsOneWidget);
    await tap(tester, find.byKey(const Key('pl-done')));
    await longSettle(tester);
    expect(find.text('SAMPLE BRAND'), findsOneWidget);
  });

  testWidgets('«المذاخر»: a supplier added, renamed with its list, then closed, never deleted', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.col('pharmacy_purchases')['pu1700000000001'] = {'id': 'pu1700000000001', 'supplier': 'مذخر قديم', 'no': '1', 'date': '2026-12-20', 'items': <Object>[]};
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-sup')));
    await longSettle(tester);
    Finder field(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText));
    List<Map<String, dynamic>> records(String name) => [for (final r in server.col('pharmacy_suppliers').values) if (r['name'] == name) r];
    await tap(tester, find.byKey(const Key('sp-add')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('sp-f-save')));
    expect(find.text('اكتب اسم المذخر'), findsOneWidget);
    await tester.enterText(field('sp-f-name'), 'مذخر جديد');
    await tester.enterText(field('sp-f-phone'), '0770');
    await tap(tester, find.byKey(const Key('sp-f-save')));
    await longSettle(tester);
    expect((records('مذخر جديد').single['phone'], records('مذخر جديد').single['closed']), ('0770', false));
    // a name only its list has: the new one goes to the record and the list
    await tester.scrollUntilVisible(find.byKey(const Key('sp-edit-مذخر قديم')), 100, scrollable: find.descendant(of: find.byKey(const Key('sp-list')), matching: find.byType(Scrollable)).first);
    await tap(tester, find.byKey(const Key('sp-edit-مذخر قديم')));
    await longSettle(tester);
    await tester.enterText(field('sp-f-name'), 'مذخر بعد التغيير');
    await tap(tester, find.byKey(const Key('sp-f-save')));
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['pu1700000000001']!['supplier'], 'مذخر بعد التغيير');
    expect(records('مذخر بعد التغيير'), hasLength(1));
    await waitFor(tester, () => find.byKey(const Key('sp-edit-مذخر بعد التغيير')).evaluate().isNotEmpty);
    await tester.scrollUntilVisible(find.byKey(const Key('sp-edit-مذخر بعد التغيير')), 100, scrollable: find.descendant(of: find.byKey(const Key('sp-list')), matching: find.byType(Scrollable)).first);
    await tap(tester, find.byKey(const Key('sp-edit-مذخر بعد التغيير')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('sp-f-delete')));
    await longSettle(tester);
    await tap(tester, find.text('إغلاق المذخر'));
    await longSettle(tester);
    expect(records('مذخر بعد التغيير').single['closed'], true);
    await close(tester, state);
  });

  testWidgets('«التسديد والحسابات»: a receipt added, a payment with its discount and a new supplier, marked, then deleted after a question', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-pay')));
    await longSettle(tester);
    // a receipt: the amount is asked for, then it is written
    await tap(tester, find.byKey(const Key('py-seg-recv')));
    await tap(tester, find.byKey(const Key('py-add')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('py-f-save')));
    expect(find.text('أدخل مبلغ الوصل'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byKey(const Key('py-f-no')), matching: find.byType(EditableText)), 'R-7');
    await tester.enterText(find.descendant(of: find.byKey(const Key('py-f-amount')), matching: find.byType(EditableText)), '400000');
    await tap(tester, find.byKey(const Key('py-f-save')));
    await longSettle(tester);
    final recv = server.col('pharmacy_ledger').values.where((e) => e['kind'] == 'recv').single;
    expect([recv['no'], recv['amount'], recv['date']], ['R-7', 400000, '2026-12-26']);
    await waitFor(tester, () => find.text('وصل R-7').evaluate().isNotEmpty);
    // a payment: 98,000 paid at 2% is 2,000 of discount, 100,000 before it
    await tap(tester, find.byKey(const Key('py-seg-sup')));
    await tap(tester, find.byKey(const Key('py-add')));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('py-f-sup')), matching: find.byType(EditableText)), 'مذخر الاختبار');
    await tester.enterText(find.descendant(of: find.byKey(const Key('py-f-net')), matching: find.byType(EditableText)), '98000');
    await tester.enterText(find.descendant(of: find.byKey(const Key('py-f-pct')), matching: find.byType(EditableText)), '2');
    await longSettle(tester);
    expect(find.text('المبلغ قبل الخصم: 100,000 د.ع'), findsOneWidget);
    await tap(tester, find.byKey(const Key('py-f-save')));
    await longSettle(tester);
    final pay = server.col('pharmacy_ledger').values.where((e) => e['kind'] == 'pay' && e['supplier'] == 'مذخر الاختبار').single;
    expect([pay['gross'], pay['disc'], pay['net'], pay['pct'], pay['by'], pay['stmt']], [100000, 2000, 98000, 2, 'accounts', false]);
    expect(server.col('pharmacy_suppliers').values.where((x) => x['name'] == 'مذخر الاختبار'), hasLength(1));
    final id = '${pay['id']}';
    await waitFor(tester, () => find.byKey(Key('py-card-$id')).evaluate().isNotEmpty);
    // «استلمت الكشف»
    await tap(tester, find.byKey(Key('py-card-$id')));
    await tap(tester, find.byKey(const Key('py-do-stmt')));
    await longSettle(tester);
    expect(server.col('pharmacy_ledger')[id]!['stmt'], true);
    // «حذف»: asked first; «إلغاء» keeps it
    await tap(tester, find.byKey(Key('py-card-$id')));
    await tap(tester, find.byKey(const Key('py-do-delete')));
    expect(find.text('حذف هذا السجل؟'), findsOneWidget);
    await tap(tester, find.text('إلغاء'));
    await longSettle(tester);
    expect(server.col('pharmacy_ledger')[id]!['del'], isNull);
    await tap(tester, find.byKey(Key('py-card-$id')));
    await tap(tester, find.byKey(const Key('py-do-delete')));
    await tap(tester, find.text('حذف').last);
    await longSettle(tester);
    expect(server.col('pharmacy_ledger')[id]!['del'], true);
    await waitFor(tester, () => find.byKey(Key('py-card-$id')).evaluate().isEmpty);
    await close(tester, state);
  });

  testWidgets('«البونص»: a gift into the stock, edited, deleted after a question; an imported line priced, the imported requests deleted', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    server.put('pharmacy_purchases', 'pimp-77', {'id': 'pimp-77', 'supplier': 'مذخر تجريبي', 'no': 'BONUS-2026-12-20-1', 'bonusOnly': true, 'date': '2026-12-20', 'items': [{'pid': 99, 'name': 'X', 'qty': 0, 'bonus': 3, 'cost': 0}], '_su': 2500001});
    server.put('pharmacy_ledger', 'q9', {'id': 'q9', 'kind': 'breq', 'imp': true, 'name': 'Old', 'qty': 5, 'sale': 0, 'date': '', '_su': 2500002});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-bonus')));
    await longSettle(tester);
    // the imported line: its sale value
    await tap(tester, find.byKey(const Key('bn-card-pimp-77-0')));
    await tester.enterText(find.descendant(of: find.byKey(const Key('bn-line-price')), matching: find.byType(EditableText)), '13500');
    await tap(tester, find.text('حفظ'));
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')['pimp-77']!['items'][0]['bonusSale'], 13500);
    // a gift: nothing typed is refused; then into the stock
    await tap(tester, find.byKey(const Key('bn-req')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bn-f-save')));
    expect(find.text('اكتب اسم المادة'), findsOneWidget);
    final name = str(state.product('99')!['name']);
    final before = intOf(server.col('pharmacy_stock')['99']!['qty']);
    await tester.enterText(find.descendant(of: find.byKey(const Key('bn-f-name')), matching: find.byType(EditableText)), name);
    await tester.enterText(find.descendant(of: find.byKey(const Key('bn-f-qty')), matching: find.byType(EditableText)), '4');
    await tester.enterText(find.descendant(of: find.byKey(const Key('bn-f-rep')), matching: find.byType(EditableText)), 'أحمد');
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bn-f-save')));
    await longSettle(tester);
    final g = server.col('pharmacy_ledger').values.where((e) => e['kind'] == 'breq' && e['rep'] == 'أحمد').single;
    expect([g['qty'], g['pid'], g['applied'], g['gen'], g['date']], [4, 99, true, 1, '2026-12-26']);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before + 4);
    final id = '${g['id']}';
    await waitFor(tester, () => find.byKey(Key('bn-card-$id')).evaluate().isNotEmpty);
    // edited to 6: the stock follows
    await tap(tester, find.byKey(Key('bn-card-$id')));
    await longSettle(tester);
    await tester.enterText(find.descendant(of: find.byKey(const Key('bn-f-qty')), matching: find.byType(EditableText)), '6');
    await tap(tester, find.byKey(const Key('bn-f-save')));
    await longSettle(tester);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before + 6);
    expect(server.col('pharmacy_ledger')[id]!['gen'], 2);
    // deleted: asked first, then given back
    await tap(tester, find.byKey(Key('bn-card-$id')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bn-f-delete')));
    expect(find.text('حذف هذا البونص؟'), findsOneWidget);
    await tap(tester, find.text('حذف').last);
    await longSettle(tester);
    expect(server.col('pharmacy_ledger')[id]!['del'], true);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before);
    // the imported requests: asked, then gone for good
    await tap(tester, find.byKey(const Key('bn-imp-del')));
    expect(find.text('حذف 1 طلب بونص مستورد؟'), findsOneWidget);
    await tap(tester, find.text('حذف').last);
    await longSettle(tester);
    expect(server.col('pharmacy_ledger').containsKey('q9'), isFalse);
    await close(tester, state);
  });
  testWidgets('«قائمة بونص (إدخال كامل)»: started from «البونص», a free item into the stock (not a purchase), edited, then deleted', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    Future<void> type(String key, String v) async {
      await tester.enterText(find.descendant(of: find.byKey(Key(key)), matching: find.byType(TextField)), v);
      await settle(tester);
    }

    Finder page() => find.descendant(of: find.byKey(const Key('pe-list')), matching: find.byType(Scrollable)).first;
    Future<void> reach(Finder f) async {
      await tester.scrollUntilVisible(f, 250, scrollable: page(), maxScrolls: 60);
      await tap(tester, f);
      await longSettle(tester);
    }

    final before = intOf(server.col('pharmacy_stock')['99']!['qty']);
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    // a normal list being typed: asked before it goes
    await type('pe-supplier', 'Sample Store');
    await tester.scrollUntilVisible(find.byKey(const Key('pe-find')), 250, scrollable: page());
    await type('pe-find', 'Augmentin');
    await reach(find.byKey(const Key('found-99')));
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-bonus')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bn-gift')));
    await longSettle(tester);
    expect(find.text('بدء قائمة بونص جديدة؟'), findsOneWidget);
    await tap(tester, find.text('نعم'));
    await longSettle(tester);
    // the gift form: no statement, no table, no totals
    expect(find.text('المذخر / المندوب'), findsOneWidget);
    expect(find.text('رقم القائمة (اختياري)'), findsOneWidget);
    expect(find.byKey(const Key('pe-giftbar')), findsOneWidget);
    expect(find.byKey(const Key('pe-gift-del')), findsNothing);
    for (final k in ['pe-stmt', 'pe-cash', 'pe-import', 'pe-viewbar', 'pe-totals']) {
      expect(find.byKey(Key(k)), findsNothing, reason: k);
    }
    expect(find.text('حفظ البونص وإضافته للمخزن'), findsOneWidget);
    // nothing typed: the web's messages
    await reach(find.byKey(const Key('pe-save')));
    expect(find.text('اكتب اسم المذخر أو المندوب'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    await longSettle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('pe-supplier')), -250, scrollable: page());
    await type('pe-supplier', 'مندوب تجريبي');
    await reach(find.byKey(const Key('pe-save')));
    expect(find.text('أضف مادة واحدة على الأقل مع عدد البونص'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    await longSettle(tester);
    // an item: one free piece, then one more of it
    await tester.scrollUntilVisible(find.byKey(const Key('pe-find')), -250, scrollable: page());
    await type('pe-find', 'Augmentin');
    await reach(find.byKey(const Key('found-99')));
    await type('pe-find', 'Augmentin');
    await reach(find.byKey(const Key('found-99')));
    expect(find.byKey(const Key('qty-99')), findsNothing);
    expect(find.byKey(const Key('cost-99')), findsNothing);
    expect(find.text('عدد البونص (مجاني)'), findsOneWidget);
    final bonus = find.descendant(of: find.byKey(const Key('bonus-99')), matching: find.byType(EditableText));
    expect(tester.widget<EditableText>(bonus).controller.text, '2');
    await reach(find.byKey(const Key('pe-save')));
    expect(find.text('مواد بلا تاريخ نفاذ'), findsOneWidget);
    await tap(tester, find.text('حفظ كما هي'));
    await waitFor(tester, () => writer.purchased == 1);
    await longSettle(tester);
    final list = server.col('pharmacy_purchases').values.singleWhere((r) => r['gift'] == true);
    expect((list['supplier'], list['bonusOnly'], list.containsKey('seq'), list['paid']), ('مندوب تجريبي', true, false, 0));
    expect('${list['no']}', startsWith('BONUS-2026-12-26-'));
    final line = (list['items'] as List).single as Map;
    expect((line['qty'], line['bonus'], line['cost']), (0, 2, 0));
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before + 2);
    expect(server.col('pharmacy_stock')['99']!['lastPurchase'], d.stock['99']!['lastPurchase'], reason: 'a gift is not a purchase');
    // back on «البونص», the list among the free items
    final id = '${list['id']}';
    await waitFor(tester, () => find.byKey(Key('bn-card-$id-0')).evaluate().isNotEmpty);
    // edited from there: one free piece more, the stock by the difference
    await tap(tester, find.byKey(Key('bn-card-$id-0')));
    await longSettle(tester);
    expect(find.byKey(const Key('pe-giftbar')), findsOneWidget);
    expect(find.byKey(const Key('pe-editbar')), findsOneWidget);
    await reach(find.byKey(const Key('card-bar-99')));
    await type('bonus-99', '3');
    await reach(find.byKey(const Key('pe-save')));
    if (find.text('حفظ كما هي').evaluate().isNotEmpty) await tap(tester, find.text('حفظ كما هي'));
    await waitFor(tester, () => writer.purchased == 2);
    await longSettle(tester);
    expect((((server.col('pharmacy_purchases')[id]!['items'] as List).single as Map)['bonus']), 3);
    expect(server.col('pharmacy_purchases')[id]!['gift'], true);
    expect(server.col('pharmacy_purchases')[id]!.containsKey('seq'), isFalse);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before + 3);
    // deleted from its edit: asked first, the stock back
    await waitFor(tester, () => find.byKey(Key('bn-card-$id-0')).evaluate().isNotEmpty);
    await tap(tester, find.byKey(Key('bn-card-$id-0')));
    await longSettle(tester);
    await tester.scrollUntilVisible(find.byKey(const Key('pe-gift-del')), 250, scrollable: page());
    await tap(tester, find.byKey(const Key('pe-gift-del')));
    await longSettle(tester);
    expect(find.text('إلغاء الوارد؟'), findsOneWidget);
    await tap(tester, find.text('نعم، إلغاء'));
    await waitFor(tester, () => writer.listChanged == 1);
    await longSettle(tester);
    expect(server.col('pharmacy_purchases')[id]!['cancelled'], true);
    expect(intOf(server.col('pharmacy_stock')['99']!['qty']), before);
    expect(find.byKey(const Key('bn-list')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });
  testWidgets('«سجل ربط البونص»: an imported bonus linked to a list, then to a representative, unlinked after a question, deleted after a question', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.put('pharmacy_purchases', 'puabcdef1', {'id': 'puabcdef1', 'supplier': 'Sample Store', 'no': 'A-9', 'date': '2026-12-20', 'items': [{'pid': 1, 'qty': 2, 'cost': 1000}], '_su': 2400000});
    server.put('pharmacy_ledger', 'm7', {'id': 'm7', 'kind': 'bimp', 'imp': true, 'name': 'Imported Item', 'qty': 3, 'sale': 4500, 'supplier': 'Sample Store', 'rep': '', 'linkRid': '', 'linkNo': '', 'date': '2026-12-19', '_su': 2500001});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    Json ev() => server.col('pharmacy_ledger')['m7']!;
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-blink')));
    await longSettle(tester);
    expect(find.byKey(const Key('bl-card-m7')), findsOneWidget);
    expect(find.text('غير مربوط'), findsWidgets);
    // linked: nothing picked is refused, then the list of the same supplier
    await tap(tester, find.byKey(const Key('bl-link-m7')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bl-save')));
    expect(find.text('اختر قائمة'), findsOneWidget);
    // the search keeps the lists whose number or supplier has the words
    await tester.enterText(find.byKey(const Key('bl-find')), 'a-9');
    await settle(tester);
    expect(find.byKey(const Key('bl-opt-p1')), findsNothing);
    await tap(tester, find.byKey(const Key('bl-opt-puabcdef1')));
    await tap(tester, find.byKey(const Key('bl-save')));
    await waitFor(tester, () => ev()['linkRid'] == 'puabcdef1');
    await longSettle(tester);
    expect((ev()['linkNo'], ev()['linkSup'], ev()['rep']), ('A-9', 'Sample Store', ''));
    // «غير مربوط» shows no linked one
    expect(find.byKey(const Key('bl-card-m7')), findsNothing);
    await tap(tester, find.byKey(const Key('reg-opts-head')));
    await tap(tester, find.byKey(const Key('bl-st')));
    await tap(tester, find.byKey(const Key('bl-st-all')));
    await longSettle(tester);
    expect(find.text('قائمة A-9'), findsOneWidget);
    // a representative's gift instead: no name is refused
    await tap(tester, find.byKey(const Key('bl-link-m7')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('bl-m2')));
    await tap(tester, find.byKey(const Key('bl-save')));
    expect(find.text('اكتب اسم المندوب'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('bl-rep')), 'سامر');
    await tap(tester, find.byKey(const Key('bl-save')));
    await waitFor(tester, () => ev()['rep'] == 'سامر');
    await longSettle(tester);
    expect(ev()['linkRid'], '');
    expect(find.text('هدية مندوب: سامر'), findsOneWidget);
    // unlinked after a question
    await tap(tester, find.byKey(const Key('bl-unlink-m7')));
    expect(find.text('إلغاء ربط هذا البونص؟'), findsOneWidget);
    await tap(tester, find.text('إلغاء الربط').last);
    await waitFor(tester, () => ev()['rep'] == '');
    await longSettle(tester);
    // deleted after a question
    await tap(tester, find.byKey(const Key('bl-del-m7')));
    expect(find.text('حذف هذا البونص؟'), findsOneWidget);
    await tap(tester, find.text('حذف').last);
    await waitFor(tester, () => ev()['del'] == true);
    await longSettle(tester);
    expect(ev()['delBy'], isNotEmpty);
    expect(find.byKey(const Key('bl-card-m7')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«سجل توحيد الوارد»: two names ticked, nothing picked refused, then made one under an item of the stock; the lines take its name and link', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final item = sampleData().pub['99']!;
    server.put('pharmacy_products', '99', Map.of(item));
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    Json line(String id) => ((server.col('pharmacy_purchases')[id]!['items'] as List).first as Map).cast<String, dynamic>();
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-unify')));
    await longSettle(tester);
    expect(find.text('بدون ربط'), findsNWidgets(3));
    expect(find.byKey(const Key('un-bar')), findsNothing);
    await tap(tester, find.byKey(const Key('un-row-itema|')));
    await tap(tester, find.byKey(const Key('un-row-itemb|')));
    expect(find.text('2 محددة'), findsOneWidget);
    await tap(tester, find.byKey(const Key('un-apply')));
    await longSettle(tester);
    expect(find.text('توحيد 2 مادة'), findsOneWidget);
    await tap(tester, find.byKey(const Key('un-save')));
    expect(find.text('اختر مادة من المخزن'), findsOneWidget);
    await tap(tester, find.byKey(const Key('un-m2')));
    await tester.enterText(find.byKey(const Key('un-name')), '');
    await tap(tester, find.byKey(const Key('un-save')));
    expect(find.text('اكتب الاسم الموحد'), findsOneWidget);
    await tap(tester, find.byKey(const Key('un-m1')));
    await tester.enterText(find.byKey(const Key('un-find')), str(item['name']));
    await settle(tester);
    await tap(tester, find.byKey(const Key('un-opt-99')));
    await tap(tester, find.byKey(const Key('un-save')));
    await waitFor(tester, () => line('p2')['pid'] == 99);
    await longSettle(tester);
    expect(line('p1'), {'name': item['name'], 'qty': 10, 'cost': 1000, 'pid': 99, 'company': item['brand'], 'uni': 1});
    expect(line('p2')['name'], item['name']);
    // Item C stays as it was; the prices of the lists never change
    expect(line('p3'), {'name': 'Item C', 'qty': 1, 'cost': 700});
    expect(find.text('تم التوحيد'), findsOneWidget);
    await tap(tester, find.text('حسناً').last);
    await longSettle(tester);
    expect(find.byKey(const Key('un-bar')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«المناقلة بين الصيدليات»: a pharmacy added, a transfer sent out of the stock, opened and deleted with its stock given back', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final sample = sampleData();
    server.put('pharmacy_products', '99', Map.of(sample.pub['99']!));
    server.put('pharmacy_stock', '99', Map.of(sample.stock['99']!));
    server.put('pharmacy_cost', '99', Map.of(sample.cost['99']!));
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    num qty() => server.col('pharmacy_stock')['99']!['qty'] as num;
    List<Json> events(String kind) => [for (final e in server.col('pharmacy_ledger').values) if (e['kind'] == kind) e];
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('hb-card-xfer')));
    await longSettle(tester);
    expect(find.text('لا توجد مناقلات. أضف صيدلية ثم سجّل أول مناقلة.'), findsOneWidget);
    // a payment needs a pharmacy first
    await tap(tester, find.byKey(const Key('xf-pay')));
    await settle(tester);
    expect(find.text('أضف صيدلية أولاً'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    await settle(tester);
    // a pharmacy: its name asked for
    await tap(tester, find.byKey(const Key('xf-pharm')));
    await settle(tester);
    await tap(tester, find.byKey(const Key('xf-pharm-ok')));
    await settle(tester);
    expect(find.text('اكتب الاسم'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('xf-pharm-input')), 'صيدلية الأمل');
    await tap(tester, find.byKey(const Key('xf-pharm-ok')));
    await waitFor(tester, () => events('pharm').isNotEmpty);
    await longSettle(tester);
    expect(events('pharm').single['name'], 'صيدلية الأمل');
    // a transfer: nothing in it is refused, then one Augmentin sent
    await tap(tester, find.byKey(const Key('xf-new')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('lgx-save')));
    await settle(tester);
    expect(find.text('أضف مادة واحدة على الأقل بعدد صحيح'), findsOneWidget);
    await tap(tester, find.text('حسناً'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('lgx-search')), 'Augmentin');
    await settle(tester);
    await tap(tester, find.byKey(const Key('lgx-found-99')));
    await settle(tester);
    expect(find.text('المبلغ: 4,500 د.ع'), findsOneWidget);
    await tap(tester, find.byKey(const Key('lgx-save')));
    await waitFor(tester, () => events('xfer').isNotEmpty);
    await longSettle(tester);
    final ev = events('xfer').single;
    expect([ev['pharmacy'], ev['dir'], ev['mode'], ev['amount'], ev['stockApplied']], ['صيدلية الأمل', 'out', 'credit', 4500, true]);
    expect(qty(), 1);
    expect(find.text('إرسال (بالآجل)'), findsOneWidget);
    // opened, deleted, its quantity back
    await tap(tester, find.byKey(Key('xf-card-${ev['id']}')));
    await longSettle(tester);
    expect(find.text('Augmentin 1g'), findsOneWidget);
    await tap(tester, find.byKey(const Key('xf-do-delete')));
    await settle(tester);
    expect(find.text('عكس أثره على المخزن'), findsOneWidget);
    await tap(tester, find.byKey(const Key('ask-ok')));
    await waitFor(tester, () => events('xfer').single['del'] == true);
    await longSettle(tester);
    expect(qty(), 2);
    expect(find.text('لا توجد مناقلات. أضف صيدلية ثم سجّل أول مناقلة.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«المنتهي والتالف»: an expired item written off with its batch, edited, then deleted with its stock given back', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final sample = sampleData();
    server.put('pharmacy_products', '99', Map.of(sample.pub['99']!));
    final expired = {'id': 99, 'qty': 2, 'expiryDates': ['2026-03']};
    server.put('pharmacy_stock', '99', Map.of(expired));
    server.put('pharmacy_cost', '99', Map.of(sample.cost['99']!));
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12), stockOver: {'99': expired});
    await tester.runAsync(() => state.outbox.setSelling(true));
    Json stock() => server.col('pharmacy_stock')['99']!;
    List<Json> events() => [for (final e in server.col('pharmacy_ledger').values) if (e['kind'] == 'exp') e];
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tester.ensureVisible(find.byKey(const Key('hb-card-exp')));
    await tap(tester, find.byKey(const Key('hb-card-exp')));
    await longSettle(tester);
    expect(find.text('لا توجد مواد منتهية مسجّلة في هذه الفترة.'), findsOneWidget);
    await tap(tester, find.byKey(const Key('ex-new')));
    await longSettle(tester);
    expect(find.text('تسجيل مادة منتهية / تالفة'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('lgx-search')), 'Augmentin');
    await settle(tester);
    await tap(tester, find.byKey(const Key('lgx-found-99')));
    await settle(tester);
    // its expired batch: the whole count and its date
    expect(find.text('March 2026'), findsOneWidget);
    expect(find.text('المبلغ: 9,000 د.ع'), findsOneWidget);
    await tap(tester, find.byKey(const Key('lgx-save')));
    await waitFor(tester, () => events().isNotEmpty);
    await longSettle(tester);
    final ev = events().single;
    expect([ev['reason'], ev['amount'], ev['stockApplied'], (ev['items'] as List).single['expiry']], ['منتهي الصلاحية', 9000, true, '2026-03']);
    expect(stock()['qty'], 0);
    expect(stock()['expiryDates'], isEmpty);
    // edited: another reason, the stock left
    await tap(tester, find.byKey(Key('ex-edit-${ev['id']}')));
    await longSettle(tester);
    expect(find.text('تعديل سجل منتهي / تالف'), findsOneWidget);
    await tap(tester, find.byKey(const Key('lgx-reason')));
    await tap(tester, find.byKey(const Key('lgx-reason-تالف')));
    await tap(tester, find.byKey(const Key('lgx-save')));
    await waitFor(tester, () => events().single['reason'] == 'تالف');
    await longSettle(tester);
    expect([events().single['stockApplied'], events().single['createdTs']], [true, ev['createdTs']]);
    expect(stock()['qty'], 0);
    // deleted: the two back with their date
    await tap(tester, find.byKey(Key('ex-card-${ev['id']}')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('ex-do-delete')));
    await settle(tester);
    await tap(tester, find.byKey(const Key('ask-ok')));
    await waitFor(tester, () => events().single['del'] == true);
    await longSettle(tester);
    expect(stock()['qty'], 2);
    expect(stock()['expiryDates'], ['2026-03']);
    expect(tester.takeException(), isNull);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«الحسابات الختامية»: a stocktake at cost from a saved list, or the estimate', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    final d = sampleData();
    for (final e in d.pub.entries) {
      server.put('pharmacy_products', e.key, Map.of(e.value));
      server.put('pharmacy_stock', e.key, Map.of(d.stock[e.key]!));
    }
    server.put('pharmacy_counts', 'c1', {'id': 'c1', 'name': 'جرد نهاية 2026', 'date': '2026-12-31', 'rows': [{'pid': 99, 'unit': 'pack', 'cnt': '10', 'price': 5000}], '_su': 1});
    final state = await open(tester, owner, own: own, server: server, writer: FakeWriter(server), now: () => DateTime(2027, 1, 1, 12));
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tester.ensureVisible(find.byKey(const Key('hb-card-final')));
    await tap(tester, find.byKey(const Key('hb-card-final')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('fa-settings')));
    await settle(tester);
    await tap(tester, find.byKey(const Key('fa-year')));
    await tap(tester, find.text('2026').last);
    await longSettle(tester);
    // the list dated at the year's end is taken by itself
    expect(find.text('قائمة جرد'), findsOneWidget);
    expect(find.textContaining('جرد نهاية 2026'), findsWidgets);
    expect(find.text('نسبة الربح'), findsOneWidget, reason: '2025 is an estimate');
    await shot(tester, 'final_counts');
    await tester.ensureVisible(find.byKey(const Key('fa-method-2026')));
    await tap(tester, find.byKey(const Key('fa-method-2026')));
    await settle(tester);
    await shot(tester, 'final_counts_choices');
    await tap(tester, find.text('تقديرية').last);
    await longSettle(tester);
    expect(find.textContaining('فعلية:'), findsNothing);
    expect(find.byKey(const Key('fa-pct-2026')), findsOneWidget);
    await close(tester, state);
    await tester.runAsync(() => own!.close());
  });

  testWidgets('«الملخص المالي»: the year from the lists and receipts, its settings saved whole, its tables shown or hidden on this phone', (tester) async {
    final own = await tester.runAsync(() => tempDb(noIsolate: true));
    final server = FakeRemote();
    seedPurchases(server);
    server.put('pharmacy_ledger', 'lg1766000000001', {'id': 'lg1766000000001', 'kind': 'recv', 'amount': 50000, 'date': '2026-12-03', 'no': '', 'note': '', 'createdTs': '2026-12-03T08:00:00.000Z', 'upd': '2026-12-03T08:00:00.000Z', '_su': 3100000});
    final writer = FakeWriter(server);
    final state = await open(tester, owner, own: own, server: server, writer: writer, now: () => DateTime(2026, 12, 26, 12));
    await tester.runAsync(() => state.outbox.setSelling(true));
    Json? fin() => server.col('pharmacy_ledger')['finset'];
    await tap(tester, find.byKey(const Key('tile-purch')));
    await longSettle(tester);
    await tap(tester, find.byKey(const Key('pu-tab-hub')));
    await longSettle(tester);
    await tester.ensureVisible(find.byKey(const Key('hb-card-sum')));
    await tap(tester, find.byKey(const Key('hb-card-sum')));
    await longSettle(tester);
    expect(find.text('جداول الملخص المالي'), findsNWidgets(2));
    expect(find.text('12/2026'), findsOneWidget);
    expect(find.text('50,000'), findsWidgets, reason: 'the receipt in its month and the total');
    expect(find.byKey(const Key('sm-verdict')), findsOneWidget);
    // the settings: a switch, then the margin and the stocktake, each kept with the others
    await tap(tester, find.byKey(const Key('reg-opts-head')));
    await settle(tester);
    expect(fin(), isNull);
    await tester.ensureVisible(find.byKey(const Key('sm-incDisc')));
    await tap(tester, find.byKey(const Key('sm-incDisc')));
    await longSettle(tester);
    expect(fin()!['byYear'], {'2026': {'incDisc': true}});
    expect(fin()!['margin'], 30);
    await tester.ensureVisible(find.byKey(const Key('sm-margin')));
    await tester.tap(find.byKey(const Key('sm-margin')));
    await tester.enterText(find.byKey(const Key('sm-margin')), '25');
    FocusManager.instance.primaryFocus?.unfocus();
    await longSettle(tester);
    expect(fin()!['margin'], 30, reason: 'the margin is the year\'s own now');
    expect(fin()!['byYear'], {'2026': {'incDisc': true, 'margin': 25}});
    await tester.tap(find.byKey(const Key('sm-close')));
    await tester.enterText(find.byKey(const Key('sm-close')), '١٠٠٠');
    FocusManager.instance.primaryFocus?.unfocus();
    await longSettle(tester);
    expect(fin()!['byYear'], {'2026': {'incDisc': true, 'margin': 25, 'closing': 1000}}, reason: 'Arabic digits read as the keyboard gives them');
    expect(find.text('1000'), findsOneWidget, reason: 'the box shows what is kept');
    expect(find.text('− مبلغ الجرد الأخير ÷ (1 + 25%) = بالكلفة'), findsOneWidget);
    expect(find.text('800'), findsOneWidget, reason: '1000 ÷ 1.25');
    // what the sheet shows stays on this phone
    final calls = writer.calls;
    await tester.ensureVisible(find.byKey(const Key('sm-v-res')));
    await tap(tester, find.byKey(const Key('sm-v-res')));
    await settle(tester);
    expect(find.byKey(const Key('sm-res')), findsNothing);
    expect(find.byKey(const Key('sm-verdict')), findsNothing);
    expect(writer.calls, calls);
    await tester.runAsync(() async => expect(jsonDecode((await own!.getDevice('diwanSumView'))!), {'res': false}));
    // another year from the list: the margin it goes by, its stocktake kept from the stock now
    await tester.ensureVisible(find.byKey(const Key('sm-year')));
    await tap(tester, find.byKey(const Key('sm-year')));
    await tap(tester, find.byKey(const Key('sm-year-2025')));
    await settle(tester);
    expect(find.text('إعدادات حساب الربح لسنة 2025'), findsOneWidget);
    expect(find.text('هامش الربح هو القيمة الافتراضية أو الهامش المحفوظ سابقاً. عدّله ليُحفظ لهذه السنة وحدها.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('sm-commit')));
    await tap(tester, find.byKey(const Key('sm-commit')));
    await settle(tester);
    expect(find.text('اعتماد الجرد الأخير لسنة 2025'), findsOneWidget);
    await tap(tester, find.text('اعتماد'));
    await longSettle(tester);
    final kept = (fin()!['byYear'] as Map)['2025'] as Map;
    expect(kept['closing'], isA<int>());
    expect(kept['closing'] as int, greaterThan(0));
    expect(find.byKey(const Key('sm-commit')), findsNothing);
    expect((fin()!['byYear'] as Map)['2026'], {'incDisc': true, 'margin': 25, 'closing': 1000}, reason: 'the other year as it was');
  });
}

/// Pictures kept on this phone only: nothing is downloaded in a test.
class _PhoneImages extends ImageStore {
  _PhoneImages() : super(Directory.systemTemp);
  final kept = <String, Uint8List>{};
  @override
  Future<void> put(String img, Uint8List bytes) async => kept[img] = bytes;
  @override
  Future<Uint8List?> load(String img) async => kept[img];
}
