// Step B's audit of the screens besides the sale: each is opened in the states
// of parity/audit/states.js with the same synthetic data, photographed, and its
// texts, keys and spoken labels listed. Nothing here judges or fails the build:
// what cannot be reached is written to problems.txt. Run on its own:
//   flutter test audit/audit_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:diwan_next/ui/selling.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:diwan_next/ui/screens/inspector.dart';
import 'package:diwan_next/ui/screens/item_sheet.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/widgets/payments.dart' show UnsyncedScreen;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support.dart';

void main() {
  final fx = jsonDecode(File('parity/audit/data.json').readAsStringSync()) as Map<String, dynamic>;
  setUpAll(loadAppFonts);
  final shotKey = GlobalKey();
  final out = Directory('build/audit/flutter')..createSync(recursive: true);

  Future<void> settle(WidgetTester tester, [int rounds = 4]) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Map<String, Json> byId(Object list) => {for (final e in list is Map ? list.values : list as List) '${(e as Map)['id']}': e.cast<String, dynamic>()};

  Future<void> tap(WidgetTester tester, Finder f) async {
    if (f.evaluate().isEmpty) throw StateError('not found: $f');
    await tester.ensureVisible(f.first);
    await tester.pump();
    await tester.tap(f.first);
    await settle(tester, 8);
  }

  Future<void> key(WidgetTester tester, String k) => tap(tester, find.byKey(Key(k)));
  BuildContext ctx(WidgetTester tester) => tester.element(find.byType(Scaffold).first);
  Future<void> push(WidgetTester tester, Widget screen) async {
    unawaited(Navigator.of(ctx(tester)).push(MaterialPageRoute<void>(builder: (_) => screen)));
    await settle(tester, 8);
  }

  Future<void> type(WidgetTester tester, String k, String text) async {
    final box = find.byKey(Key(k));
    if (box.evaluate().isEmpty) throw StateError('not found: $k');
    await tester.ensureVisible(box.first);
    final field = find.descendant(of: box.first, matching: find.byType(EditableText));
    await tester.enterText(field.evaluate().isEmpty ? box.first : field.first, text);
    await settle(tester);
  }

  Future<void> down(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.drag(find.byType(Scrollable).hitTestable().last, const Offset(0, -2500), warnIfMissed: false);
      await settle(tester, 2);
    }
  }

  /// Back to the page's top: tapping in a test scrolls, the web's steps do not.
  Future<void> top(WidgetTester tester) async {
    for (final s in tester.stateList<ScrollableState>(find.byType(Scrollable))) {
      if (s.axisDirection == AxisDirection.down) s.position.jumpTo(0);
    }
    await settle(tester, 2);
  }

  Future<void> stock(WidgetTester t) => key(t, 'tile-stock');
  Future<void> sheet(WidgetTester t) async {
    await stock(t);
    unawaited(showItemSheet(ctx(t), '2'));
    await settle(t, 8);
  }

  Future<void> purchases(WidgetTester t) => key(t, 'tile-purch');
  Future<void> debts(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-suppliers');
  }
  Future<void> lists(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-lists');
  }

  late TestState current;
  late FakeWriter currentWriter;
  Future<void> bills(WidgetTester t) => key(t, 'tile-bill');
  Future<void> tab(WidgetTester t, String name) async {
    await bills(t);
    final f = find.byKey(Key('bill-tab-$name'));
    if (f.evaluate().isEmpty) throw StateError('not found: $f');
    await key(t, 'bill-tab-$name');
  }

  /// The receipt is drawn on real time.
  Future<void> drawn(WidgetTester t) async {
    for (var i = 0; i < 60 && find.byKey(const Key('page-0')).evaluate().isEmpty; i++) {
      await settle(t, 2);
    }
  }

  Future<void> invoice(WidgetTester t, [String id = 'e2']) async {
    await bills(t);
    await key(t, 'inv-$id');
    await drawn(t);
  }

  Future<void> customer(WidgetTester t) async {
    await key(t, 'tile-cus');
    await key(t, 'cu-زبون تجريبي');
  }

  final steps = <String, Future<void> Function(WidgetTester)>{
    'login': (t) async {},
    'home': (t) async {},
    'home_bottom': down,
    'home_seller': (t) async {},
    'stock': stock,
    'stock_search': (t) async {
      await stock(t);
      await type(t, 'search', 'sample');
    },
    'stock_sort': (t) async {
      await stock(t);
      await tap(t, find.bySemanticsLabel('ترتيب المواد'));
    },
    'item_owner': sheet,
    'item_owner_bottom': (t) async {
      await sheet(t);
      await down(t);
    },
    'item_seller': sheet,
    'inspector': (t) => key(t, 'tile-scan'),
    'inspector_item': (t) => push(t, const InspectorScreen('3')),
    'calc': (t) => key(t, 'tile-calc'),
    'scanner': (t) async {
      unawaited(scanProduct(ctx(t)));
      await settle(t, 8);
    },
    'settings': (t) => key(t, 'tile-gear'),
    'print_settings': (t) => tab(t, 'settings'),
    'issued': (t) => key(t, 'tile-bill'),
    'invoice': invoice,
    'edit_data': (t) async {
      await bills(t);
      await key(t, 'card-data-e2');
    },
    'bill_search': (t) async {
      await bills(t);
      await type(t, 'bill-search', 'retail');
    },
    'bill_none': (t) async {
      await bills(t);
      await type(t, 'bill-search', 'zzz');
    },
    'bill_bottom': (t) async {
      await bills(t);
      await down(t);
    },
    'bill_delete': (t) async {
      await bills(t);
      await down(t);
      await key(t, 'card-delete-e3');
    },
    // no such tab on the phone: the page as it opens (not gated)
    'bill_prev_empty': bills,
    'bill_cancelled': (t) async {
      await bills(t);
      await down(t);
      await key(t, 'card-view-e3');
      await drawn(t);
    },
    'bill_print_ask': (t) async {
      await invoice(t);
      await key(t, 'print');
    },
    'bill_sync_item': (t) async {
      // a sale the server refused, of the same items as the web's unsent one
      currentWriter.mode = Mode.deny;
      current.cart.add(1, 'pack', 2);
      current.cart.add(3, 'pack', 1);
      unawaited(current.issue(current.cart.bill).then((_) {}, onError: (_) {}));
      await settle(t, 8);
      // the phone shows it on the card's corner
      await bills(t);
    },
    'bill_debt': (t) => tab(t, 'debt'),
    'bill_pay': (t) async {
      await tab(t, 'debt');
      await key(t, 'debt-pay-e2');
    },
    'bill_reports': (t) async {
      await tab(t, 'reports');
      await key(t, 'range-month');
      await top(t);
    },
    'bill_reports_bottom': (t) async {
      await tab(t, 'reports');
      await key(t, 'range-month');
      await down(t);
    },
    'bill_reports_empty': (t) => tab(t, 'reports'),
    'bill_settings_open': (t) async {
      await tab(t, 'settings');
      for (final k in ['set-id', 'set-sig', 'set-cont', 'set-sale']) {
        await key(t, k);
      }
      await top(t);
    },
    'head_search': (t) async {
      await bills(t);
      await tap(t, find.bySemanticsLabel('بحث شامل'));
    },
    'head_search_results': (t) async {
      await bills(t);
      await tap(t, find.bySemanticsLabel('بحث شامل'));
      await type(t, 'global-q', 'sample');
    },
    'head_menu': (t) async {
      await bills(t);
      await tap(t, find.bySemanticsLabel('القائمة'));
    },
    'customers': (t) => key(t, 'tile-cus'),
    'customer': customer,
    'customer_pay': (t) async {
      await customer(t);
      await key(t, 'pay-customer');
    },
    'item_edit': (t) async {
      await sheet(t);
      await key(t, 'stock-edit');
    },
    'item_count': (t) async {
      await sheet(t);
      await key(t, 'stock-count');
    },
    // the app's own screen: the web has none like it
    'item_receive': (t) async {
      await sheet(t);
      await key(t, 'stock-receive');
    },
    'new_item': (t) async {
      await stock(t);
      await key(t, 'new-item');
    },
    'new_item_bottom': (t) async {
      await stock(t);
      await key(t, 'new-item');
      await down(t);
    },
    // the section opens on «وارد جديد»; the balances are «المستحقات»
    'pu_debt': debts,
    // «المذاخر» is not built yet: its tab says so
    'pu_suppliers': (t) async {
      await purchases(t);
      await key(t, 'pu-tab-sup');
    },
    'pu_lists': lists,
    'pu_list': (t) async {
      await lists(t);
      await key(t, 'list-pu000001');
    },
    'pu_supplier_pay': (t) async {
      await debts(t);
      await key(t, 'pay-supplier');
    },
    'pu_list_pay': (t) async {
      await lists(t);
      await key(t, 'list-pu000001');
      // below the fold at 360 wide, where a lazy list has not built it yet
      if (find.byKey(const Key('lp-list')).evaluate().isEmpty) await down(t);
      await key(t, 'lp-list');
    },
    'pu_new': (t) async {
      await lists(t);
      await key(t, 'pu-new');
    },
    'pu_new_line': (t) async {
      await lists(t);
      await key(t, 'pu-new');
      await type(t, 'pe-find', 'FiSH');
      await key(t, 'found-1');
    },
    'unsynced': (t) => push(t, const UnsyncedScreen()),
  };

  Map<String, List<String>> inventory() {
    List<String> unique(Iterable<String> all) => {for (final s in all) if (s.trim().isNotEmpty) s.replaceAll('\n', ' ⏎ ')}.toList();
    return {
      'texts': unique(find.byType(RichText).evaluate().map((e) => (e.widget as RichText).text.toPlainText())),
      'hints': unique(find.byType(TextField).evaluate().map((e) => (e.widget as TextField).decoration?.hintText ?? '')),
      'keys': unique(find.byWidgetPredicate((w) => w.key is ValueKey<String>).evaluate().map((e) => (e.widget.key! as ValueKey<String>).value)),
      'labels': unique(find.byType(Semantics).evaluate().map((e) => (e.widget as Semantics).properties.label ?? '')),
      'switches': [for (final _ in find.byType(Switch).evaluate()) 'Material switch'],
    };
  }

  Future<void> shot(WidgetTester tester, String name) => tester.runAsync(() async {
        final boundary = shotKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: tester.view.devicePixelRatio);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('${out.path}/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
        image.dispose();
      });

  /// Every box and every text on the surface, in logical px: parity/audit/gate.py
  /// looks for the web's controls and words among them.
  Map<String, Object> rects(WidgetTester tester) {
    List<double> r(Rect x) => [x.left, x.top, x.width, x.height].map((v) => (v * 100).round() / 100).toList();
    final boxes = <String>{};
    final texts = <List<Object>>[];
    for (final e in find.byWidgetPredicate((w) => true).evaluate()) {
      final o = e.renderObject;
      if (o is! RenderBox || !o.attached || !o.hasSize || o.size.isEmpty) continue;
      final box = o.localToGlobal(Offset.zero) & o.size;
      boxes.add(jsonEncode(r(box)));
      // word by word: a wrapped line's selection would reach over its trailing space
      final (plain, of) = switch (o) {
        RenderParagraph p => (p.text.toPlainText(), p.getBoxesForSelection),
        RenderEditable p => (p.plainText, p.getBoxesForSelection),
        _ => ('', null),
      };
      if (of == null) continue;
      final spans = [for (final w in RegExp(r'\S+').allMatches(plain)) ...of(TextSelection(baseOffset: w.start, extentOffset: w.end))];
      if (spans.isEmpty) continue;
      var run = spans.first.toRect();
      for (final b in spans.skip(1)) {
        run = run.expandToInclude(b.toRect());
      }
      texts.add([plain, r(run.shift(o.localToGlobal(Offset.zero)))]);
    }
    return {'boxes': [for (final b in boxes) jsonDecode(b)], 'texts': texts};
  }

  for (final size in (fx['sizes'] as List).cast<Map>()) {
    for (final entry in steps.entries) {
      final state = entry.key, name = '${size['id']}_$state';
      if (size['id'] == 'w400' && !RegExp(fx['gated'] as String).hasMatch(state)) continue;
      testWidgets('audit $name', (tester) async {
        debugDisableShadows = false;
        ScannerScreen.camera = false;
        final problems = <String>[];
        final dpr = numberOf(size['dpr']).toDouble();
        final view = Size((numberOf(size['width']).round() * dpr).roundToDouble(), (numberOf(size['height']).round() * dpr).roundToDouble());
        tester.view.physicalSize = view;
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.reset);
        final who = (state.endsWith('seller') ? fx['SELLER'] : fx['OWNER']) as Map;
        final role = who['role'] == 'owner' ? Role.owner(ownerUid) : Role(uid: 'u1', name: str(who['name']), perms: (who['perms'] as Map).cast<String, bool>());
        final db = (await tester.runAsync(() => tempDb(noIsolate: true)))!;
        await tester.runAsync(() => db.setDevice('dev_tag', 'ABC'));
        final server = FakeRemote();
        for (final (c, docs) in [
          ('pharmacy_products', fx['products']),
          ('pharmacy_stock', fx['stock']),
          ('pharmacy_cost', fx['cost']),
          ('pharmacy_invoices', fx['invoices']),
          ('pharmacy_purchases', fx['purchases']),
          ('pharmacy_suppliers', fx['suppliers']),
          ('pharmacy_ledger', fx['ledger']),
        ]) {
          for (final e in byId(docs as Object).entries) {
            server.put(c, e.key, Map.of(e.value));
          }
        }
        currentWriter = FakeWriter(server);
        final app = TestState(db, server: server, writer: currentWriter);
        current = app;
        if (state == 'login') {
          app.booting = false;
        } else {
          app.seed(role, pub: byId(fx['products']), stock: byId(fx['stock']), cost: role.owner ? byId(fx['cost']) : const {});
        }
        try {
          await tester.pumpWidget(RepaintBoundary(key: shotKey, child: DiwanApp(app)));
          await settle(tester);
          if (state != 'login') {
            await tester.runAsync(() => app.outbox.setSelling(true));
            // in the test's own zone, as in the app's tests
            unawaited(app.invoices.start(role));
            await settle(tester, 8);
          }
          await entry.value(tester);
          await settle(tester, 6);
        } catch (e) {
          problems.add('$name: ${'$e'.split('\n').first}');
        }
        for (Object? e = tester.takeException(); e != null; e = tester.takeException()) {
          problems.add('$name: ${'$e'.split('\n').first}');
        }
        // the web never moves the strip of tabs by itself: neither is it left
        // where the test's own scrolling put it
        for (final e in find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.left).evaluate()) {
          ((e as StatefulElement).state as ScrollableState).position.jumpTo(0);
        }
        await settle(tester, 2);
        await shot(tester, name);
        if (RegExp(fx['gated'] as String).hasMatch(state)) {
          File('${out.path}/$name.rects.json').writeAsStringSync(jsonEncode(rects(tester)));
        }
        final seen = inventory();
        // everything, also below the fold
        tester.view.physicalSize = Size(view.width, (4000 * dpr).roundToDouble());
        await settle(tester, 3);
        final all = inventory();
        tester.takeException();
        File('${out.path}/$name.json').writeAsStringSync(jsonEncode({'state': state, 'seen': seen, 'all': all}));
        if (problems.isNotEmpty) File('${out.path}/problems.txt').writeAsStringSync('${problems.join('\n')}\n', mode: FileMode.append);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
        app.dispose();
        await tester.pump(const Duration(seconds: 1));
        tester.takeException();
        ScannerScreen.camera = true;
        debugDisableShadows = true;
      });
    }
  }
}
