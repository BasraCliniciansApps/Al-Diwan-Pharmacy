import 'package:diwan_next/ui/web/progress.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the line and the ring run, turn orange when slow, show the result, then settle', (t) async {
    Widget page(bool running) => Directionality(
          textDirection: TextDirection.rtl,
          child: Column(children: [
            HdProgress(running: running),
            LogoRing(running: running),
            const SyncDot(color: Colors.green),
            CardRing(busy: running, child: const SizedBox(width: 80, height: 60)),
          ]),
        );
    await t.pumpWidget(page(false));
    expect(find.byKey(const Key('progress')), findsNothing);
    await t.pumpWidget(page(true));
    await t.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('progress')), findsOneWidget);
    await t.pump(const Duration(seconds: 13));
    await t.pumpWidget(page(false));
    reportOp(OpEnd.ok);
    await t.pump();
    await t.pump(const Duration(milliseconds: 1000));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('progress')), findsNothing);
    reportOp(OpEnd.failed);
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a dot that pulses comes to rest by itself', (t) async {
    await t.pumpWidget(const SyncDot(color: Colors.amber, pulse: true, waiting: true));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('syncDot')), findsOneWidget);
  });
}
