// «المصروفات» on the screen: a month added, changed and deleted; a category
// added; nothing written while the server refuses.
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/ui/app.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(loadAppFonts);

  Future<void> settle(WidgetTester t, [int rounds = 6]) async {
    for (var i = 0; i < rounds; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> key(WidgetTester t, String k) async {
    final f = find.byKey(Key(k));
    expect(f, findsOneWidget, reason: k);
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await settle(t);
  }

  Future<void> type(WidgetTester t, String k, String text) async {
    await t.enterText(find.descendant(of: find.byKey(Key(k)), matching: find.byType(EditableText), matchRoot: true).first, text);
    await settle(t, 2);
  }

  testWidgets('a month added, changed, deleted; a category added', (t) async {
    t.view.physicalSize = const Size(1080, 2160);
    t.view.devicePixelRatio = 2.7;
    addTearDown(t.view.reset);
    final db = (await t.runAsync(() => tempDb(noIsolate: true)))!;
    final server = FakeRemote();
    final d = sampleData();
    final writer = FakeWriter(server);
    final state = TestState(db, server: server, writer: writer);
    state.seed(Role.owner(ownerUid), pub: d.pub, stock: d.stock, cost: d.cost);
    await t.pumpWidget(DiwanApp(state));
    await settle(t);
    await t.runAsync(() => state.outbox.setSelling(true));
    Map<String, dynamic> docs() => server.col('pharmacy_expenses');

    await key(t, 'tile-exp');
    await key(t, 'ex-cat-إيجار');
    await key(t, 'ex-new');

    // no amount: nothing sent
    await key(t, 'ex-f-save');
    expect(find.text('أدخل مبلغاً صحيحاً'), findsOneWidget);
    await key(t, 'alert-ok');
    expect(writer.calls, 0);

    // no connection: kept on the phone and shown at once
    writer.mode = Mode.offline;
    await type(t, 'ex-f-amount', '750,000');
    await key(t, 'ex-f-save');
    expect(docs(), isEmpty);
    expect(find.text('750,000'), findsWidgets);
    expect(find.text('محفوظ على التلفون وبانتظار الرفع: 1'), findsOneWidget);

    // the connection back: it goes by itself
    writer.mode = Mode.ok;
    await t.runAsync(() => state.expenses.send());
    await settle(t);
    expect(find.byKey(const Key('ex-unsent')), findsNothing);
    expect(docs().length, 1);
    final id = docs().keys.single;
    expect((docs()[id]!['amount'], docs()[id]!['cat'], docs()[id]!['date']), (750000, 'إيجار', '2026-12-01'));
    expect(find.byKey(Key('ex-row-$id')), findsOneWidget);
    expect(find.text('750,000'), findsWidgets);

    await t.tap(find.text('12/2026'));
    await settle(t);
    await type(t, 'ex-f-amount', '800000');
    await key(t, 'ex-f-save');
    expect(docs()[id]!['amount'], 800000);
    expect(docs()[id]!['cat'], 'إيجار');

    await t.tap(find.text('12/2026'));
    await settle(t);
    await key(t, 'ex-f-delete');
    await t.tap(find.text('نعم، احذف'));
    await settle(t);
    expect(docs()[id]!['del'], isTrue);
    expect(find.text('لا توجد مبالغ في هذه السنة.'), findsOneWidget);

    await t.tap(find.byKey(const Key('ex-t-exp')));
    await settle(t);
    await t.drag(find.byKey(const Key('ex-list')), const Offset(0, -2000));
    await settle(t);
    await key(t, 'ex-cat-new');
    await type(t, 'ex-cat-name-input', 'ضيافة');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    await t.drag(find.byKey(const Key('ex-list')), const Offset(0, 500));
    await settle(t);
    expect(find.byKey(const Key('ex-cat-ضيافة'), skipOffstage: false), findsOneWidget);
    expect(await t.runAsync(() => db.getDevice('ex_cats')), '["ضيافة"]');

    await t.pumpWidget(const SizedBox());
    await settle(t, 2);
    state.expenses.close();
  });
}
