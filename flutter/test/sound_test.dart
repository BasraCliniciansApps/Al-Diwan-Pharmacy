// The sounds of the sales screen, one test per scenario of the web (pos.js
// posBeep and who calls it): which sound, and where there is none.
// What the phone's speaker and motor do with it is not tested here.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/beep.dart';
import 'package:diwan_next/ui/screens/sale.dart';
import 'package:diwan_next/ui/screens/sale_camera.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/web/overlays.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

typedef Data = void Function(Map<String, Map<String, dynamic>> pub, Map<String, Map<String, dynamic>> stock);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadAppFonts);

  final heard = <String>[];
  final buzzed = <List<int>>[];
  final haptics = <Object?>[];
  const channel = MethodChannel('diwan/beep');

  setUp(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final a = call.arguments as Map;
      heard.add(a['sound'] as String);
      buzzed.add(List<int>.from(a['vibrate'] as List));
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    });
  });
  tearDown(() {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
  });

  /// What follows is a new action, long after the last sound.
  void fresh() {
    beepReset();
    heard.clear();
    buzzed.clear();
    haptics.clear();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
    await settle(tester);
  }

  Future<TestState> open(WidgetTester tester, {Data? data, Role? role}) async {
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
    fresh();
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
  Finder inside(String key) => find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText));

  /// The sounds of choosing one search result.
  Future<void> add(WidgetTester tester, int id, String name) async {
    webToastClear();
    await tester.enterText(search, name);
    await settle(tester);
    fresh();
    await tap(tester, find.byKey(Key('result-$id')));
  }

  Future<void> enter(WidgetTester tester, String text) async {
    webToastClear();
    await tester.enterText(search, text);
    await settle(tester);
    fresh();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
  }

  Future<void> qty(WidgetTester tester, int id, int n) async {
    webToastClear();
    await tester.enterText(inside('qty-$id'), '$n');
    fresh();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, Finder f) async {
    webToastClear();
    await tester.ensureVisible(f);
    await settle(tester);
    fresh();
    await tap(tester, f);
  }

  Future<void> read(WidgetTester tester, String code) async {
    await tester.runAsync(() => tester.state<SaleCameraState>(find.byType(SaleCamera)).detected(code));
    await settle(tester);
  }

  void counted(Map<String, Map<String, dynamic>> pub, Map<String, Map<String, dynamic>> stock) {
    // 99: two on the shelf; 97: four
    stock['99']!['counted'] = true;
    stock['97']!['counted'] = true;
  }

  void expiredOnly(Map<String, Map<String, dynamic>> pub, Map<String, Map<String, dynamic>> stock) => stock['99']!.addAll({
        'qty': 2,
        'bt': {
          '2020_01': {'q': 2, 'l': 0}
        },
        'expiryDates': ['2020-01'],
      });

  void expiredBeside(Map<String, Map<String, dynamic>> pub, Map<String, Map<String, dynamic>> stock) => stock['99']!.addAll({
        'qty': 9,
        'counted': true,
        'bt': {
          '2020_01': {'q': 1, 'l': 0},
          '2029_03': {'q': 8, 'l': 0}
        },
        'expiryDates': ['2020-01', '2029-03'],
      });

  testWidgets('added from the results, or by a registered barcode typed or sent by a hardware scanner: ok', (tester) async {
    final state = await open(tester);
    await add(tester, 99, 'augmentin');
    expect(heard, ['ok']);
    expect(buzzed, [
      [30]
    ]);
    expect(haptics, isEmpty);
    await enter(tester, '6291041500213');
    expect(heard, ['ok']);
    await close(tester, state);
  });

  testWidgets('an unknown barcode typed or sent by a hardware scanner: unknown; a name not found: nothing', (tester) async {
    final state = await open(tester);
    await enter(tester, 'zzzzzz');
    expect(heard, isEmpty);
    await enter(tester, '999999999');
    expect(heard, ['unknown']);
    expect(buzzed, [
      [80, 50, 80]
    ]);
    expect(haptics, isEmpty);
    await close(tester, state);
  });

  testWidgets('camera: ok when added, unknown once after the second reading, nothing for «إضافة»', (tester) async {
    final state = await open(tester);
    await tap(tester, find.bySemanticsLabel('مسح باركود'));
    fresh();
    await read(tester, '6291041500213');
    expect(heard, ['ok']);
    expect(buzzed, [
      [30]
    ]);
    expect(haptics, isEmpty, reason: 'the web adds no vibration of the camera itself');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
    fresh();
    // no check digit: two readings to accept it, two more to believe it unknown
    final camera = tester.state<SaleCameraState>(find.byType(SaleCamera));
    await tester.runAsync(() async {
      await camera.detected('999999999');
      await camera.detected('999999999');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await camera.detected('999999999');
      await camera.detected('999999999');
    });
    await settle(tester);
    expect(heard, ['unknown']);
    fresh();
    await tap(tester, find.byKey(const Key('cam-add')));
    expect(find.text('صنف جديد'), findsOneWidget);
    expect(heard, isEmpty);
    await close(tester, state);
  });

  testWidgets('camera: an unknown code typed by hand is silent, as on the web', (tester) async {
    final state = await open(tester);
    await tap(tester, find.bySemanticsLabel('مسح باركود'));
    await tester.enterText(find.byKey(const Key('cam-code')), '999999999');
    fresh();
    await tap(tester, find.byKey(const Key('cam-search')));
    expect(find.text('باركود غير مسجّل'), findsOneWidget);
    expect(heard, isEmpty);
    await close(tester, state);
  });

  testWidgets('everything on the shelf expired: block', (tester) async {
    final state = await open(tester, data: expiredOnly);
    await add(tester, 99, 'augmentin');
    expect(find.text('موافق، انتبهت'), findsOneWidget);
    expect(heard, ['block']);
    expect(buzzed, [
      [50, 40, 50, 40, 50]
    ]);
    await close(tester, state);
  });

  testWidgets('added while an expired batch is still on the shelf: block, and the plain sound gives way', (tester) async {
    final state = await open(tester, data: expiredBeside);
    await add(tester, 99, 'augmentin');
    expect(find.text('موافق، انتبهت'), findsOneWidget);
    expect(heard, ['block']);
    await close(tester, state);
  });

  testWidgets('counted stock: plenty left is the plain sound, few is low, none is block', (tester) async {
    final state = await open(tester, data: counted);
    await add(tester, 97, 'brufen'); // three of four left
    expect(heard, ['ok']);
    await add(tester, 97, 'brufen'); // two left
    expect(heard, ['low']);
    expect(buzzed, [
      [40, 70, 40]
    ]);
    await add(tester, 99, 'augmentin'); // one of two left
    expect(heard, ['low']);
    await add(tester, 99, 'augmentin'); // none left
    expect(heard, ['block']);
    await close(tester, state);
  });

  testWidgets('more than the shelf: block for a counted item, ok for one not counted', (tester) async {
    var state = await open(tester, data: counted);
    await add(tester, 99, 'augmentin');
    await qty(tester, 99, 5);
    expect(heard, ['block']);
    await close(tester, state);
    state = await open(tester);
    await add(tester, 99, 'augmentin');
    await qty(tester, 99, 5);
    expect(heard, ['ok']);
    await close(tester, state);
  });

  testWidgets('quantity, pack and part, data of an item not counted and not expired: nothing', (tester) async {
    final state = await open(tester);
    await add(tester, 100, 'panadol');
    await press(tester, find.bySemanticsLabel('زيادة'));
    expect(heard, isEmpty);
    await press(tester, find.bySemanticsLabel('إنقاص'));
    expect(heard, isEmpty);
    await qty(tester, 100, 2);
    expect(heard, isEmpty);
    await qty(tester, 100, 1);
    expect(heard, isEmpty);
    await press(tester, find.descendant(of: find.byKey(const Key('line-100-pack')), matching: find.text('حبة')));
    expect(state.cart.bill.items.single.unit, 'part');
    expect(heard, isEmpty);
    await close(tester, state);
  });

  testWidgets('the arrows that move a line to another batch: ok', (tester) async {
    final state = await open(tester);
    await add(tester, 100, 'panadol');
    await press(tester, find.bySemanticsLabel('الدفعة التالية'));
    expect(state.cart.bill.items.single.exp, '2029-03');
    expect(heard, ['ok']);
    await close(tester, state);
  });

  testWidgets('batch window: block at the end of the shelf, and its save sounds what is left', (tester) async {
    final state = await open(tester, data: counted);
    await add(tester, 99, 'augmentin');
    await press(tester, find.byKey(const Key('batch-99-0')));
    expect(heard, isEmpty);
    await press(tester, find.byKey(const Key('batch-plus')));
    expect(heard, isEmpty);
    await press(tester, find.byKey(const Key('batch-plus')));
    expect(heard, ['block']);
    await press(tester, find.byKey(const Key('batch-save')));
    expect(heard, ['block'], reason: 'none left after this bill');
    await close(tester, state);
  });

  testWidgets('batch window: saving an item not counted is silent; so is an item with no price', (tester) async {
    final state = await open(tester, data: (pub, stock) => pub['97']!['price'] = 0);
    await add(tester, 99, 'augmentin');
    await press(tester, find.byKey(const Key('batch-99-0')));
    await press(tester, find.byKey(const Key('batch-save')));
    expect(heard, isEmpty);
    await add(tester, 97, 'brufen');
    expect(find.byKey(const Key('batch-save')), findsOneWidget);
    expect(heard, isEmpty);
    await press(tester, find.byKey(const Key('batch-save')));
    expect(find.text('أدخل سعر المادة أولاً'), findsOneWidget);
    expect(heard, isEmpty);
    await tester.enterText(find.byKey(const Key('batch-price')), '3500');
    await press(tester, find.byKey(const Key('batch-save')));
    expect(state.cart.bill.items.length, 2);
    expect(heard, isEmpty);
    await close(tester, state);
  });

  testWidgets('a companion brings its own sound, and the plain one gives way', (tester) async {
    final state = await open(tester, data: (pub, stock) {
      pub['99']!['links'] = [
        {'pid': 97, 'qty': 4}
      ];
      stock['97']!['counted'] = true;
    });
    await add(tester, 99, 'augmentin');
    expect(state.cart.bill.items.length, 2);
    expect(heard, ['block']);
    await close(tester, state);
  });

  testWidgets('issue, its refusals and a saved edit are silent', (tester) async {
    final state = await open(tester, data: counted);
    await add(tester, 97, 'brufen');
    // over the shelf, asked with the guard off, refused at issue with it on
    await tester.runAsync(() => state.setGuard(on: false));
    await settle(tester);
    await qty(tester, 97, 9);
    await tester.runAsync(() => state.setGuard(on: true));
    await settle(tester);
    await press(tester, find.byKey(const Key('issue')));
    expect(find.text('لا يمكن البيع فوق المتوفر'), findsOneWidget);
    expect(heard, isEmpty);
    await tap(tester, find.text('حسناً'));
    await qty(tester, 97, 1);
    // an expired batch on a line
    final was = state.cart.bill.items.single.exp;
    state.cart.bill.items.single.exp = '2020-01';
    await press(tester, find.byKey(const Key('issue')));
    expect(find.text('دفعة منتهية الصلاحية'), findsOneWidget);
    expect(heard, isEmpty);
    await tap(tester, find.text('حسناً'));
    state.cart.bill.items.single.exp = was;
    await press(tester, find.byKey(const Key('issue')));
    for (var i = 0; i < 40 && state.outbox.ops.isEmpty; i++) {
      await settle(tester);
    }
    expect(state.outbox.ops, hasLength(1));
    expect(heard, isEmpty);
    expect(haptics, isEmpty);
    final invoice = Map<String, dynamic>.of(state.outbox.ops.single.invoice);
    Navigator.of(tester.element(find.byType(SaleScreen))).push(MaterialPageRoute<void>(builder: (_) => SaleScreen(editing: invoice)));
    await settle(tester);
    fresh();
    await tap(tester, find.byKey(const Key('save-edit')).last);
    for (var i = 0; i < 10; i++) {
      await settle(tester);
    }
    expect(heard, isEmpty);
    await close(tester, state);
  });

  testWidgets('a discount over the limit is refused without a sound', (tester) async {
    final state = await open(tester, role: const Role(uid: 'u1', name: 'بائع', perms: {'sell': true, 'stockView': true}));
    await add(tester, 99, 'augmentin');
    await press(tester, find.text('خصم').last);
    await tester.enterText(inside('discount'), '5000');
    await settle(tester);
    await press(tester, find.byKey(const Key('issue')));
    expect(find.textContaining(RegExp('الخصم يتجاوز الحد المسموح|لا يُسمح بخصم')), findsOneWidget);
    expect(heard, isEmpty);
    await close(tester, state);
  });

  test('one sound for one action: an alert beats the plain one, nothing repeats at once', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    fresh();
    await beep(Beep.ok);
    await beep(Beep.ok);
    await beep(Beep.low);
    await beep(Beep.block);
    await beep(Beep.ok);
    expect(heard, ['ok', 'low']);
  });

  test('the bundled sounds are those of pos.js: rate, length and vibration', () {
    final info = jsonDecode(File('assets/sounds/sounds.json').readAsStringSync()) as Map<String, dynamic>;
    final sounds = info['sounds'] as Map<String, dynamic>;
    expect(sounds.keys.toSet(), {for (final b in Beep.values) b.name});
    for (final b in Beep.values) {
      final s = sounds[b.name] as Map<String, dynamic>;
      expect(s['vibrate'], beepVibration[b]);
      final wav = File('assets/sounds/${b.name}.wav').readAsBytesSync();
      final head = ByteData.sublistView(wav, 0, 44);
      expect([head.getUint16(22, Endian.little), head.getUint32(24, Endian.little), head.getUint16(34, Endian.little)], [1, 48000, 16]);
      final end = [for (final p in s['pulses'] as List) ((p as List)[1] as int) + (p[2] as int)].reduce((x, y) => x > y ? x : y);
      expect((wav.length - 44) ~/ 2, 48 * (end + 20));
    }
  });
}
