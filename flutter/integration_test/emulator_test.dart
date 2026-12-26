// The real app classes against the Firebase emulators (project demo-diwan),
// with the repository's firestore.rules. Run by tool/emulator/run.sh.
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/sale/bill.dart';
import 'package:diwan_next/core/sale/cart.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/firebase_source.dart' show FirebaseAuthSource;
import 'package:diwan_next/data/firestore_source.dart';
import 'package:diwan_next/data/firestore_writer.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:diwan_next/data/remote_source.dart';
import 'package:diwan_next/ui/app_state.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

const host = '10.0.2.2';
const password = 'demo-pass-123';
const sellerUid = 'sellerUid0001';

// ---------- the server, past the rules (emulator admin token) ----------
const _root = 'http://$host:8080/v1/projects/demo-diwan/databases/(default)/documents';

Object? _decode(Map v) {
  if (v.containsKey('integerValue')) return int.parse(v['integerValue'] as String);
  if (v.containsKey('doubleValue')) return v['doubleValue'];
  if (v.containsKey('mapValue')) return _fields(v['mapValue'] as Map);
  if (v.containsKey('arrayValue')) return [for (final x in ((v['arrayValue'] as Map)['values'] as List? ?? const [])) _decode(x as Map)];
  if (v.containsKey('nullValue')) return null;
  return v.values.first;
}

Map<String, dynamic> _fields(Map m) => {for (final e in ((m['fields'] as Map?) ?? const {}).entries) '${e.key}': _decode(e.value as Map)};

Map<String, dynamic> _encode(Object? v) {
  if (v is bool) return {'booleanValue': v};
  if (v is int) return {'integerValue': '$v'};
  if (v is String) return {'stringValue': v};
  if (v is Map) return {'mapValue': {'fields': {for (final e in v.entries) '${e.key}': _encode(e.value)}}};
  if (v is List) return {'arrayValue': {'values': [for (final x in v) _encode(x)]}};
  return {'nullValue': null};
}

Future<Map<String, dynamic>?> rest(String method, String doc, [Map<String, Object?>? body, String query = '']) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(method, Uri.parse('$_root/$doc$query'));
    req.headers.set('authorization', 'Bearer owner');
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.add(utf8.encode(jsonEncode({'fields': {for (final e in body.entries) e.key: _encode(e.value)}})));
    }
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw StateError('$method $doc: ${res.statusCode} $text');
    return _fields(jsonDecode(text) as Map);
  } finally {
    client.close();
  }
}

Future<Map<String, dynamic>?> server(String doc) => rest('GET', doc);
Future<int> qtyOf(int id) async => intOf((await server('pharmacy_stock/$id'))!['qty']);
Future<int> looseOf(int id) async => intOf((await server('pharmacy_stock/$id'))!['loose']);

Future<void> until(Future<bool> Function() ok, String what, [Duration limit = const Duration(seconds: 60)]) async {
  final end = DateTime.now().add(limit);
  while (!await ok()) {
    if (DateTime.now().isAfter(end)) fail('timed out: $what');
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
}

// ---------- the app ----------
late LocalDb db;
AppState? current;

/// The real writer; keeps what was sent so a test can send it again.
class Recorder implements CloudWriter {
  final batches = <List<Map<String, dynamic>>>[];
  final _real = FirestoreWriter();
  @override
  Future<void> commit(List<Map<String, dynamic>> writes) {
    batches.add(writes);
    return _real.commit(writes);
  }
}

final sent = Recorder();

AppState newApp() => current = AppState(db: db, remote: FirestoreSource(), auth: FirebaseAuthSource(), writer: sent)..start();

Future<AppState> signIn(String who) async {
  final old = current;
  if (old != null) {
    await old.logout();
    old.dispose();
  }
  final app = newApp();
  await until(() async => !app.booting, 'boot');
  await app.login('$who@demo.invalid', password);
  await until(() async => app.role != null && app.ready && app.products.length >= 40, '$who signed in: ${app.loginError}');
  return app;
}

Bill billOf(AppState app, List<(int, String, num)> lines) {
  final bill = Bill();
  final cart = Cart(bill, app.saleEnv());
  for (final (id, unit, n) in lines) {
    final r = cart.add(id, unit, n);
    expect(r.added, n, reason: 'add $id');
  }
  return bill;
}

Future<Json> sell(AppState app, List<(int, String, num)> lines) async {
  final inv = await app.issue(billOf(app, lines));
  await until(() async => !app.outbox.hasOpFor('${inv['id']}') || app.outbox.ops.any((o) => o.failed), 'sale sent');
  expect(app.outbox.ops.where((o) => o.failed).map((o) => o.error), isEmpty);
  return inv;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await Firebase.initializeApp(options: const FirebaseOptions(apiKey: 'fake-key', appId: '1:1:android:demo', messagingSenderId: '1', projectId: 'demo-diwan'));
    await FirebaseAuth.instance.useAuthEmulator(host, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
    FirestoreSource(); // its constructor replaces the settings: put the host back
    FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: false, host: '$host:8080', sslEnabled: false);
    await FirebaseAuth.instance.signOut();
    expect(Firebase.app().options.projectId, 'demo-diwan');
    await FirebaseAuth.instance.signInWithEmailAndPassword(email: 'owner@demo.invalid', password: password);
    final s = await FirebaseFirestore.instance.doc('pharmacy/sentinel').get(const GetOptions(source: Source.server));
    expect(s.data()?['tag'], 'emulator-ok', reason: 'not talking to the emulator');
    await FirebaseAuth.instance.signOut();
    final file = path.join(await getDatabasesPath(), 'it_${DateTime.now().millisecondsSinceEpoch}.db');
    db = await LocalDb.open(databaseFactory, file);
  });

  test('the switch: only the manager turns it on; off means nothing is written', () async {
    var app = await signIn('seller');
    expect(app.sellingOn, isFalse);
    await expectLater(app.setSelling(true), throwsA(isA<Refused>()));
    await expectLater(app.issue(billOf(app, [(1, 'pack', 1)])), throwsA(isA<Refused>()));
    expect(await qtyOf(1), 50);
    app = await signIn('owner');
    await app.setSelling(true);
    expect(app.sellingOn, isTrue);
  });

  test('every selling role sells; the rules accept the writes', () async {
    for (final (who, uid) in [('owner', 'VrZUN6AMvTPMklvhlZcwKlqJciY2'), ('seller', sellerUid), ('own', 'ownUid0000001'), ('invlist', 'invUid0000001')]) {
      final app = await signIn(who);
      final q1 = await qtyOf(1), q2 = await qtyOf(2) * 10 + await looseOf(2), q3 = await qtyOf(3);
      final inv = await sell(app, [(1, 'pack', 2), (2, 'part', 3), (3, 'pack', 1)]);
      final stored = await server('pharmacy_invoices/${inv['id']}');
      expect(stored?['byUid'], uid, reason: who);
      expect(stored?['total'], inv['total']);
      expect(await qtyOf(1), q1 - 2);
      expect(await qtyOf(2) * 10 + await looseOf(2), q2 - 3);
      expect(await qtyOf(3), q3 - 1);
      expect(await server('pharmacy_moves/${inv['id']}:sale'), isNotNull);
      expect(await server('pharmacy_log/${inv['id']}_1'), isNotNull);
      // the phone's own view follows
      await until(() async => intOf(app.rawStock(1)?['qty']) == q1 - 2, 'own stock');
    }
  });

  test('a disabled account gets nothing', () async {
    await current!.logout();
    current!.dispose();
    final app = newApp();
    await app.login('disabled@demo.invalid', password);
    await until(() async => app.loginError != null, 'refused');
    expect(app.role, isNull);
  });

  test('a seller may not write batches', () async {
    await signIn('seller');
    await expectLater(
      FirestoreWriter().commit([
        {'m': 'update', 'path': 'pharmacy_stock/2', 'data': {'bt': {'2027_03': {'q': 99}}}}
      ]),
      throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')),
    );
  });

  test('15 and 16 products in one sale pass the rules', () async {
    final app = await signIn('seller');
    for (final n in [15, 16]) {
      final ids = [for (var i = 0; i < n; i++) 4 + i];
      final before = [for (final id in ids) await qtyOf(id)];
      final inv = await sell(app, [for (final id in ids) (id, 'pack', 1)]);
      expect([for (final id in ids) await qtyOf(id)], [for (final q in before) q - 1]);
      if (n == 16) {
        expect(await server('pharmacy_moves/${inv['id']}:sale%230'), isNotNull);
        expect(await server('pharmacy_moves/${inv['id']}:sale%231'), isNotNull);
      }
    }
  });

  test('the same batch twice: refused as a whole, stock moved once', () async {
    final app = await signIn('seller');
    final q = await qtyOf(30);
    await FirebaseFirestore.instance.disableNetwork();
    final inv = await app.issue(billOf(app, [(30, 'pack', 2)]));
    final writes = OutboxOp.writesOf(app.outbox.ops.single.chunks.single);
    await FirebaseFirestore.instance.enableNetwork();
    await until(() async {
      await app.outbox.pump().timeout(const Duration(seconds: 5), onTimeout: () {});
      return !app.outbox.hasOpFor('${inv['id']}');
    }, 'sent');
    expect(await qtyOf(30), q - 2);
    await expectLater(FirestoreWriter().commit(writes), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    expect(await qtyOf(30), q - 2);
  });

  test('sold offline, app restarted, reconnected: applied exactly once', () async {
    var app = await signIn('seller');
    final q = await qtyOf(31);
    await FirebaseFirestore.instance.disableNetwork();
    final inv = await app.issue(billOf(app, [(31, 'pack', 3)]));
    expect(app.outbox.pendingCount, 1);
    expect(intOf(app.rawStock(31)?['qty']), q - 3, reason: 'unsent sale counted');
    app.dispose();
    app = newApp();
    await until(() async => app.role != null && app.ready, 'reopened offline');
    expect(app.outbox.pendingCount, 1);
    expect(intOf(app.rawStock(31)?['qty']), q - 3);
    await FirebaseFirestore.instance.enableNetwork();
    await until(() async {
      await app.outbox.pump().timeout(const Duration(seconds: 5), onTimeout: () {});
      return app.outbox.pendingCount == 0;
    }, 'sent after reconnect');
    expect(await qtyOf(31), q - 3);
    expect(await server('pharmacy_invoices/${inv['id']}'), isNotNull);
    await until(() async => intOf(app.rawStock(31)?['qty']) == q - 3, 'counted once on the phone');
  });

  test('the right to sell is revoked: the sale fails and changes nothing', () async {
    final app = await signIn('seller');
    final q = await qtyOf(32);
    final bill = billOf(app, [(32, 'pack', 1)]);
    const user = {'name': 'بائع', 'ord': 2, 'active': true};
    await rest('PATCH', 'pharmacy_users/$sellerUid', {...user, 'perms': {'sell': false}});
    // refused while the phone still waits: said so, not «issued»
    await app.issue(bill).then<void>((_) {}, onError: (Object e) => expect(e, isA<SaleNotSynced>()));
    await until(() async => app.outbox.ops.any((o) => o.failed), 'failed');
    final id = app.outbox.ops.single.inv;
    expect(app.outbox.ops.single.error, 'permission-denied');
    expect(await qtyOf(32), q);
    expect(await server('pharmacy_invoices/$id'), isNull);
    expect(await app.outbox.discard(app.outbox.ops.single.seq, user: sellerUid, owner: false), DiscardState.none);
    await rest('PATCH', 'pharmacy_users/$sellerUid', {...user, 'perms': {'sell': true, 'cancelOwn': true}});
  });

  test('cancel returns the stock once', () async {
    for (final who in ['seller', 'owner']) {
      final app = await signIn(who);
      final q1 = await qtyOf(1), q2 = await qtyOf(2) * 10 + await looseOf(2);
      final inv = await sell(app, [(1, 'pack', 4), (2, 'part', 5)]);
      final id = '${inv['id']}';
      expect(await app.cancelInvoice(id), 'أُلغيت الفاتورة');
      await until(() async => !app.outbox.hasOpFor(id), 'cancel sent');
      await expectLater(app.cancelInvoice(id), throwsA(isA<Refused>()));
      // the rules refuse the same cancel batch a second time
      final again = sent.batches.lastWhere((b) => b.any((w) => w['path'] == 'pharmacy_moves/$id:cancel'));
      await expectLater(FirestoreWriter().commit(again), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
      expect(await qtyOf(1), q1);
      expect(await qtyOf(2) * 10 + await looseOf(2), q2);
      expect((await server('pharmacy_invoices/$id'))?['cancelled'], true);
      expect(await server('pharmacy_moves/$id:cancel'), isNotNull);
      // the manager's sale and cancel keep the batches equal to the quantity
      if (who == 'owner') {
        final bt = (await server('pharmacy_stock/2'))!['bt'] as Map;
        expect(bt.values.fold<int>(0, (s, b) => s + intOf((b as Map)['q']) * 10 + intOf(b['l'])), q2);
      }
    }
  });

  // Together with tool/emulator/roundtrip.js, which drives the real web app.
  test('round trip with the web app', () async {
    final app = await signIn('owner');
    Future<void> say(String step, Map<String, Object?> data) async => rest('PATCH', 'rt_signal/$step', data);
    Future<Map<String, dynamic>> hear(String step) async {
      Map<String, dynamic>? d;
      await until(() async => (d = await server('rt_signal/$step')) != null, 'web step $step', const Duration(minutes: 4));
      return d!;
    }

    Future<void> mirrors(Map<String, dynamic> stock) async {
      for (final e in stock.entries) {
        final id = int.parse(e.key);
        final want = e.value as Map;
        await until(() async => intOf(app.rawStock(id)?['qty']) == want['qty'] && intOf(app.rawStock(id)?['loose']) == want['loose'], 'the phone sees stock $id = $want, has ${app.rawStock(id)}');
      }
    }

    // 1: two sales from the phone
    final a = await sell(app, [(1, 'pack', 2), (2, 'part', 4)]);
    final b = await sell(app, [(3, 'pack', 2), (33, 'pack', 3)]);
    await say('flutter1', {'a': '${a['id']}', 'b': '${b['id']}', 'totalA': a['total'] as int, 'totalB': b['total'] as int});
    // 2: the web cancelled a, edited b and sold c
    final w = await hear('web1');
    await mirrors((w['stock'] as Map).cast<String, dynamic>());
    final c = '${w['c']}';
    await app.invoices.refresh();
    await until(() async => app.invoices.list.any((i) => i['id'] == c), 'web invoice shown');
    await until(() async => app.invoices.list.any((i) => i['id'] == a['id'] && i['cancelled'] == true), 'web cancel shown');
    // 3: the phone cancels the web's invoice
    await app.cancelInvoice(c);
    await until(() async => !app.outbox.hasOpFor(c), 'cancel sent');
    await say('flutter2', {'ok': true});
    final w2 = await hear('web2');
    await mirrors((w2['stock'] as Map).cast<String, dynamic>());
    // 4: alternating sales of one item
    for (var i = 0; i < 2; i++) {
      await sell(app, [(34, 'pack', 1)]);
      await say('alt_flutter$i', {'ok': true});
      final r = await hear('alt_web$i');
      await mirrors((r['stock'] as Map).cast<String, dynamic>());
    }
    expect(await qtyOf(34), 26);
    await say('done', {'ok': true});
  }, timeout: const Timeout(Duration(minutes: 12)));
}
