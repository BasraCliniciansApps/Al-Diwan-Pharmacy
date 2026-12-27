// Saved role first, checked again in the background.
import 'dart:async';
import 'dart:convert';

import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/ui/app_state.dart';
import 'package:diwan_next/ui/startup_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  group('session', () {
    late LocalDb db;
    late FakeRemote remote;
    late FakeAuth auth;
    late AppState state;

    Future<void> wait() => Future<void>.delayed(const Duration(milliseconds: 150));

    setUp(() async {
      db = await tempDb();
      remote = FakeRemote()..usersGate = Completer<void>();
      auth = FakeAuth();
      state = AppState(db: db, remote: remote, auth: auth)..start();
      await db.commit(meta: {
        'uid': 'u1',
        'role': jsonEncode({'uid': 'u1', 'name': 'موظف', 'perms': {'stockView': true}, 'active': true}),
      });
    });

    tearDown(() async {
      state.dispose();
      await wait();
      await db.close();
    });

    test('a saved role opens at once, and a disabled account is still signed out and wiped', () async {
      remote.put('pharmacy_users', 'u1', {'name': 'موظف', 'active': false, 'perms': {'stockView': true}});
      await auth.signIn('', '');
      // a loaded runner may need longer; the server stays gated either way
      for (var i = 0; i < 40 && (state.role == null || state.booting); i++) {
        await wait();
      }
      expect(state.role?.name, 'موظف', reason: 'the server has not answered yet');
      expect(state.booting, isFalse);

      remote.usersGate!.complete();
      // a loaded runner may need longer than one wait; the outcome is the same
      for (var i = 0; i < 40 && (state.role != null || state.loginError == null); i++) {
        await wait();
      }
      await wait();
      expect(state.role, isNull);
      expect(await db.getMeta('uid'), isNull);
      expect(await db.getMeta('role'), isNull);
      expect(await db.rawJson(), isEmpty);
      expect(state.loginError, 'هذا الحساب معطّل. راجع المدير.');
    });

    test('a slow answer after logout changes nothing', () async {
      remote.put('pharmacy_users', 'u1', {'name': 'موظف', 'active': true, 'perms': {'stockView': true, 'sell': true}});
      await auth.signIn('', '');
      await wait();
      await state.logout();
      remote.usersGate!.complete();
      await wait();
      expect(state.role, isNull);
      expect(await db.getMeta('role'), isNull);
    });
  });

  testWidgets('startup failure shows the Arabic screen with the raw error', (tester) async {
    await tester.pumpWidget(const StartupError('DatabaseException(open_failed)'));
    expect(find.text('تعذّر تشغيل التطبيق'), findsOneWidget);
    expect(find.text('DatabaseException(open_failed)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
