// RTL home and item card, owner against staff, with a large system font forced.
// Also saves screenshots (real fonts) to build/screenshots for comparison.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/calc.dart';
import 'package:diwan_next/ui/screens/item_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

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

  Future<TestState> open(WidgetTester tester, Role? role) async {
    tester.view.physicalSize = const Size(824, 1830);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final state = TestState(db);
    final d = sampleData();
    if (role == null) {
      state.booting = false;
    } else {
      state.seed(role, pub: d.pub, stock: d.stock, cost: role.owner ? d.cost : const {});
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
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-pos'))).onTap, isNull);
    expect(tester.widget<GestureDetector>(find.byKey(const Key('tile-bill'))).onTap, isNull);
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
    expect(find.byKey(const Key('quickQty')), findsWidgets);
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
    expect(find.text('2 عبوة + 3 حبة'), findsOneWidget);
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
    expect(find.textContaining('آخر وارد'), findsNothing);
    expect(tester.takeException(), isNull);
    await shot(tester, 'staff_sheet');
    await close(tester, state);
  });

  testWidgets('staff without stock editing gets no admin box', (tester) async {
    final state = await open(tester, seller);
    await openStock(tester);
    expect(find.byKey(const Key('quickQty')), findsNothing);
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
}
