// Renders the sale screen in the states of parity/states.js at the web's sizes,
// with the app's real fonts, into build/parity/flutter: a picture and the boxes
// of the main controls. parity/diff.py compares them with the web's.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:diwan_next/core/discount.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/sale.dart';
import 'package:diwan_next/ui/screens/sale_camera.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/web/header.dart';
import 'package:diwan_next/ui/web/overlays.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  final fx = jsonDecode(File('parity/fixtures.json').readAsStringSync()) as Map<String, dynamic>;
  setUpAll(loadAppFonts);
  final shotKey = GlobalKey();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Map<String, Json> byId(Object list) => {for (final e in list is Map ? list.values : list as List) '${(e as Map)['id']}': e.cast<String, dynamic>()};

  for (final size in (fx['sizes'] as List).cast<Map>()) {
    for (final st in (fx['states'] as List).cast<Map>().where((s) => s['specOnly'] != true)) {
      final name = '${size['id']}_${st['name']}';
      testWidgets('parity $name', (tester) async {
        debugDisableShadows = false;
        ScannerScreen.camera = false;
        final dpr = numberOf(size['dpr']).toDouble();
        // the web run used whole css px
        tester.view.physicalSize = Size((numberOf(size['width']).round() * dpr).roundToDouble(), ((numberOf(size['height']) - numberOf(st['kb'] ?? 0)).round() * dpr).roundToDouble());
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.reset);
        final who = (st['who'] ?? fx['OWNER']) as Map;
        final role = who['role'] == 'owner'
            ? Role.owner(ownerUid)
            : Role(uid: 'u1', name: str(who['name']), perms: (who['perms'] as Map).cast<String, bool>());
        final db = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
        await tester.runAsync(() => db.setDevice('dev_tag', 'ABC'));
        // what is issued reaches the server at once, as in the web run: no
        // «waiting to be sent» bar over the issued view
        final server = FakeRemote();
        for (final (c, docs) in [('pharmacy_products', fx['products']), ('pharmacy_stock', fx['stock'])]) {
          for (final e in byId(docs).entries) {
            server.put(c, e.key, Map.of(e.value));
          }
        }
        final state = TestState(db, server: server, writer: FakeWriter(server));
        state.seed(role, pub: byId(fx['products']), stock: byId(fx['stock']), cost: role.owner ? byId(fx['cost']) : const {});
        state.engine.offline = st['offline'] == true;
        if (st['dot'] == 'err') state.engine.errors.add('pharmacy_products');
        state.engine.loading = st['dot'] == 'busy';
        SaleScreen.alertsForTest = (st['alerts'] ?? 0) as int;
        await tester.pumpWidget(RepaintBoundary(key: shotKey, child: DiwanApp(state)));
        await tester.runAsync(() => state.outbox.setSelling(true));
        await settle(tester);
        Navigator.of(tester.element(find.byKey(const Key('tile-pos')))).push(MaterialPageRoute<void>(builder: (_) => const SaleScreen()));
        await settle(tester);

        final products = byId(fx['products']);
        Future<void> tap(Finder f) async {
          await tester.tap(f);
          await settle(tester);
        }

        Finder line(Object id) => find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('line-$id-'));
        final search = find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField));
        for (final step in (st['steps'] as List).cast<List>()) {
          final a = step.length > 1 ? step[1] : null, b = step.length > 2 ? step[2] : null;
          // notices of the step before are gone, as in the web run
          webToastClear();
          switch (step[0] as String) {
            case 'add':
              await tester.enterText(search, str(products['$a']!['name']));
              await settle(tester);
              await tap(find.byKey(Key('result-$a')));
            case 'unit':
              await tap(find.descendant(of: line(a!), matching: find.text(b == 'part' ? str(products['$a']!['subType']) : 'علبة')));
            case 'qty':
              await tester.enterText(find.descendant(of: find.byKey(Key('qty-$a')), matching: find.byType(TextField)), '$b');
              await tester.testTextInput.receiveAction(TextInputAction.done);
              await settle(tester);
            case 'held':
              await tap(find.byKey(const Key('hold-bar')));
            case 'hold':
              await tap(find.byKey(const Key('hold-bar')));
              await tap(find.text('تعليق الفاتورة').last);
            case 'type':
              await tester.enterText(search, str(a));
              await settle(tester);
            case 'autocam':
              await tap(find.bySemanticsLabel('فتح الكاميرا تلقائياً'));
            case 'pill':
              await tap(find.text(a == 'disc' ? 'خصم' : (a == 'cr' ? 'بيع آجل' : 'حاسبة الباقي')).last);
            case 'chip':
              await tap(find.text('$a٪'));
            case 'crzero':
              await tap(find.byKey(const Key('credit-zero')));
            case 'note':
              await tap(find.bySemanticsLabel(money(a as int)));
            case 'round':
              await tap(find.text('تسوية السعر'));
            case 'del':
              await tap(find.bySemanticsLabel('حذف المادة').first);
            case 'cancel':
              await tap(find.byKey(const Key('cancel-sale')));
            case 'issue':
              if (st['name'] == 'empty_issue_toast') {
                await tester.tap(find.byKey(const Key('issue')));
                await tester.pump(const Duration(milliseconds: 450));
              } else {
                await tap(find.byKey(const Key('issue')));
              }
            case 'issueprint':
              await tap(find.byKey(const Key('issue-print')));
            case 'done':
              await tap(find.byKey(const Key('issue')));
              await settle(tester);
            case 'drop':
              await tap(find.bySemanticsLabel('حذف الفاتورة المعلّقة').first);
            case 'menu':
              await tap(find.bySemanticsLabel('القائمة'));
            case 'native':
              break;
            case 'skip':
              await tap(find.byKey(const Key('info-skip')));
            case 'enter':
              await tester.testTextInput.receiveAction(TextInputAction.search);
              await settle(tester);
            case 'batch':
              await tap(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('batch-')).first);
            case 'peek':
              await tap(find.bySemanticsLabel('معاينة الفاتورة'));
              for (var i = 0; i < 40 && find.byType(RawImage).evaluate().isEmpty; i++) {
                await settle(tester);
              }
            case 'edit':
              final bill = state.cart.bill;
              final inv = <String, dynamic>{
                'id': 'e1', 'no': 'INV-1ABC-0001', 'issued': true, 'date': '2026-12-26', 'byUid': ownerUid,
                'items': [for (final it in bill.items) it.toJson()],
                'discount': '', 'total': bill.total, 'deducted': false, 'deductedLines': [],
              };
              state.cart.clear();
              final nav = Navigator.of(tester.element(find.byType(SaleScreen)));
              nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => SaleScreen(editing: inv)));
              await settle(tester);
              await settle(tester);
            case 'scan':
              await tap(find.bySemanticsLabel('مسح باركود'));
            case 'read':
              await tester.runAsync(() => tester.state<SaleCameraState>(find.byType(SaleCamera)).detected(str(a)));
              await settle(tester);
            case 'readunknown':
              // the two readings that make an unknown code believed
              final camera = tester.state<SaleCameraState>(find.byType(SaleCamera));
              for (var i = 0; i < 2; i++) {
                await tester.runAsync(() async {
                  await camera.detected(str(a));
                  await Future<void>.delayed(const Duration(milliseconds: 500));
                  await camera.detected(str(a));
                });
                await settle(tester);
              }
            case 'stock':
              await tap(find.byKey(Key('stock-${(st['steps'] as List).first[1]}')));
            case 'countmode':
              state.engine.setupMode = true;
              state.scan = scanCfg({'posCount': true});
            case 'miss':
              await tap(find.byKey(const Key('miss-link')));
            case 'fold':
              await tester.ensureVisible(find.byKey(const Key('edit-fold')));
              await tap(find.byKey(const Key('edit-fold')));
            default:
              fail('unknown step ${step[0]}');
          }
        }
        FocusManager.instance.primaryFocus?.unfocus();
        if (st['keepToast'] != true) {
          webToastClear();
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));
        } else {
          // a notice lives a second and a half: no more waiting
          await tester.pump();
        }

        // where the main controls are, in logical px
        final boxes = <String, List<double>>{};
        void box(String label, Finder f) {
          if (f.evaluate().isEmpty) return;
          final r = tester.getRect(f.first);
          boxes[label] = [r.left, r.top, r.width, r.height].map((v) => (v * 100).round() / 100).toList();
        }

        // the glyphs of a text, as the web reports them
        void ink(String label, Finder f) {
          if (f.evaluate().isEmpty) return;
          final text = find.descendant(of: f.first, matching: find.byType(RichText), matchRoot: true);
          if (text.evaluate().isEmpty) return;
          final p = tester.renderObject<RenderParagraph>(text.first);
          final runs = p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: p.text.toPlainText().length));
          if (runs.isEmpty) return;
          var r = runs.first.toRect();
          for (final b in runs.skip(1)) {
            r = r.expandToInclude(b.toRect());
          }
          r = r.shift(p.localToGlobal(Offset.zero));
          boxes['$label text'] = [r.left, r.top, r.width, r.height].map((v) => (v * 100).round() / 100).toList();
        }

        ink('brand-name', find.text('صيدلية الديوان'));
        ink('title', find.text(st['name'].toString().startsWith('edit') ? ' تعديل الفاتورة' : ' شاشة البيع'));
        ink('invoice-no', find.descendant(of: find.byType(WebHeader), matching: find.textContaining(RegExp(r'^INV-'))));
        box('cam-head', find.byKey(const Key('cam-head')));
        box('cam-video', find.byKey(const Key('cam-video')));
        box('cam-bar', find.byKey(const Key('cam-bar')));
        box('cam-code', find.byKey(const Key('cam-code')));
        box('cam-search', find.byKey(const Key('cam-search')));
        box('cam-photo', find.byKey(const Key('cam-photo')));
        box('cam-close', find.byKey(const Key('cam-close')));
        box('card-packs', find.byKey(const Key('card-packs')));
        box('card-price', find.byKey(const Key('card-price')));
        box('card-save', find.byKey(const Key('card-save')));
        box('card-cancel', find.byKey(const Key('card-cancel')));
        box('card-add', find.byKey(const Key('card-add')));
        box('miss-item', find.byKey(const Key('miss-item')));
        box('miss-qty', find.byKey(const Key('miss-qty')));
        box('miss-date', find.byKey(const Key('miss-date')));
        box('miss-phone', find.byKey(const Key('miss-phone')));
        box('miss-save', find.byKey(const Key('miss-save')));
        box('miss-cancel', find.byKey(const Key('miss-cancel')));
        box('count', find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('count-')));
        box('logo', find.byWidgetPredicate((w) => w is Image && w.image is AssetImage && (w.image as AssetImage).assetName.endsWith('logo.jpg')));
        box('sync-dot', find.byKey(const Key('syncDot')));
        box('brand-name', find.text('صيدلية الديوان'));
        box('bell', find.byWidgetPredicate((w) => w is WebHeaderButton && w.label == 'التنبيهات'));
        box('more', find.bySemanticsLabel('القائمة'));
        box('title', find.text(st['name'].toString().startsWith('edit') ? ' تعديل الفاتورة' : ' شاشة البيع'));
        box('invoice-no', find.descendant(of: find.byType(WebHeader), matching: find.textContaining(RegExp(r'^INV-'))));
        box('close', find.bySemanticsLabel('إغلاق'));
        box('hold-bar', find.byKey(const Key('hold-bar')));
        box('search', find.descendant(of: find.byKey(const Key('sale-search')), matching: find.byType(TextField)));
        box('eye', find.bySemanticsLabel('معاينة الفاتورة'));
        box('auto-cam', find.bySemanticsLabel('فتح الكاميرا تلقائياً'));
        box('camera', find.bySemanticsLabel('مسح باركود'));
        box('card', find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('line-')));
        box('delete', find.bySemanticsLabel('حذف المادة'));
        box('batch', find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('batch-')));
        box('plus', find.bySemanticsLabel('زيادة'));
        box('minus', find.bySemanticsLabel('إنقاص'));
        box('total', find.byKey(const Key('total')));
        box('section', find.byKey(const Key('section')));
        // the issued view's big buttons carry the web's same classes
        final done = st['name'] == 'done';
        box('issue', find.byKey(Key(done ? 'done-print' : st['name'].toString().startsWith('edit') ? 'save-edit' : 'issue')));
        box('issue-print', find.byKey(Key(done ? 'done-new' : st['name'].toString().startsWith('edit') ? 'save-print' : 'issue-print')));
        box('cancel', find.byKey(Key(st['name'].toString().startsWith('edit') ? 'cancel-invoice-edit' : 'cancel-sale')));

        await tester.runAsync(() async {
          final boundary = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage(pixelRatio: dpr);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          File('build/parity/flutter/$name.png')
            ..createSync(recursive: true)
            ..writeAsBytesSync(bytes!.buffer.asUint8List());
          File('build/parity/flutter/$name.json').writeAsStringSync(jsonEncode(boxes));
          image.dispose();
        });

        webToastClear();
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
        state.dispose();
        await tester.pump(const Duration(seconds: 1));
        SaleScreen.alertsForTest = null;
        ScannerScreen.camera = true;
        debugDisableShadows = true;
      });
    }
  }
}
