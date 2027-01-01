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
import 'package:diwan_next/ui/print/job.dart' show PrintSettings;
import 'package:diwan_next/ui/app_state.dart' show AppScope;
import 'package:diwan_next/ui/screens/stock.dart' show QuickQty;
import 'package:diwan_next/ui/screens/inspector.dart';
import 'package:diwan_next/ui/screens/item_actions.dart';
import 'package:diwan_next/ui/screens/item_form.dart';
import 'package:diwan_next/ui/screens/item_sheet.dart';
import 'package:diwan_next/ui/screens/purchase_sum.dart';
import 'package:diwan_next/ui/screens/purchase_import.dart';
import 'package:diwan_next/ui/screens/scanner.dart';
import 'package:diwan_next/ui/screens/stock_forms.dart' show ReceiveScreen;
import 'package:diwan_next/ui/widgets/payments.dart' show UnsyncedScreen;
import 'package:diwan_next/ui/image_queue.dart';
import 'package:diwan_next/data/image_store.dart';
import 'package:diwan_next/ui/web/overlays.dart';
import 'dart:typed_data';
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
  Future<void> sheetOf(WidgetTester t, String id) async {
    await stock(t);
    unawaited(showItemSheet(ctx(t), id));
    await settle(t, 8);
  }

  Future<void> sheet(WidgetTester t) => sheetOf(t, '2');

  /// The item's form, scrolled as the web's card (scrollTop).
  Future<void> form(WidgetTester t, String id, double y) async {
    await stock(t);
    unawaited(openItemForm(ctx(t), int.parse(id)));
    await settle(t, 8);
    final sc = t.state<ScrollableState>(find.descendant(of: find.byKey(const Key('item-form')), matching: find.byType(Scrollable)).first);
    sc.position.jumpTo(y.clamp(0, sc.position.maxScrollExtent));
    await settle(t, 8);
  }

  Future<void> purchases(WidgetTester t) => key(t, 'tile-purch');
  ScrollPosition tester(WidgetTester t, String k) {
    final f = find.descendant(of: find.byKey(Key(k)), matching: find.byType(Scrollable), matchRoot: true);
    if (f.evaluate().isEmpty) throw StateError('no scroll: $k');
    return t.state<ScrollableState>(f.first).position;
  }
  Future<void> debts(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-suppliers');
  }
  Future<void> suppliers(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-sup');
  }

  Future<void> pulls(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-pull');
  }

  Future<void> hub(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-hub');
  }

  Future<void> month(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-month');
  }

  Future<void> rets(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-ret');
  }

  Future<void> unrec(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-unrec');
  }

  Future<void> pays(WidgetTester t, String seg) async {
    await hub(t);
    await key(t, 'hb-card-pay');
    await key(t, 'py-seg-$seg');
    await top(t);
  }

  Future<void> bonus(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-bonus');
    await top(t);
  }

  Future<void> blink(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-blink');
    await top(t);
  }

  Future<void> blinkOpts(WidgetTester t) async {
    await blink(t);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  /// «الحالة» set to [st], the options folded again.
  Future<void> blinkSt(WidgetTester t, String st, {bool fold = true}) async {
    await blinkOpts(t);
    await key(t, 'bl-st');
    await key(t, 'bl-st-$st');
    if (fold) await key(t, 'reg-opts-head');
    await top(t);
  }

  Future<void> exp(WidgetTester t) async {
    await hub(t);
    // the card lies low in the list: brought above the strip of tabs first
    final list = tester(t, 'hb-list');
    list.jumpTo(list.maxScrollExtent);
    await settle(t, 2);
    await key(t, 'hb-card-exp');
    await top(t);
  }

  Future<void> sum(WidgetTester t) async {
    await hub(t);
    final list = tester(t, 'hb-list');
    list.jumpTo(list.maxScrollExtent);
    await settle(t, 2);
    await key(t, 'hb-card-sum');
    await top(t);
  }

  Future<void> sumOpts(WidgetTester t) async {
    await sum(t);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  Future<void> expOpts(WidgetTester t) async {
    await exp(t);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  /// «＋ تسجيل منتهي / تالف», then items picked from the search ([finds]: the words, the item).
  Future<void> expNew(WidgetTester t, [List<(String, int)> finds = const []]) async {
    await exp(t);
    await key(t, 'ex-new');
    for (final (q, pid) in finds) {
      await type(t, 'lgx-search', q);
      await key(t, 'lgx-found-$pid');
    }
    if (finds.isNotEmpty) {
      FocusManager.instance.primaryFocus?.unfocus();
      // the field typed in was scrolled into view: the web's sheet stays at its top
      tester(t, 'lgx-body').jumpTo(0);
      await settle(t, 2);
    }
  }

  Future<void> xfer(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-xfer');
    await top(t);
  }

  Future<void> xferOpts(WidgetTester t) async {
    await xfer(t);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  /// «＋ مناقلة», with the lines of items 2 and 3 when [lines].
  Future<void> xferNew(WidgetTester t, {bool lines = false}) async {
    await xfer(t);
    await key(t, 'xf-new');
    if (lines) {
      await type(t, 'lgx-search', 'Retail');
      await key(t, 'lgx-found-2');
      await type(t, 'lgx-search', 'Two Dates');
      await key(t, 'lgx-found-3');
      FocusManager.instance.primaryFocus?.unfocus();
      // the field typed in was scrolled into view: the web's sheet stays at its top
      tester(t, 'lgx-body').jumpTo(0);
      await settle(t, 2);
    }
  }

  Future<void> unify(WidgetTester t) async {
    await hub(t);
    await key(t, 'hb-card-unify');
    await top(t);
  }

  Future<void> unifyOpts(WidgetTester t) async {
    await unify(t);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  /// «الحالة» set to [st], the options folded again.
  Future<void> unifySt(WidgetTester t, String st, {bool fold = true}) async {
    await unifyOpts(t);
    await key(t, 'un-st');
    await key(t, 'un-st-$st');
    if (fold) await key(t, 'reg-opts-head');
    await top(t);
  }

  /// The second and third rows ticked (Augmentin 1g, Panadol Extra).
  Future<void> unifyTwo(WidgetTester t) async {
    await unify(t);
    await key(t, 'un-row-augmentin1g|gsk');
    await key(t, 'un-row-panadolextra|gsk');
    await top(t);
  }

  Future<void> unifyApply(WidgetTester t) async {
    await unifyTwo(t);
    await key(t, 'un-apply');
  }

  /// «قائمة بونص (إدخال كامل)» from «البونص».
  Future<void> gift(WidgetTester t) async {
    await bonus(t);
    await key(t, 'bn-gift');
    await top(t);
  }

  Future<void> giftAdd(WidgetTester t, String q, String id) async {
    await type(t, 'pe-find', q);
    await key(t, 'found-$id');
  }

  Future<void> giftTwo(WidgetTester t) async {
    await gift(t);
    await giftAdd(t, 'FiSH', '1');
    await giftAdd(t, 'Dates', '3');
  }

  Future<void> giftEdit(WidgetTester t) async {
    await bonus(t);
    await key(t, 'bn-card-pu000008-0');
    await top(t);
  }

  Future<void> bonusOpts(WidgetTester t) async {
    await bonus(t);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  Future<void> bonusAll(WidgetTester t) async {
    await bonusOpts(t);
    await key(t, 'bn-type');
    await key(t, 'bn-type-all');
    await key(t, 'reg-opts-head');
    await top(t);
  }

  Future<void> bnForm(WidgetTester t, [String? card]) async {
    await bonus(t);
    await key(t, card ?? 'bn-req');
    await settle(t, 3);
  }

  Future<void> payOpts(WidgetTester t, String seg) async {
    await pays(t, seg);
    await key(t, 'reg-opts-head');
    await top(t);
  }

  Future<void> retDo(WidgetTester t, String id, String what) async {
    await rets(t);
    await key(t, 'rt-open-$id');
    await key(t, 'rt-do-$what');
  }

  Future<void> rnTop(WidgetTester t) async {
    FocusManager.instance.primaryFocus?.unfocus();
    tester(t, 'rn-body').jumpTo(0);
    await settle(t, 2);
  }

  /// «＋ تسجيل مردود»: [sup] typed, [list] picked, the body back at its top.
  Future<void> retNew(WidgetTester t, {String sup = '', String list = ''}) async {
    await rets(t);
    await key(t, 'rt-new');
    if (sup.isNotEmpty) await type(t, 'rn-sup', sup);
    if (list.isNotEmpty) {
      await key(t, 'rn-list');
      await key(t, 'rn-list-$list');
    }
    await rnTop(t);
  }

  Future<void> lists(WidgetTester t) async {
    await purchases(t);
    await key(t, 'pu-tab-lists');
  }

  /// Puts the element [k] at [y] on the screen, scrolling «وارد جديد».
  Future<void> at(WidgetTester t, String k, double y, {String list = 'pe-list'}) async {
    // the web's pictures are taken with nothing focused: a focused field
    // would scroll itself into view again
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(t, 2);
    // from the top: a row that sticks under the header shows not where it lies
    tester(t, list).jumpTo(0);
    await settle(t, 2);
    final f = find.byKey(Key(k));
    if (f.evaluate().isEmpty) throw StateError('not found: $k');
    final page = tester(t, list);
    page.jumpTo((page.pixels + t.getTopLeft(f.first).dy - y).clamp(0, page.maxScrollExtent));
    await settle(t, 2);
  }

  /// The cards' own scroll: [k] to its top.
  Future<void> inner(WidgetTester t, String k) async {
    final f = find.byKey(Key(k));
    if (f.evaluate().isEmpty) throw StateError('not found: $k');
    final list = tester(t, 'pe-items');
    final top = t.getTopLeft(find.byKey(const Key('pe-items'))).dy;
    list.jumpTo((list.pixels + t.getTopLeft(f.first).dy - top).clamp(0, list.maxScrollExtent));
    await settle(t, 2);
  }

  Future<void> end(WidgetTester t, [String list = 'pe-list']) async {
    final page = tester(t, list);
    page.jumpTo(page.maxScrollExtent);
    await settle(t, 2);
  }

  Future<void> ptLine(WidgetTester t, String q, String id, {String qty = '', String bonus = '', String exp = ''}) async {
    await type(t, 'pt-name', q);
    await key(t, 'pt-found-$id');
    if (qty.isNotEmpty) await type(t, 'pt-qty', qty);
    if (bonus.isNotEmpty) await type(t, 'pt-bonus', bonus);
    if (exp.isNotEmpty) await type(t, 'pt-exp', exp);
    await key(t, 'pt-commit');
  }

  Future<void> twoLines(WidgetTester t) async {
    await ptLine(t, 'FiSH', '1', qty: '12', bonus: '2', exp: '0329');
    await ptLine(t, 'Dates', '3', qty: '5');
  }

  /// impOpen with 'Sample Store' typed, its sheet's gallery choice ready to
  /// give a picture that the mocked reader reads as [words].
  Future<void> importRead(WidgetTester t, List words) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(importChannel, (call) async => call.method == 'shared' ? null : words);
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(importChannel, null));
    ImportFlow.picker = (src) async => '/tmp/audit-invoice.jpg';
    await purchases(t);
    await type(t, 'pe-supplier', 'Sample Store');
    await top(t);
    await key(t, 'pe-import');
  }

  Future<void> review(WidgetTester t) async {
    await importRead(t, fx['impWords'] as List);
    await key(t, 'imp-opt-gal');
  }

  /// The review's list scrolled to its end (the web's scrollTop = 99999).
  Future<void> impEnd(WidgetTester t) async {
    final list = find.descendant(of: find.byKey(const Key('imp-list')), matching: find.byType(Scrollable)).first;
    final pos = t.state<ScrollableState>(list).position;
    pos.jumpTo(pos.maxScrollExtent);
    await settle(t, 2);
    pos.jumpTo(pos.maxScrollExtent);
    await settle(t, 2);
  }

  /// The first red row (the web's first .imp-r), built if below the fold.
  Future<int> redRow(WidgetTester t) async {
    final list = find.descendant(of: find.byKey(const Key('imp-list')), matching: find.byType(Scrollable)).first;
    final pos = t.state<ScrollableState>(list).position;
    for (final at in [pos.pixels, pos.maxScrollExtent]) {
      pos.jumpTo(at);
      await settle(t, 2);
      for (var i = 0; i < 9; i++) {
        if (find.byKey(Key('imp-link-$i')).evaluate().isNotEmpty) return i;
      }
    }
    throw StateError('no red row');
  }

  Future<void> two(WidgetTester t) async {
    await purchases(t);
    await twoLines(t);
  }

  Future<void> head(WidgetTester t) async {
    await top(t);
    await type(t, 'pe-supplier', 'Sample Store');
    await type(t, 'pe-no', 'B-77');
  }

  Future<void> cardOpen(WidgetTester t, String id, {String? other}) async {
    await two(t);
    await key(t, 'pe-view-cards');
    await key(t, 'card-bar-$id');
    await at(t, 'pe-viewbar', 167);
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
    // the receipt pop-up of Saad's sample (29/12/2026): the app's own, no web state
    'pv_thermal': invoice,
    'pv_a4': (t) async {
      final s = current;
      await t.runAsync(() async => s.savePrintSettings(const PrintSettings(a4: true)));
      await invoice(t);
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
      await key(t, 'act-edit');
    },
    'item_count': (t) async {
      await sheet(t);
      await key(t, 'qty-count');
    },
    // the app's own screen: the web has none like it
    'item_receive': (t) => push(t, const ReceiveScreen(2)),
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
    'sp_add': (t) async {
      await suppliers(t);
      await key(t, 'sp-add');
    },
    'sp_add_none': (t) async {
      await suppliers(t);
      await key(t, 'sp-add');
      await key(t, 'sp-f-save');
    },
    'sp_edit': (t) async {
      await suppliers(t);
      await key(t, 'sp-edit-مذخر تجريبي');
    },
    'sp_close': (t) async {
      await suppliers(t);
      await key(t, 'sp-edit-مذخر تجريبي');
      await key(t, 'sp-f-delete');
    },
    'sp_backfill': (t) async {
      await suppliers(t);
      await key(t, 'sp-backfill');
    },
    'pl_empty': pulls,
    'pl_brand': (t) async {
      await pulls(t);
      await key(t, 'pl-brand');
      await key(t, 'pl-brand-FiSH');
    },
    'pl_items': (t) async {
      await pulls(t);
      await key(t, 'pl-brand');
      await key(t, 'pl-brand-FiSH');
      await key(t, 'pl-items');
    },
    // the app's own: no web picture to compare with
    'pl_search': (t) async {
      await pulls(t);
      await t.enterText(find.byKey(const Key('pl-find')), 'fish');
      await t.pump(const Duration(milliseconds: 300));
    },
    'pl_report': (t) async {
      await pulls(t);
      await key(t, 'pl-brand');
      await key(t, 'pl-brand-FiSH');
      await key(t, 'pl-show');
    },
    // no «pu_supplier_pay»: that form is «التسديد والحسابات»'s (py_form_*)
    // the incoming «السجلات» tab: parity/audit/states.js hb_*
    'hb_hub': hub,
    'hb_hub_bottom': (t) async {
      await hub(t);
      await end(t, 'hb-list');
    },
    'hb_month': month,
    'hb_month_opts': (t) async {
      await month(t);
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'hb_month_bottom': (t) async {
      await month(t);
      await end(t, 'pm-list');
    },
    'hb_month_nov': (t) async {
      await month(t);
      await key(t, 'reg-opts-head');
      await key(t, 'pm-month');
      await key(t, 'mp-11');
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'hb_month_group': (t) async {
      await month(t);
      await key(t, 'reg-opts-head');
      await key(t, 'pm-group');
      await top(t);
    },
    'hb_month_year': (t) async {
      await month(t);
      await key(t, 'reg-opts-head');
      await key(t, 'pm-type');
      await key(t, 'pm-type-year');
      await top(t);
    },
    'hb_month_year_bottom': (t) async {
      await month(t);
      await key(t, 'reg-opts-head');
      await key(t, 'pm-type');
      await key(t, 'pm-type-year');
      await key(t, 'reg-opts-head');
      await end(t, 'pm-list');
    },
    'hb_month_close': (t) async {
      await month(t);
      await key(t, 'pm-close');
      await top(t);
    },
    'hb_month_seq': (t) async {
      await month(t);
      await key(t, 'pm-seq-2');
      await top(t);
    },
    // «المردود للمذاخر»: parity/audit/states.js rt_*
    'py_recv': (t) => pays(t, 'recv'),
    'py_recv_opts': (t) => payOpts(t, 'recv'),
    'py_recv_year': (t) async {
      await payOpts(t, 'recv');
      await key(t, 'py-type');
      await key(t, 'py-type-year');
      await top(t);
    },
    'py_recv_all': (t) async {
      await payOpts(t, 'recv');
      await key(t, 'py-type');
      await key(t, 'py-type-all');
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'py_recv_none': (t) async {
      await payOpts(t, 'recv');
      await key(t, 'py-month');
      await key(t, 'mp-10');
      await top(t);
    },
    'py_sup': (t) => pays(t, 'sup'),
    'py_sup_opts': (t) => payOpts(t, 'sup'),
    'py_sup_nov': (t) async {
      await payOpts(t, 'sup');
      await key(t, 'py-month');
      await key(t, 'mp-11');
      await top(t);
    },
    'py_sup_filter': (t) async {
      await payOpts(t, 'sup');
      await key(t, 'py-type');
      await key(t, 'py-type-all');
      await key(t, 'py-sup');
      await key(t, 'py-sup-Sample Store');
      await top(t);
    },
    'py_bal': (t) => pays(t, 'bal'),
    'py_bal_bottom': (t) async {
      await pays(t, 'bal');
      await end(t, 'py-list');
    },
    'py_open_recv': (t) async {
      await pays(t, 'recv');
      await key(t, 'py-card-v1');
      await top(t);
    },
    'py_open_sup': (t) async {
      await pays(t, 'sup');
      await key(t, 'py-card-y2');
      await top(t);
    },
    'py_form_recv': (t) async {
      await pays(t, 'recv');
      await key(t, 'py-add');
    },
    'py_form_recv_none': (t) async {
      await pays(t, 'recv');
      await key(t, 'py-add');
      await key(t, 'py-f-save');
    },
    'py_form_sup': (t) async {
      await pays(t, 'sup');
      await key(t, 'py-add');
    },
    'py_form_sup_calc': (t) async {
      await pays(t, 'sup');
      await key(t, 'py-add');
      await type(t, 'py-f-net', '98000');
      await type(t, 'py-f-pct', '2');
      FocusManager.instance.primaryFocus?.unfocus();
      tester(t, 'py-f-body').jumpTo(0);
      await settle(t, 2);
    },
    'py_form_sup_nosup': (t) async {
      await pays(t, 'sup');
      await key(t, 'py-add');
      await key(t, 'py-f-save');
    },
    'py_form_edit': (t) async {
      await pays(t, 'sup');
      await key(t, 'py-card-y2');
      await key(t, 'py-do-edit');
    },
    'py_del': (t) async {
      await pays(t, 'sup');
      await key(t, 'py-card-y2');
      await key(t, 'py-do-delete');
    },
    // «البونص»: parity/audit/states.js bn_*
    'bn_list': bonus,
    'bn_bottom': (t) async {
      await bonus(t);
      await end(t, 'bn-list');
    },
    'bn_opts': bonusOpts,
    'bn_year': (t) async {
      await bonusOpts(t);
      await key(t, 'bn-type');
      await key(t, 'bn-type-year');
      await top(t);
    },
    'bn_all': bonusAll,
    'bn_all_bottom': (t) async {
      await bonusAll(t);
      await end(t, 'bn-list');
    },
    'bn_sup': (t) async {
      await bonusOpts(t);
      await key(t, 'bn-sup');
      await key(t, 'bn-sup-Sample Store');
      await top(t);
    },
    'bn_none': (t) async {
      await bonusOpts(t);
      await key(t, 'bn-month');
      await key(t, 'mp-10');
      await top(t);
    },
    'bn_line': (t) async {
      await bonus(t);
      await key(t, 'bn-px-pu000001-0');
    },
    'bn_line_bo': (t) async {
      await bonus(t);
      await key(t, 'bn-card-pu000007-0');
    },
    'bn_line_del': (t) async {
      await bonus(t);
      await key(t, 'bn-card-pu000007-0');
      await tap(t, find.text('حذف هذا السطر'));
    },
    'bn_req_new': (t) => bnForm(t),
    'bn_req_pick': (t) async {
      await bnForm(t);
      await type(t, 'bn-f-name', 'Sample Retail 500mg');
      await type(t, 'bn-f-qty', '3');
      FocusManager.instance.primaryFocus?.unfocus();
      tester(t, 'bn-f-body').jumpTo(0);
      await settle(t, 2);
    },
    'bn_req_unknown': (t) async {
      await bnForm(t);
      await type(t, 'bn-f-name', 'Unknown Item');
      FocusManager.instance.primaryFocus?.unfocus();
      tester(t, 'bn-f-body').jumpTo(0);
      await settle(t, 2);
    },
    'bn_req_none': (t) async {
      await bnForm(t);
      await key(t, 'bn-f-save');
    },
    'bn_req_edit': (t) => bnForm(t, 'bn-card-q1'),
    'bn_req_del': (t) async {
      await bnForm(t, 'bn-card-q1');
      await key(t, 'bn-f-delete');
    },
    'bn_imp_del': (t) async {
      await bonus(t);
      await key(t, 'bn-imp-del');
    },
    // «المستحقات»: parity/audit/states.js dt_*
    'dt_list': (t) async {
      await debts(t);
      await top(t);
    },
    'dt_pay': (t) async {
      await debts(t);
      await key(t, 'dt-pay-pu000002');
    },
    'dt_pay_sup': (t) async {
      await debts(t);
      await key(t, 'dt-paysup-sample store');
    },
    'dt_open': (t) async {
      await debts(t);
      await key(t, 'lg-open-pu000002');
    },
    // «المذاخر»: parity/audit/states.js sp_* (the dialogs are not built yet)
    'sp_list': (t) async {
      await suppliers(t);
      await top(t);
    },
    'sp_cmp': (t) async {
      await suppliers(t);
      await type(t, 'sp-find', 'sample');
    },
    'sp_cmp_show': (t) async {
      await suppliers(t);
      await type(t, 'sp-find', 'sample');
      await tap(t, find.byWidgetPredicate((w) => '${w.key}'.contains('sp-found-')).first);
    },
    // «الملخص المالي»: parity/audit/states.js sm_* (with xferLedger and expLedger)
    'sm_list': sum,
    'sm_mid': (t) async {
      await sum(t);
      tester(t, 'sm-list').jumpTo(900.0.clamp(0, tester(t, 'sm-list').maxScrollExtent));
      await settle(t, 2);
    },
    'sm_bottom': (t) async {
      await sum(t);
      await end(t, 'sm-list');
    },
    'sm_opts': sumOpts,
    'sm_opts_bottom': (t) async {
      await sumOpts(t);
      // scrollIntoView({block: 'end'}): the card's end at the window's (its last row 44 px and 12 px above), the strip of tabs moved away
      final h = t.view.physicalSize.height / t.view.devicePixelRatio;
      await at(t, 'sm-v-act', h - 56.0 + .28 - 63, list: 'sm-list');
    },
    'sm_year': (t) async {
      await sumOpts(t);
      await key(t, 'sm-year');
      await key(t, 'sm-year-2025');
      await top(t);
    },
    'sm_fin_opts': sumOpts,
    'sm_fin_bottom': (t) async {
      await sum(t);
      await end(t, 'sm-list');
    },
    'sm_fin_year': (t) async {
      await sumOpts(t);
      await key(t, 'sm-year');
      await key(t, 'sm-year-2025');
      await top(t);
    },
    'sm_fin_commit': (t) async {
      await sumOpts(t);
      await key(t, 'sm-commit');
    },
    'sm_view_off': (t) async {
      await sumOpts(t);
      for (final k in ['unrec', 'bonus', 'act']) {
        await key(t, 'sm-v-$k');
      }
      await key(t, 'reg-opts-head');
      await top(t);
    },
    // app only: «الحسابات الختامية التفصيلية»
    'sm_boxes_final': (t) async {
      await key(t, 'tile-purch');
      await key(t, 'pu-tab-hub');
      await end(t, 'hb-list');
      await key(t, 'hb-card-final');
    },
    'sm_boxes_final_end': (t) async {
      await key(t, 'tile-purch');
      await key(t, 'pu-tab-hub');
      await end(t, 'hb-list');
      await key(t, 'hb-card-final');
      await at(t, 'fa-cogs', 110, list: 'fa-list');
    },
    // app only: the five tables under the summary (no web state to compare with)
    'sm_boxes': (t) async {
      await sum(t);
      await end(t, 'sm-list');
    },
    'sm_boxes_sent': (t) async {
      await sum(t);
      await at(t, 'sm-box-p_xfer', 300, list: 'sm-list');
    },
    'sm_boxes_opts': (t) async {
      await sumOpts(t);
      await at(t, 'sm-v-act', 700, list: 'sm-list');
    },
    'sm_boxes_off': (t) async {
      await sumOpts(t);
      for (final k in ['p_unrec', 'p_disc']) {
        await key(t, 'sm-v-$k');
      }
      await key(t, 'reg-opts-head');
      await end(t, 'sm-list');
    },
    // «المنتهي والتالف»: parity/audit/states.js ex_* (with expLedger)
    'ex_list': exp,
    'ex_opts': expOpts,
    'ex_year': (t) async {
      await expOpts(t);
      await key(t, 'ex-type');
      await key(t, 'ex-type-year');
      await top(t);
    },
    'ex_all': (t) async {
      await expOpts(t);
      await key(t, 'ex-type');
      await key(t, 'ex-type-all');
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'ex_all_bottom': (t) async {
      await expOpts(t);
      await key(t, 'ex-type');
      await key(t, 'ex-type-all');
      await key(t, 'reg-opts-head');
      await end(t, 'ex-list');
    },
    'ex_why': (t) async {
      await expOpts(t);
      await key(t, 'ex-why');
      await key(t, 'ex-why-كسر');
      await top(t);
    },
    'ex_none': (t) async {
      await expOpts(t);
      await key(t, 'ex-month');
      await key(t, 'mp-10');
      await top(t);
    },
    'ex_open': (t) async {
      await exp(t);
      await key(t, 'ex-card-e2');
    },
    'ex_del': (t) async {
      await exp(t);
      await key(t, 'ex-card-e1');
      await key(t, 'ex-do-delete');
    },
    'ex_del_nostock': (t) async {
      await exp(t);
      await key(t, 'ex-card-e2');
      await key(t, 'ex-do-delete');
    },
    'ex_new': (t) => expNew(t),
    'ex_new_exp': (t) => expNew(t, [('Expired', 4)]),
    'ex_new_line': (t) => expNew(t, [('Expired', 4), ('Two Dates', 3)]),
    'ex_new_line_bottom': (t) async {
      await expNew(t, [('Expired', 4), ('Two Dates', 3)]);
      await end(t, 'lgx-body');
    },
    'ex_new_search': (t) async {
      await expNew(t);
      await type(t, 'lgx-search', 'sample');
    },
    'ex_new_none': (t) async {
      await expNew(t);
      await key(t, 'lgx-save');
    },
    'ex_edit': (t) async {
      await exp(t);
      await key(t, 'ex-edit-e2');
    },
    'ex_edit_bottom': (t) async {
      await exp(t);
      await key(t, 'ex-edit-e2');
      await end(t, 'lgx-body');
    },
    // «المناقلة بين الصيدليات»: parity/audit/states.js xf_* (with xferLedger)
    'xf_list': xfer,
    'xf_opts': xferOpts,
    'xf_year': (t) async {
      await xferOpts(t);
      await key(t, 'xf-type');
      await key(t, 'xf-type-year');
      await top(t);
    },
    'xf_all': (t) async {
      await xferOpts(t);
      await key(t, 'xf-type');
      await key(t, 'xf-type-all');
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'xf_all_bottom': (t) async {
      await xferOpts(t);
      await key(t, 'xf-type');
      await key(t, 'xf-type-all');
      await key(t, 'reg-opts-head');
      await end(t, 'xf-list');
    },
    'xf_ph': (t) async {
      await xferOpts(t);
      await key(t, 'xf-ph');
      await key(t, 'xf-ph-صيدلية النور');
      await top(t);
    },
    'xf_none': (t) async {
      await xferOpts(t);
      await key(t, 'xf-month');
      await key(t, 'mp-10');
      await top(t);
    },
    'xf_open': (t) async {
      await xfer(t);
      await key(t, 'xf-card-x2');
    },
    'xf_open_pay': (t) async {
      await xfer(t);
      await key(t, 'xf-card-p1');
    },
    'xf_del': (t) async {
      await xfer(t);
      await key(t, 'xf-card-x1');
      await key(t, 'xf-do-delete');
    },
    'xf_del_pay': (t) async {
      await xfer(t);
      await key(t, 'xf-card-p1');
      await key(t, 'xf-do-delete');
    },
    'xf_pharm': (t) async {
      await xfer(t);
      await key(t, 'xf-pharm');
    },
    'xf_pharm_none': (t) async {
      await xfer(t);
      await key(t, 'xf-pharm');
      await key(t, 'xf-pharm-ok');
    },
    'xf_pay': (t) async {
      await xfer(t);
      await key(t, 'xf-pay');
    },
    'xf_pay_none': (t) async {
      await xfer(t);
      await key(t, 'xf-pay');
      await key(t, 'xp-save');
    },
    'xf_new': (t) => xferNew(t),
    'xf_new_line': (t) => xferNew(t, lines: true),
    'xf_new_line_bottom': (t) async {
      await xferNew(t, lines: true);
      await end(t, 'lgx-body');
    },
    'xf_new_search': (t) async {
      await xferNew(t);
      await type(t, 'lgx-search', 'sample');
    },
    'xf_new_none': (t) async {
      await xferNew(t);
      await key(t, 'lgx-save');
    },
    // «سجل توحيد الوارد»: parity/audit/states.js un_* (with unifyLists)
    'un_list': unify,
    'un_opts': unifyOpts,
    'un_done': (t) => unifySt(t, 'done', fold: false),
    'un_all': (t) => unifySt(t, 'all'),
    'un_all_bottom': (t) async {
      await unifySt(t, 'all');
      await end(t, 'un-list');
    },
    'un_search': (t) async {
      await unifyOpts(t);
      await type(t, 'un-q', 'gsk');
      await top(t);
    },
    'un_none': (t) async {
      await unifyOpts(t);
      await type(t, 'un-q', 'zzz');
      await top(t);
    },
    'un_sel': unifyTwo,
    'un_sel_bottom': (t) async {
      await unifyTwo(t);
      await end(t, 'un-list');
    },
    'un_selall': (t) async {
      await unify(t);
      await key(t, 'un-selall');
      await top(t);
    },
    'un_apply': unifyApply,
    'un_apply_find': (t) async {
      await unifyApply(t);
      await type(t, 'un-find', 'sample');
    },
    'un_apply_pick': (t) async {
      await unifyApply(t);
      await type(t, 'un-find', 'sample');
      await key(t, 'un-opt-5');
    },
    'un_apply_nores': (t) async {
      await unifyApply(t);
      await type(t, 'un-find', 'zzzq');
    },
    'un_apply_none': (t) async {
      await unifyApply(t);
      await key(t, 'un-save');
    },
    'un_apply_new': (t) async {
      await unifyApply(t);
      await key(t, 'un-m2');
    },
    'un_apply_new_none': (t) async {
      await unifyApply(t);
      await key(t, 'un-m2');
      await type(t, 'un-name', '');
      await key(t, 'un-save');
    },
    // «سجل ربط البونص»: parity/audit/states.js bl_*
    'bl_list': blink,
    'bl_opts': blinkOpts,
    'bl_linked': (t) => blinkSt(t, 'linked', fold: false),
    'bl_all': (t) => blinkSt(t, 'all'),
    'bl_all_bottom': (t) async {
      await blinkSt(t, 'all');
      await end(t, 'bl-list');
    },
    'bl_sup': (t) async {
      await blinkSt(t, 'all', fold: false);
      await key(t, 'bl-sup');
      await key(t, 'bl-sup-Sample Store');
      await top(t);
    },
    'bl_search': (t) async {
      await blinkOpts(t);
      await type(t, 'bl-q', 'old');
      await top(t);
    },
    'bl_none': (t) async {
      await blinkOpts(t);
      await type(t, 'bl-q', 'zzz');
      await top(t);
    },
    'bl_link': (t) async {
      await blink(t);
      await key(t, 'bl-link-m2');
    },
    'bl_link_none': (t) async {
      await blink(t);
      await key(t, 'bl-link-m2');
      await key(t, 'bl-save');
    },
    'bl_link_rep': (t) async {
      await blink(t);
      await key(t, 'bl-link-m2');
      await key(t, 'bl-m2');
    },
    'bl_link_rep_none': (t) async {
      await blink(t);
      await key(t, 'bl-link-m2');
      await key(t, 'bl-m2');
      await key(t, 'bl-save');
    },
    'bl_change': (t) async {
      await blinkSt(t, 'all');
      await key(t, 'bl-link-m3');
    },
    'bl_unlink': (t) async {
      await blinkSt(t, 'all');
      await key(t, 'bl-unlink-m3');
    },
    'bl_del': (t) async {
      await blink(t);
      await key(t, 'bl-del-m2');
    },
    // «قائمة بونص (إدخال كامل)»: parity/audit/states.js gf_*
    'gf_new': gift,
    'gf_new_bottom': (t) async {
      await gift(t);
      await end(t);
    },
    'gf_items': (t) async {
      await giftTwo(t);
      await at(t, 'pe-count', 105.19);
    },
    'gf_card_open': (t) async {
      await giftTwo(t);
      await key(t, 'card-bar-1');
      await at(t, 'pe-giftbar', 167);
      await inner(t, 'card-1');
    },
    'gf_card_price': (t) async {
      await giftTwo(t);
      await at(t, 'pe-giftbar', 167);
      await inner(t, 'price-box-3');
    },
    'gf_card_retail': (t) async {
      await gift(t);
      await type(t, 'pe-find', 'Retail');
      await key(t, 'found-2');
      await at(t, 'pe-giftbar', 167);
      await inner(t, 'price-box-2');
    },
    'gf_bottom': (t) async {
      await giftTwo(t);
      await end(t);
    },
    'gf_save_nosup': (t) async {
      await gift(t);
      await key(t, 'pe-save');
    },
    'gf_save_none': (t) async {
      await gift(t);
      await type(t, 'pe-supplier', 'مندوب تجريبي');
      await key(t, 'pe-save');
    },
    'gf_save_noexp': (t) async {
      await gift(t);
      await type(t, 'pe-supplier', 'مندوب تجريبي');
      await giftAdd(t, 'FiSH', '1');
      await giftAdd(t, 'Dates', '3');
      await key(t, 'pe-save');
    },
    'gf_save_price': (t) async {
      await gift(t);
      await type(t, 'pe-supplier', 'مندوب تجريبي');
      await giftAdd(t, 'FiSH', '1');
      await key(t, 'expm-1');
      for (var i = 0; i < 3; i++) {
        await key(t, 'year-next');
      }
      await key(t, 'month-3');
      await type(t, 'price-1', '3500');
      await key(t, 'pe-save');
    },
    'gf_to_normal': (t) async {
      await giftTwo(t);
      await key(t, 'pe-gift-normal');
    },
    'gf_start_ask': (t) async {
      await two(t);
      await key(t, 'pu-tab-hub');
      await key(t, 'hb-card-bonus');
      await key(t, 'bn-gift');
    },
    'gf_edit': giftEdit,
    'gf_edit_bottom': (t) async {
      await giftEdit(t);
      await end(t);
    },
    'gf_edit_del': (t) async {
      await giftEdit(t);
      await key(t, 'pe-gift-del');
    },
    'gf_edit_cancel': (t) async {
      await giftEdit(t);
      await key(t, 'pe-edit-cancel');
    },
    'rt_un_list': unrec,
    'rt_un_opts': (t) async {
      await unrec(t);
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'rt_un_bottom': (t) async {
      await unrec(t);
      await end(t, 'rt-list');
    },
    'rt_un_year': (t) async {
      await unrec(t);
      await key(t, 'reg-opts-head');
      await type(t, 'ur-year', '2026');
      FocusManager.instance.primaryFocus?.unfocus();
      await top(t);
    },
    'rt_un_year_none': (t) async {
      await unrec(t);
      await key(t, 'reg-opts-head');
      await type(t, 'ur-year', '2025');
      FocusManager.instance.primaryFocus?.unfocus();
      await top(t);
    },
    'rt_un_none': (t) async {
      await unrec(t);
      await key(t, 'reg-opts-head');
      await type(t, 'rt-q', 'zzz');
      FocusManager.instance.primaryFocus?.unfocus();
      await top(t);
    },
    'rt_un_sup': (t) async {
      await unrec(t);
      await key(t, 'reg-opts-head');
      await key(t, 'rt-sup');
      await key(t, 'rt-sup-Sample Store');
      await top(t);
    },
    'rt_un_open': (t) async {
      await unrec(t);
      await key(t, 'rt-open-r2');
      await top(t);
    },
    'rt_list': rets,
    'rt_opts': (t) async {
      await rets(t);
      await key(t, 'reg-opts-head');
      await top(t);
    },
    'rt_bottom': (t) async {
      await rets(t);
      await end(t, 'rt-list');
    },
    'rt_pending': (t) async {
      await rets(t);
      await key(t, 'reg-opts-head');
      await key(t, 'rt-st');
      await key(t, 'rt-st-pending');
      await top(t);
    },
    'rt_month': (t) async {
      await rets(t);
      await key(t, 'reg-opts-head');
      await key(t, 'rt-month');
      await key(t, 'mp-12');
      await top(t);
    },
    'rt_none': (t) async {
      await rets(t);
      await key(t, 'reg-opts-head');
      await type(t, 'rt-q', 'zzz');
      await top(t);
    },
    'rt_open': (t) async {
      await rets(t);
      await key(t, 'rt-open-r3');
      await top(t);
    },
    'rt_open_unrec': (t) async {
      await rets(t);
      await key(t, 'rt-open-r2');
      await top(t);
    },
    'rt_open_done': (t) async {
      await rets(t);
      await key(t, 'rt-open-r1');
      await top(t);
    },
    'rt_cn': (t) => retDo(t, 'r3', 'cn'),
    'rt_cn_edit': (t) => retDo(t, 'r1', 'cn'),
    'rt_deduct': (t) => retDo(t, 'r2', 'deduct'),
    'rt_edit': (t) => retDo(t, 'r1', 'edit'),
    'rt_edit_items': (t) => retDo(t, 'r3', 'edit'),
    'rt_del': (t) => retDo(t, 'r3', 'delete'),
    'rt_del_plain': (t) => retDo(t, 'r1', 'delete'),
    'rt_new': (t) => retNew(t),
    'rt_new_list': (t) => retNew(t, sup: 'Sample Store', list: 'pu000001'),
    'rt_new_nosup': (t) async {
      await retNew(t);
      await key(t, 'rn-save');
    },
    'rt_new_bottom': (t) async {
      await retNew(t, sup: 'Sample Store', list: 'pu000001');
      await end(t, 'rn-body');
    },
    'rt_new_qty': (t) async {
      await retNew(t, sup: 'Sample Store', list: 'pu000001');
      await type(t, 'rn-qty-0', '2');
      await rnTop(t);
    },
    'rt_new_bon': (t) async {
      await retNew(t, sup: 'Sample Store', list: 'pu000001');
      await key(t, 'rn-bon-0');
      await rnTop(t);
    },
    'rt_new_search': (t) async {
      await retNew(t);
      await type(t, 'rn-search', 'Sample');
      await rnTop(t);
    },
    'rt_new_closed': (t) async {
      await retNew(t, sup: 'مذخر تجريبي', list: 'pu000003');
      await end(t, 'rn-body');
    },
    'rt_new_noamt': (t) async {
      await retNew(t, sup: 'Sample Store');
      await key(t, 'rn-save');
    },
    'rt_new_over': (t) async {
      await retNew(t, sup: 'Sample Store', list: 'pu000002');
      await type(t, 'rn-qty-0', '9');
      FocusManager.instance.primaryFocus?.unfocus();
      await key(t, 'rn-save');
    },
    'rt_new_short': (t) async {
      await retNew(t, sup: 'Sample Store');
      await type(t, 'rn-search', 'Sample Retail');
      await key(t, 'rn-found-2');
      await type(t, 'rn-qty-0', '5');
      FocusManager.instance.primaryFocus?.unfocus();
      await key(t, 'rn-save');
    },
    // the incoming «الفواتير» tab: parity/audit/states.js lg_*
    'lg_list': lists,
    'lg_list_bottom': (t) async {
      await lists(t);
      await end(t, 'lg-list');
    },
    'lg_all': (t) async {
      await lists(t);
      await key(t, 'lg-month');
      await key(t, 'lg-month-');
      await top(t);
    },
    'lg_nov': (t) async {
      await lists(t);
      await key(t, 'lg-month');
      await key(t, 'lg-month-2026-11');
      await top(t);
    },
    'lg_search': (t) async {
      await lists(t);
      await type(t, 'lg-search', 'A-102');
      FocusManager.instance.primaryFocus?.unfocus();
      await top(t);
    },
    'lg_search_item': (t) async {
      await lists(t);
      await type(t, 'lg-search', 'syrup');
      FocusManager.instance.primaryFocus?.unfocus();
      await top(t);
    },
    'lg_none': (t) async {
      await lists(t);
      await type(t, 'lg-search', 'zzz');
      FocusManager.instance.primaryFocus?.unfocus();
      await top(t);
    },
    'lg_sel': (t) async {
      await lists(t);
      await key(t, 'lg-sel-start');
      await top(t);
    },
    'lg_sel_one': (t) async {
      await lists(t);
      await key(t, 'lg-sel-start');
      await key(t, 'lg-ck-pu000001');
      await top(t);
    },
    'lg_sel_all': (t) async {
      await lists(t);
      await key(t, 'lg-sel-start');
      await key(t, 'lg-sel-all');
      await at(t, 'lg-card-pu000004', 105.19, list: 'lg-list');
    },
    'lg_sel_out': (t) async {
      await lists(t);
      await key(t, 'lg-sel-start');
      await key(t, 'lg-ck-pu000001');
      await top(t);
      await key(t, 'lg-sel-csv');
    },
    'lg_open': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000001');
    },
    'lg_open_bottom': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000001');
      await end(t, 'lg-sheet-scroll');
    },
    'lg_open_more': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000006');
    },
    'lg_open_cancelled': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000004');
    },
    'lg_seq': (t) async {
      await lists(t);
      await key(t, 'lg-seq-pu000001');
    },
    'lg_return': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000001');
      await key(t, 'lg-do-return');
    },
    'lg_pay': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000001');
      await key(t, 'lg-do-pay');
    },
    'lg_pay_none': (t) async {
      await lists(t);
      await t.scrollUntilVisible(find.byKey(const Key('lg-open-pu000005')), 200, scrollable: find.descendant(of: find.byKey(const Key('lg-list')), matching: find.byType(Scrollable)).first);
      await key(t, 'lg-open-pu000005');
      await key(t, 'lg-do-pay');
    },
    'lg_cancel': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000001');
      await key(t, 'lg-do-cancel');
    },
    'lg_delete': (t) async {
      await lists(t);
      await key(t, 'lg-del-pu000004');
    },
    'lg_apply': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000006');
      await key(t, 'lg-do-apply');
    },
    // «تعديل الفاتورة»: the list in «وارد جديد»
    'lg_edit': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000006');
      await key(t, 'lg-do-edit');
    },
    'lg_edit_bottom': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000006');
      await key(t, 'lg-do-edit');
      await end(t);
    },
    'lg_edit_cancel': (t) async {
      await lists(t);
      await key(t, 'lg-open-pu000006');
      await key(t, 'lg-do-edit');
      await key(t, 'pe-edit-cancel');
    },
    // «استيراد فاتورة المذخر»: the same steps as parity/audit/states.js im_*; the
    // phone's reader answers data.js's words, a picture «chosen» from the gallery
    // المخزن (31/12/2026)
    'st_list': stock,
    'st_bottom': (t) async {
      await stock(t);
      await down(t);
    },
    'st_seller': stock,
    'st_search': (t) async {
      await stock(t);
      await type(t, 'search', 'sample');
    },
    'st_search_none': (t) async {
      await stock(t);
      await type(t, 'search', 'zzzz');
    },
    'st_sort': (t) async {
      await stock(t);
      await key(t, 'sort-btn');
    },
    'st_sort_on': (t) async {
      await stock(t);
      await key(t, 'sort-btn');
      await key(t, 'sort-priceHigh');
      await key(t, 'sort-btn');
    },
    'st_sorted': (t) async {
      await stock(t);
      await key(t, 'sort-btn');
      await key(t, 'sort-priceHigh');
    },
    'st_filter': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
    },
    'st_filter_form': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
      await key(t, 'dd-form');
    },
    'st_filter_tree': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
      await key(t, 'dd-tree');
    },
    'st_filter_brand': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
      await key(t, 'dd-brand');
    },
    'st_filter_on': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
      await key(t, 'fs-instock');
      await key(t, 'dd-form');
      await key(t, 'dd-row-form-Tablet');
      await top(t);
    },
    'st_filter_seller': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
    },
    'st_chips': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
      await key(t, 'fs-instock');
      await key(t, 'dd-form');
      await key(t, 'dd-row-form-Tablet');
      await key(t, 'dd-form');
      await key(t, 'dd-brand');
      await key(t, 'dd-row-brand-SAMPLE');
      await key(t, 'fs-apply');
    },
    'st_filter_none': (t) async {
      await stock(t);
      await key(t, 'filter-btn');
      await key(t, 'dd-form');
      await key(t, 'dd-row-form-كريم (Cream)');
      await key(t, 'dd-form');
      await key(t, 'dd-brand');
      await key(t, 'dd-row-brand-SAMPLE');
      await key(t, 'fs-apply');
    },
    'st_qty': (t) async {
      // the presses as shown before they are saved (the web's state stubs its save)
      QuickQty.delay = const Duration(hours: 1);
      addTearDown(() => QuickQty.delay = const Duration(milliseconds: 900));
      await stock(t);
      await key(t, 'qtyup-5');
      await key(t, 'qtyup-5');
      await key(t, 'qtydown-4');
      await top(t);
    },
    // بطاقة المادة (31/12/2026)
    'it_owner': sheet,
    'it_bottom': (t) async {
      await sheet(t);
      await down(t);
    },
    'it_dates': (t) => sheetOf(t, '3'),
    'it_expired': (t) => sheetOf(t, '4'),
    'it_label': (t) => sheetOf(t, '5'),
    'it_plain': (t) => sheetOf(t, '1'),
    'it_pricing': (t) async {
      await sheet(t);
      await key(t, 'pricing');
      await down(t);
    },
    'it_seller': sheet,
    'it_count': (t) async {
      await sheet(t);
      await key(t, 'qty-count');
    },
    'it_count_plain': (t) async {
      await sheetOf(t, '3');
      unawaited(openCountDialog(ctx(t), AppScope.read(ctx(t)).product('3')!));
      await settle(t, 8);
    },
    'it_del': (t) async {
      await sheet(t);
      await key(t, 'act-del');
      await top(t);
    },
    'it_merge': (t) async {
      await sheet(t);
      await key(t, 'sheet-merge');
      await top(t);
    },
    'it_merge_search': (t) async {
      await sheet(t);
      await key(t, 'sheet-merge');
      await type(t, 'merge-search', 'sample');
      await top(t);
    },
    'it_merge_confirm': (t) async {
      await sheet(t);
      final c = ctx(t), s = AppScope.read(c);
      unawaited(mergeConfirm(c, s.product('2')!, s.product('3')!));
      await settle(t, 8);
    },
    'it_img': (t) async {
      await sheet(t);
      await key(t, 'sheet-img');
      await top(t);
    },
    'it_key': (t) async {
      await sheet(t);
      unawaited(sheetImgPick(ctx(t), AppScope.read(ctx(t)).product('2')!));
      await settle(t, 8);
      await tap(t, find.text('اختيار من الجهاز'));
    },
    'it_zoom': (t) async {
      await sheet(t);
      unawaited(zoomImage(ctx(t), {...AppScope.read(ctx(t)).product('2')!, 'img': 'https://raw.githubusercontent.com/x/images/med_1.jpg'}));
      await settle(t, 8);
    },
    'it_zoom_del': (t) async {
      await sheet(t);
      unawaited(sheetImgDelete(ctx(t), AppScope.read(ctx(t)).product('2')!));
      await settle(t, 8);
    },
    'it_month': (t) async {
      await sheet(t);
      unawaited(lastExpiry(ctx(t), AppScope.read(ctx(t)).product('2')!, ''));
      await settle(t, 8);
    },
    'it_added': (t) async {
      await sheet(t);
      final bytes = (await t.runAsync(() => File('../images/med_1792508823714.jpg').readAsBytes()))!;
      unawaited(AppScope.read(ctx(t)).queueImage(2, bytes));
      for (var i = 0; i < 20 && AppScope.read(ctx(t)).pendingImg.isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      webToast(ctx(t), 'تمت إضافة الصورة', kind: SheetKind.info);
      await settle(t, 8);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 100));
    },
    // تعديل الصنف (31/12/2026): the item's form at the web's scroll offsets
    // «المصروفات»: Saad's design, no web state to compare with (costExpenses)
    'cx_list': (t) async {
      await key(t, 'tile-exp');
    },
    'cx_cat': (t) async {
      await key(t, 'tile-exp');
      await key(t, 'ex-cat-إيجار');
    },
    'cx_new': (t) async {
      await key(t, 'tile-exp');
      await key(t, 'ex-cat-إيجار');
      await key(t, 'ex-new');
    },
    'ie_top': (t) => form(t, '2', 0),
    'ie_s1': (t) => form(t, '2', 700),
    'ie_s2': (t) => form(t, '2', 1400),
    'ie_s3': (t) => form(t, '2', 2100),
    'ie_s4': (t) => form(t, '2', 2800),
    'ie_bottom': (t) => form(t, '2', 99999),
    'ie_plain': (t) => form(t, '1', 0),
    'ie_chip': (t) async {
      await form(t, '2', 0);
      await t.enterText(find.descendant(of: find.byKey(const Key('fBarcode')), matching: find.byType(EditableText)), '6291041500220');
      await t.tap(find.byKey(const Key('bc-add')));
      t.state<ScrollableState>(find.descendant(of: find.byKey(const Key('item-form')), matching: find.byType(Scrollable)).first).position.jumpTo(0);
      await settle(t, 4);
    },
    // Not on the web (Saad 12-31): a scanned code goes in at once, or is named.
    'ie_bcadd': (t) async {
      await form(t, '2', 0);
      await key(t, 'bc-scan');
      await t.enterText(find.byKey(const Key('scan-code')), '6291041500220');
      await t.tap(find.text('بحث'));
      // the notice lasts 2.6 s, and the run waits 2 s before the picture
      for (var i = 0; i < 2; i++) {
        await t.pump(const Duration(milliseconds: 250));
      }
    },
    'ie_bcsame': (t) async {
      await form(t, '2', 0);
      for (var n = 0; n < 2; n++) {
        await key(t, 'bc-scan');
        await t.enterText(find.byKey(const Key('scan-code')), '6291041500220');
        await t.tap(find.text('بحث'));
        for (var i = 0; i < (n == 0 ? 12 : 2); i++) {
          await t.pump(const Duration(milliseconds: 250));
        }
      }
    },
    'ie_bcused': (t) async {
      await form(t, '2', 0);
      await key(t, 'bc-scan');
      await t.enterText(find.byKey(const Key('scan-code')), '6291041500213');
      await tap(t, find.text('بحث'));
    },
    'im_sheet': (t) async {
      await purchases(t);
      await type(t, 'pe-supplier', 'Sample Store');
      await top(t);
      await key(t, 'pe-import');
    },
    'im_nosup': (t) async {
      await purchases(t);
      await key(t, 'pe-import');
    },
    'im_none': (t) async {
      await importRead(t, fx['impNone'] as List);
      await key(t, 'imp-opt-gal');
    },
    'im_review': (t) => review(t),
    'im_review_bottom': (t) async {
      await review(t);
      await impEnd(t);
    },
    'im_ready': (t) async {
      await review(t);
      for (var i = 0; i < 5; i++) {
        if (find.byKey(Key('imp-ok-$i')).evaluate().isNotEmpty) await key(t, 'imp-ok-$i');
      }
      await key(t, 'imp-skip-${await redRow(t)}');
      await impEnd(t);
    },
    'im_close': (t) async {
      await review(t);
      await key(t, 'imp-close');
    },
    'im_pick': (t) async {
      await review(t);
      await key(t, 'imp-link-${await redRow(t)}');
    },
    'im_pick_search': (t) async {
      await review(t);
      await key(t, 'imp-link-${await redRow(t)}');
      await type(t, 'imp-q', 'sample');
    },
    // «وارد جديد»: the same steps as parity/audit/states.js in_*
    'in_new': purchases,
    'in_new_bottom': (t) async {
      await purchases(t);
      await end(t);
    },
    'in_search': (t) async {
      await purchases(t);
      await type(t, 'pe-find', 'sample');
      await at(t, 'pe-addrow', 105.19);
    },
    'in_search_none': (t) async {
      await purchases(t);
      await type(t, 'pe-find', 'zzz');
      await at(t, 'pe-addrow', 105.19);
    },
    'in_pt_res': (t) async {
      await purchases(t);
      await type(t, 'pt-name', 'sample');
      await at(t, 'pe-viewbar', 105.19);
    },
    'in_pt_new': (t) async {
      await purchases(t);
      await type(t, 'pt-name', 'Brand New 5mg');
      await key(t, 'pt-new');
      await at(t, 'pe-viewbar', 105.19);
    },
    'in_table': (t) async {
      await two(t);
      await at(t, 'pe-count', 105.19);
    },
    'in_table_open': (t) async {
      await two(t);
      await key(t, 'ptr-1');
      await at(t, 'pe-count', 105.19);
    },
    'in_table_bottom': (t) async {
      await two(t);
      await end(t);
    },
    'in_ret': (t) async {
      await two(t);
      await key(t, 'ret-1');
    },
    'in_del': (t) async {
      await two(t);
      await key(t, 'del-3');
    },
    'in_cards': (t) async {
      await two(t);
      await key(t, 'pe-view-cards');
      await at(t, 'pe-count', 105.19);
    },
    'in_cards_empty': (t) async {
      await purchases(t);
      await key(t, 'pe-view-cards');
      await at(t, 'pe-viewbar', 105.19);
    },
    'in_card_open': (t) async {
      await cardOpen(t, '1');
      await inner(t, 'card-1');
    },
    'in_card_price': (t) async {
      await cardOpen(t, '1');
      await inner(t, 'xb-add-1');
    },
    'in_card_retail': (t) async {
      await purchases(t);
      await key(t, 'pe-view-cards');
      await type(t, 'pe-find', 'Retail');
      await key(t, 'found-2');
      await at(t, 'pe-viewbar', 167);
      await inner(t, 'price-box-2');
    },
    'in_card_batch': (t) async {
      await cardOpen(t, '1');
      await key(t, 'xb-add-1');
      await at(t, 'pe-viewbar', 167);
      await inner(t, 'xb-1-0');
    },
    'in_card_pct': (t) async {
      await cardOpen(t, '3', other: '1');
      await key(t, 'mode-3');
      await key(t, 'pick-percent');
      await type(t, 'markup-3', '25');
      await at(t, 'pe-viewbar', 167);
      await inner(t, 'price-box-3');
    },
    'in_totals': (t) async {
      await two(t);
      await head(t);
      await key(t, 'pe-totals-open');
      await type(t, 'pe-return', '1000');
      await type(t, 'pe-paid', '5000');
      await end(t);
    },
    'in_cash': (t) async {
      await two(t);
      await head(t);
      await key(t, 'pe-cash');
      await key(t, 'pe-totals-open');
      await end(t);
    },
    'in_clear': (t) async {
      await two(t);
      await key(t, 'pe-clear');
    },
    'in_save_nosup': (t) async {
      await purchases(t);
      await key(t, 'pe-save');
    },
    'in_save_nono': (t) async {
      await purchases(t);
      await type(t, 'pe-supplier', 'Sample Store');
      await key(t, 'pe-save');
    },
    'in_save_none': (t) async {
      await purchases(t);
      await head(t);
      await key(t, 'pe-save');
    },
    'in_save_nocost': (t) async {
      await purchases(t);
      await head(t);
      await ptLine(t, 'Expired', '4', qty: '2', exp: '0128');
      await key(t, 'ptr-4');
      await type(t, 'ptc-4', '');
      await key(t, 'pe-save');
    },
    'in_save_noexp': (t) async {
      await purchases(t);
      await head(t);
      await twoLines(t);
      await key(t, 'pe-save');
    },
    'in_save_dup': (t) async {
      await purchases(t);
      await type(t, 'pe-supplier', 'Sample Store');
      await type(t, 'pe-no', 'A-101');
      await ptLine(t, 'FiSH', '1', qty: '12', bonus: '2', exp: '0329');
      await key(t, 'pe-save');
    },
    'in_save_price': (t) async {
      await purchases(t);
      await head(t);
      await ptLine(t, 'FiSH', '1', qty: '12', bonus: '2', exp: '0329');
      await key(t, 'pe-view-cards');
      await key(t, 'card-bar-1');
      await type(t, 'price-1', '3500');
      await key(t, 'pe-save');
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
      final words = [for (final w in RegExp(r'\S+').allMatches(plain)) (w, of(TextSelection(baseOffset: w.start, extentOffset: w.end)))];
      final spans = [for (final (_, b) in words) ...b];
      if (spans.isEmpty) continue;
      var run = spans.first.toRect();
      for (final b in spans.skip(1)) {
        run = run.expandToInclude(b.toRect());
      }
      final at = o.localToGlobal(Offset.zero);
      texts.add([plain, r(run.shift(at))]);
      // a paragraph of more lines: each line too, as the web has a box per line
      final lines = <double, (int, int, Rect)>{};
      for (final (w, b) in words) {
        if (b.isEmpty) continue;
        final rect = b.map((x) => x.toRect()).reduce((p, q) => p.expandToInclude(q));
        final top = (rect.top * 2).roundToDouble() / 2;
        final had = lines[top];
        lines[top] = had == null ? (w.start, w.end, rect) : (had.$1, w.end, had.$3.expandToInclude(rect));
      }
      if (lines.length > 1) {
        for (final (a, z, rect) in lines.values) {
          texts.add([plain.substring(a, z), r(rect.shift(at))]);
        }
      }
    }
    return {'boxes': [for (final b in boxes) jsonDecode(b)], 'texts': texts};
  }

  for (final size in (fx['sizes'] as List).cast<Map>()) {
    for (final entry in steps.entries) {
      final state = entry.key, name = '${size['id']}_$state';
      if (size['id'] == 'w400' && !RegExp(fx['gated'] as String).hasMatch(state)) continue;
      testWidgets('audit $name', (tester) async {
        PurchaseSum.webOnly = !state.startsWith('sm_boxes');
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
          ('pharmacy_purchases', [...fx['purchases'] as List, if (state.startsWith('un_')) ...fx['unifyLists'] as List]),
          ('pharmacy_expenses', state.startsWith('cx_') || state.startsWith('sm_boxes_final') ? fx['costExpenses'] : const []),
          ('pharmacy_suppliers', [for (final x in fx['suppliers'] as List) state.startsWith('im_') && (x as Map)['name'] == 'Sample Store' ? {...x, 'impMap': fx['impMap']} : x]),
          ('pharmacy_ledger', [...fx['ledger'] as List, if (state.startsWith('xf_')) ...fx['xferLedger'] as List, if (state.startsWith('ex_') || state.startsWith('sm_')) ...fx['expLedger'] as List, if (state.startsWith('sm_')) ...fx['xferLedger'] as List, if (state.startsWith('sm_fin_')) ...fx['finLedger'] as List]),
        ]) {
          for (final e in byId(docs as Object).entries) {
            server.put(c, e.key, Map.of(e.value));
          }
        }
        currentWriter = FakeWriter(server);
        final app = TestState(db, server: server, writer: currentWriter, images: state == 'it_added' ? _MemImages() : null);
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

/// Pictures kept on this phone only: nothing is downloaded in a shot.
class _MemImages extends ImageStore {
  _MemImages() : super(Directory.systemTemp);
  final kept = <String, Uint8List>{};
  @override
  Future<void> put(String img, Uint8List bytes) async => kept[img] = bytes;
  @override
  Future<Uint8List?> load(String img) async => kept[img];
}
