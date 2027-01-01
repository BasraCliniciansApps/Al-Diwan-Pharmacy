// The real app classes against the Firebase emulators (project demo-diwan),
// with the repository's firestore.rules. Run by tool/emulator/run.sh.
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:diwan_next/core/missed.dart';
import 'package:diwan_next/core/purchase_entry.dart';
import 'package:diwan_next/core/customers.dart';
import 'package:diwan_next/core/js.dart';
import 'package:diwan_next/core/list_edits.dart';
import 'package:diwan_next/core/list_pay.dart';
import 'package:diwan_next/core/new_item.dart';
import 'package:diwan_next/core/print/document.dart';
import 'package:diwan_next/core/print/escpos.dart';
import 'package:diwan_next/core/purchases.dart';
import 'package:diwan_next/core/roles.dart';
import 'package:diwan_next/core/supplier_pay.dart';
import 'package:diwan_next/ui/print/job.dart';
import 'package:diwan_next/core/sale/bill.dart';
import 'package:diwan_next/core/sale/cart.dart';
import 'package:diwan_next/core/sale/writes.dart';
import 'package:diwan_next/core/stock_edit.dart';
import 'package:diwan_next/data/cloud_writer.dart';
import 'package:diwan_next/data/firebase_source.dart' show FirebaseAuthSource;
import 'package:diwan_next/data/firestore_source.dart';
import 'package:diwan_next/data/firestore_writer.dart';
import 'package:diwan_next/data/item_delete.dart';
import 'package:diwan_next/data/invoice_delete.dart';
import 'package:diwan_next/data/invoice_repo.dart';
import 'package:diwan_next/data/list_pay.dart';
import 'package:diwan_next/data/local_db.dart';
import 'package:diwan_next/data/outbox.dart';
import 'package:diwan_next/data/purchase_repo.dart';
import 'package:diwan_next/data/supplier_pay.dart';
import 'package:diwan_next/data/remote_source.dart';
import 'package:diwan_next/ui/app_state.dart';
import 'package:diwan_next/ui/selling.dart';
import 'package:diwan_next/ui/stock_changes.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

const host = '10.0.2.2';
const password = 'demo-pass-123';
const sellerUid = 'sellerUid0001';

/// Print render times, reported by the web side with the other timings.
final printTimes = <String, int>{};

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
  if (v is DateTime) return {'timestampValue': v.toUtc().toIso8601String()};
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
  final watch = Stopwatch()..start();
  while (!await ok()) {
    if (watch.elapsed > limit) fail('timed out after ${watch.elapsedMilliseconds} ms: $what');
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  // ignore: avoid_print
  print('STEP $what: ${watch.elapsedMilliseconds} ms');
}

// ---------- the app ----------
late LocalDb db;
AppState? current;

/// The real read side, which can lose the network after some pages.
class Flaky extends FirestoreSource {
  int? pagesLeft;
  @override
  Future<List<RemoteDoc>> fetchPage(String collection, String? afterId, int limit) {
    if (collection == 'pharmacy_invoices' && pagesLeft != null && (pagesLeft = pagesLeft! - 1) < 0) throw RemoteError('unavailable');
    return super.fetchPage(collection, afterId, limit);
  }
}

/// The real writer; keeps what was sent so a test can send it again.
class Recorder implements CloudWriter {
  @override
  Future<Json> commitShared(Role by, String field, Json changes) => _real.commitShared(by, field, changes);
  @override
  Future<void> commitNoRound(Role by, int pid, bool on, int mt) => _real.commitNoRound(by, pid, on, mt);
  @override
  Future<void> commitMissed(Role by, Json request) => _real.commitMissed(by, request);
  @override
  Future<void> commitInvoiceDelete(Role by, String invId, Json marks) => _real.commitInvoiceDelete(by, invId, marks);
  @override
  Future<void> commitItemDelete(Role by, int pid, Json entry, Json log, String logId) => _real.commitItemDelete(by, pid, entry, log, logId);
  @override
  Future<bool> commitExpense(Role by, Json expense) => _real.commitExpense(by, expense);
  @override
  Future<bool> commitSupplierPay(Role by, Json pay) => _real.commitSupplierPay(by, pay);
  @override
  Future<ListPayOutcome> commitListPay(Role by, Json pay, Map<String, double> linked) => _real.commitListPay(by, pay, linked);
  @override
  Future<void> commitListChange(Role by, String listId, List<String> reads, ListPlan plan) => _real.commitListChange(by, listId, reads, plan);
  @override
  Future<PayResult> commitPayment(String invId, Json pay) => offline ? Future.error(RemoteError('unavailable')) : _real.commitPayment(invId, pay);
  @override
  Future<void> commitPurchase(Role by, List<String> reads, EditPlan plan) async {
    await _real.commitPurchase(by, reads, plan);
    if (loseAnswer) throw RemoteError('unavailable');
  }

  @override
  Future<void> commitEdit(List<String> reads, EditPlan plan) async {
    await _real.commitEdit(reads, (docs) {
      final writes = plan(docs);
      edits.add(writes);
      return writes;
    });
    if (loseAnswer) throw RemoteError('unavailable');
  }

  /// Simulates a lost network for payments.
  bool offline = false;
  final batches = <List<Map<String, dynamic>>>[];
  final _real = FirestoreWriter();

  /// What each edit transaction wrote.
  final edits = <List<Map<String, dynamic>>>[];

  /// Batches fail as without a network / arrive but the answer is lost.
  bool stuck = false, loseAnswer = false;
  @override
  Future<void> commit(List<Map<String, dynamic>> writes) async {
    if (stuck) throw RemoteError('unavailable');
    batches.add(writes);
    await _real.commit(writes);
    if (loseAnswer) throw RemoteError('unavailable');
  }
}

final sent = Recorder();

AppState newApp({RemoteSource? remote}) => current = AppState(db: db, remote: remote ?? FirestoreSource(), auth: FirebaseAuthSource(), writer: sent, project: 'demo-diwan')..start();

/// Sells [n] of item [id] on credit, [paid] received now.
Future<Json> sellOnCredit(AppState app, int id, int n, String paid, String customer) async {
  final bill = billOf(app, [(id, 'pack', n)])
    ..paid = paid
    ..customer = customer;
  final inv = await app.issue(bill);
  await until(() async => !app.outbox.hasOpFor('${inv['id']}'), 'credit sale sent');
  return inv;
}

Json viewOf(AppState app, String id) => app.invoiceView.firstWhere((i) => i['id'] == id);
Future<void> history(AppState app) => until(() async => app.invoices.complete, 'history complete');

Future<String> payOn(AppState app, String id, num amount) async {
  final r = await app.pay('x', [(invoice: viewOf(app, id), take: amount.toDouble())]);
  return r.message;
}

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
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('shared invoice settings and «مستثناة من التسوية»: the manager under the real rules, a seller refused', () async {
    var app = await signIn('owner');
    await app.setSelling(true);
    addTearDown(() => rest('PATCH', 'pharmacy/metadata', {}, '?updateMask.fieldPaths=invMeta&updateMask.fieldPaths=scan'));
    // nothing saved by the web yet: nothing is written
    await expectLater(app.saveSetting('scan', {'posCount': true}), throwsA(isA<Refused>()));
    expect((await server('pharmacy/metadata'))!.containsKey('scan'), isFalse);
    await rest('PATCH', 'pharmacy/metadata', {'invMeta': {'addr': 'قديم', 'foot': 'سطر'}, 'scan': {'posCount': false, 'other': 7}}, '?updateMask.fieldPaths=invMeta&updateMask.fieldPaths=scan');
    await app.saveSetting('invMeta', {'addr': 'جديد'});
    await app.saveSetting('scan', {'posCount': true});
    var doc = (await server('pharmacy/metadata'))!;
    expect(doc['invMeta'], {'addr': 'جديد', 'foot': 'سطر'});
    expect(doc['scan'], {'posCount': true, 'other': 7});
    expect(doc['lowStockThreshold'], 2);

    await app.setNoRound(3, true);
    var item = (await server('pharmacy_products/3'))!;
    expect(item['noRound'], true);
    expect(item['_su'], isNotNull);
    await app.setNoRound(3, false);
    item = (await server('pharmacy_products/3'))!;
    expect(item.containsKey('noRound'), isFalse);

    // the rules themselves, past the app's own check
    app = await signIn('seller');
    final refused = throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied'));
    await expectLater(FirestoreWriter().commitShared(Role.owner(ownerUid), 'invMeta', {'addr': 'x'}), refused);
    await expectLater(FirestoreWriter().commitNoRound(Role.owner(ownerUid), 3, true, 1), refused);
    doc = (await server('pharmacy/metadata'))!;
    expect((doc['invMeta'] as Map)['addr'], 'جديد');
    expect((await server('pharmacy_products/3'))!.containsKey('noRound'), isFalse);
  }, timeout: const Timeout(Duration(minutes: 3)));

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
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('«لم تجد المادة؟»: a seller and the manager create one request each, never two', () async {
    for (final (who, id) in [('seller', 'fmit00000001'), ('owner', 'fmit00000002')]) {
      final app = await signIn(who);
      final record = buildMissed(id: id, pid: null, item: 'مادة تجريبية', alt: 'none', reason: 'never', qty: 1, rx: false, doctor: '', customer: '', phone: '', date: '2026-12-26', now: DateTime.utc(2026, 12, 26), by: who);
      await FirestoreWriter().commitMissed(app.role!, record);
      if (who == 'owner') {
        await FirestoreWriter().commitMissed(app.role!, {...record, 'item': 'غيرها'});
        expect((await server('pharmacy_missed/$id'))?['item'], 'مادة تجريبية');
      } else {
        await expectLater(FirestoreWriter().commitMissed(app.role!, record), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a disabled account gets nothing', () async {
    await current!.logout();
    current!.dispose();
    final app = newApp();
    await app.login('disabled@demo.invalid', password);
    await until(() async => app.loginError != null, 'refused');
    expect(app.role, isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('a seller may not write batches', () async {
    await signIn('seller');
    await expectLater(
      FirestoreWriter().commit([
        {'m': 'update', 'path': 'pharmacy_stock/2', 'data': {'bt': {'2027_03': {'q': 99}}}}
      ]),
      throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')),
    );
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('15 and 16 products in one sale pass the rules', () async {
    final app = await signIn('seller');
    for (final n in [15, 16]) {
      final ids = [for (var i = 0; i < n; i++) 4 + i];
      final before = [for (final id in ids) await qtyOf(id)];
      final watch = Stopwatch()..start();
      final inv = await sell(app, [for (final id in ids) (id, 'pack', 1)]);
      // ignore: avoid_print
      print('$n products sold in ${watch.elapsedMilliseconds} ms');
      expect([for (final id in ids) await qtyOf(id)], [for (final q in before) q - 1]);
      if (n == 16) {
        expect(await server('pharmacy_moves/${inv['id']}:sale%230'), isNotNull);
        expect(await server('pharmacy_moves/${inv['id']}:sale%231'), isNotNull);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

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
  }, timeout: const Timeout(Duration(minutes: 3)));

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
    try {
      await until(() async => intOf(app.rawStock(31)?['qty']) == q - 3, 'counted once on the phone');
    } catch (_) {
      // say which copy of the stock is off
      // ignore: avoid_print
      print('DIAG item 31 before=$q phone=${app.rawStock(31)?['qty']} cache=${app.engine.stock['31']?['qty']} server=${await qtyOf(31)} pending=${app.outbox.pendingCount}');
      rethrow;
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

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
  }, timeout: const Timeout(Duration(minutes: 3)));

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
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('«حذف نهائي»: the manager hides a cancelled invoice; a live one and another\'s are refused', () async {
    var app = await signIn('seller');
    final inv = await sell(app, [(3, 'pack', 1)]);
    final id = '${inv['id']}';
    Future<void> wipe(Role by) => deleteCancelledInvoice(writer: sent, enabled: () => true, by: by, invoice: {...inv, 'id': id, 'cancelled': true}, now: DateTime.now(), actor: 'test');
    app = await signIn('owner');
    // still live on the server: the fresh copy decides, not the one passed in
    await expectLater(wipe(app.role!), throwsA(isA<RemoteError>()));
    expect((await server('pharmacy_invoices/$id'))!['deleted'], isNull);
    await history(app);
    await until(() async => app.invoiceView.any((i) => i['id'] == id), 'listed');
    expect(await app.cancelInvoice(id), 'أُلغيت الفاتورة');
    await until(() async => !app.outbox.hasOpFor(id), 'cancel sent');
    // a seller without «حذف الفواتير» is refused before anything is sent
    final other = await signIn('seller');
    await expectLater(wipe(other.role!), throwsA(isA<StateError>()));
    app = await signIn('owner');
    await wipe(app.role!);
    expect((await server('pharmacy_invoices/$id'))!['deleted'], true);
    expect((await server('pharmacy_trash/invoice_$id'))!['kind'], 'invoice');
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('«حذف نهائي» by a seller without «stockEdit»: the rules take the marks, the copy stays on the phone', () async {
    final user = (await server('pharmacy_users/$sellerUid'))!;
    await rest('PATCH', 'pharmacy_users/$sellerUid', {...user, 'perms': {'sell': true, 'cancelOwn': true, 'deleteOwn': true}});
    addTearDown(() => rest('PATCH', 'pharmacy_users/$sellerUid', user));
    final app = await signIn('seller');
    final inv = await sell(app, [(3, 'pack', 1)]);
    final id = '${inv['id']}';
    // no «الزبائن», so no full history: the own invoice is among the recent ones
    await until(() async => app.invoiceView.any((i) => i['id'] == id), 'listed');
    expect(await app.cancelInvoice(id), 'أُلغيت الفاتورة');
    await until(() async => !app.outbox.hasOpFor(id), 'cancel sent');
    await until(() async => app.invoiceView.any((i) => i['id'] == id && i['cancelled'] == true), 'cancelled here');
    await app.deleteInvoice(app.invoiceView.firstWhere((i) => i['id'] == id));
    expect((await server('pharmacy_invoices/$id'))!['deleted'], true);
    expect(await server('pharmacy_trash/invoice_$id'), isNull);
    expect(await app.db.getDevice('trash'), contains('invoice_$id'));
  }, timeout: const Timeout(Duration(minutes: 3)));

  // ---- debt payments ----
  Map<String, Object?> payRecord(String pid, int amount) => {'pid': pid, 'at': '2026-12-26', 'amount': amount, 'by': 'المدير', 'byUid': 'x'};

  test('a down payment stored as text: paying 2000 gives the number 7000, once per pid', () async {
    final app = await signIn('owner');
    await history(app);
    // the real listener confirms from the server, even with nothing new to send
    await until(() async => app.invoices.synced, 'synced');
    final inv = await sellOnCredit(app, 35, 10, '5000', 'زبون الدفعات');
    final id = '${inv['id']}';
    expect((await server('pharmacy_invoices/$id'))!['paid'], 5000);
    // as invoices issued before v1273 have it
    await rest('PATCH', 'pharmacy_invoices/$id', {'paid': '5000'}, '?updateMask.fieldPaths=paid');
    await until(() async => app.invoiceView.any((i) => i['id'] == id), 'listed');
    expect(await payOn(app, id, 2000), 'تم تسجيل الدفعة');
    var doc = (await server('pharmacy_invoices/$id'))!;
    expect(doc['paid'], 7000);
    expect((doc['payments'] as List), hasLength(1));
    expect(invRemaining(viewOf(app, id)), 3000);
    // the same pid again, then a new one sent twice at once
    final first = ((doc['payments'] as List).single as Map).cast<String, dynamic>();
    final writer = FirestoreWriter();
    expect((await writer.commitPayment(id, first)).outcome, PayOutcome.duplicate);
    final two = payRecord('pid-concurrent', 500);
    final both = await Future.wait([writer.commitPayment(id, two), writer.commitPayment(id, two)]);
    expect(both.map((r) => r.outcome).toSet(), {PayOutcome.applied, PayOutcome.duplicate});
    doc = (await server('pharmacy_invoices/$id'))!;
    expect(doc['paid'], 7500);
    expect((doc['payments'] as List), hasLength(2));
    expect((await writer.commitPayment('nosuchinvoice', payRecord('p', 1))).outcome, PayOutcome.missing);
    expect(await server('pharmacy_invoices/nosuchinvoice'), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('«الزبائن» alone pays another user\'s invoice; a seller without it is refused', () async {
    var app = await signIn('owner');
    final id = '${(await sellOnCredit(app, 35, 2, '0', 'زبون المحاسب'))['id']}';
    app = await signIn('seller');
    await expectLater(FirestoreWriter().commitPayment(id, payRecord('by-seller', 100)), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    expect((await server('pharmacy_invoices/$id'))!['paid'], 0);
    // no products to wait for: this account sees customers only
    await current!.logout();
    current!.dispose();
    app = newApp();
    await app.login('cashier@demo.invalid', password);
    await until(() async => app.role != null && app.invoices.complete, 'cashier: ${app.loginError}');
    await until(() async => app.invoiceView.any((i) => i['id'] == id), 'sees it');
    // the switch stays with the phone
    expect(await payOn(app, id, 800), 'تم تسجيل الدفعة');
    expect((await server('pharmacy_invoices/$id'))!['paid'], 800);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('cancelled before the payment is sent: nothing written', () async {
    final app = await signIn('owner');
    await history(app);
    final id = '${(await sellOnCredit(app, 35, 1, '0', 'زبون ملغى'))['id']}';
    await until(() async => app.invoiceView.any((i) => i['id'] == id), 'listed');
    final part = (invoice: viewOf(app, id), take: 100.0);
    await rest('PATCH', 'pharmacy_invoices/$id', {'cancelled': true}, '?updateMask.fieldPaths=cancelled');
    final r = await app.pay('x', [part]);
    expect(r.failed, isTrue);
    expect(r.message, contains('أُلغيت'));
    final doc = (await server('pharmacy_invoices/$id'))!;
    expect(doc['paid'], 0);
    expect(doc['payments'], anyOf(isNull, isEmpty));
    expect(await app.outbox.discard(app.outbox.ops.single.seq, user: app.role!.uid, owner: true), DiscardState.none);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('no network: the real transaction fails as something to retry', () async {
    final dead = await Firebase.initializeApp(name: 'dead', options: const FirebaseOptions(apiKey: 'fake-key', appId: '1:1:android:demo', messagingSenderId: '1', projectId: 'demo-diwan'));
    final store = FirebaseFirestore.instanceFor(app: dead)..settings = const Settings(persistenceEnabled: false, host: '$host:9', sslEnabled: false);
    Object? error;
    try {
      await FirestoreWriter(store).commitPayment('whatever', payRecord('p', 1));
    } catch (e) {
      error = e;
    }
    expect(error, isA<RemoteError>());
    // the outbox waits on these and marks anything else as refused
    expect(['unavailable', 'deadline-exceeded', 'unknown', 'timeout', 'aborted', 'cancelled', 'internal'], contains((error! as RemoteError).code));
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('paid offline, app killed, restarted, reconnected: applied once', () async {
    var app = await signIn('owner');
    await history(app);
    final id = '${(await sellOnCredit(app, 35, 3, '1000', 'زبون بلا شبكة'))['id']}';
    await until(() async => app.invoiceView.any((i) => i['id'] == id), 'listed');
    sent.offline = true;
    expect(await payOn(app, id, 500), 'حُفظت على الهاتف وستُرسل عند توفر الاتصال');
    expect((await server('pharmacy_invoices/$id'))!['paid'], 1000);
    app.dispose();
    app = newApp();
    await until(() async => app.role != null && app.ready && app.invoiceView.any((i) => i['id'] == id), 'reopened');
    expect(invRemaining(viewOf(app, id)), 1500, reason: 'the unsent payment shows');
    sent.offline = false;
    await until(() async {
      await app.outbox.pump().timeout(const Duration(seconds: 5), onTimeout: () {});
      return app.outbox.pendingCount == 0;
    }, 'sent after reconnect');
    final doc = (await server('pharmacy_invoices/$id'))!;
    expect(doc['paid'], 1500);
    expect((doc['payments'] as List), hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('history over 400 invoices: interrupted, resumed; an old invoice paid while closed appears', () async {
    await current!.logout();
    current!.dispose();
    final flaky = Flaky()..pagesLeft = 1;
    var app = newApp(remote: flaky);
    await app.login('owner@demo.invalid', password);
    await until(() async => app.role != null && app.invoices.offline, 'interrupted');
    expect(app.invoices.complete, isFalse);
    expect(app.payBlock, isNotNull);
    app.dispose();
    app = newApp();
    await history(app);
    expect(app.invoiceView.length, greaterThan(450));
    expect(invRemaining(viewOf(app, 'old1000')), 3000);
    app.dispose();
    // another device collects on the oldest one while this phone is closed
    final writer = FirestoreWriter();
    expect((await writer.commitPayment('old1000', payRecord('while-closed', 1000))).outcome, PayOutcome.applied);
    app = newApp();
    await until(() async => app.role != null && app.invoiceView.any((i) => i['id'] == 'old1000' && invRemaining(i) == 2000), 'seen by delta');
  }, timeout: const Timeout(Duration(minutes: 4)));

  // The bundled fonts and logo as the phone paints them; no network is used.
  test('printing on the phone: receipt, A4, statement and the PDF', () async {
    Json sample(int n, {bool cancelled = false}) => {
          'id': 'p$n', 'no': 'INV-1ABC-0042', 'issued': true, 'cancelled': cancelled, 'customer': 'زبون تجريبي', 'date': '2026-12-26', 'paid': 1000,
          'items': [for (var i = 0; i < n; i++) {'name': i.isEven ? 'Sample item with a long English name 500mg Tablets $i' : 'مستحضر تجريبي باسم طويل جداً للأطفال $i', 'qty': 2, 'price': 1500, 'exp': '2027-03'}],
        };
    const meta = InvMeta(addr: 'البصرة - شارع تجريبي', phone: '0700 000 0000', lic: '12345');
    for (final n in [2, 60]) {
      for (final width in [576, 384]) {
        final w = Stopwatch()..start();
        final r = await renderReceipt(sample(n), meta, (_) => null, width: width, now: DateTime(2026, 12, 26, 12));
        printTimes['receipt_${n}_$width'] = w.elapsedMilliseconds;
        expect(r.clipped, isEmpty);
        expect(r.raster.width, width);
        expect(r.raster.rgba.where((v) => v != 0 && v != 255), isEmpty);
      }
      final w = Stopwatch()..start();
      final a4 = await renderInvoice(sample(n, cancelled: n == 2), meta, (_) => null, a4: true, width: 576, now: DateTime(2026, 12, 26, 12));
      printTimes['a4_$n'] = w.elapsedMilliseconds;
      final pdf = await a4.pdf();
      printTimes['a4_${n}_with_pdf'] = w.elapsedMilliseconds;
      expect(a4.clipped, isEmpty);
      expect(a4.pages.length, n == 2 ? 1 : greaterThan(1));
      expect(latin1.decode(pdf.sublist(0, 8)), '%PDF-1.4');
      // the file lands in the one folder other apps may be given
      final platform = PrintPlatform();
      final file = await platform.write('INV/print test', pdf);
      expect(file, endsWith('/share/INV_print test.pdf'));
      expect(File(file).lengthSync(), pdf.length);
      final uri = await const MethodChannel('diwan/print').invokeMethod<String>('check', {'path': file});
      expect(uri, startsWith('content://iq.aldiwan.pharmacy.next.share/share/'));
    }
    // the native printer channel: no printer here, so the answers are refusals
    // (Bluetooth would ask for a permission nobody can tap in this run)
    final long = await renderReceipt(sample(60), meta, (_) => null, width: 576, now: DateTime(2026, 12, 26, 12));
    final w = Stopwatch()..start();
    final bytes = escPos(long.raster.rgba, long.raster.width, long.raster.height);
    printTimes['escpos_60_576'] = w.elapsedMilliseconds;
    final platform = PrintPlatform();
    expect((await platform.printers(Link.usb)).devices, isEmpty);
    await expectLater(platform.send(Link.usb, '1:2', bytes), throwsA(isA<PrinterError>().having((e) => e.code, 'code', anyOf('notfound', 'unsupported'))));
    final statement = await renderStatement(cuGroups([sample(2)]).values.single, meta, today: '2026-12-26');
    expect(statement.clipped, isEmpty);
    expect(statement.pages, hasLength(1));
  }, timeout: const Timeout(Duration(minutes: 5)));

  // Timings on the Android emulator, printed by the web side.
  test('years of history: a sale stays fast on the phone', () async {
    final file = path.join(await getDatabasesPath(), 'perf_${DateTime.now().millisecondsSinceEpoch}.db');
    final store = await LocalDb.open(databaseFactory, file);
    final times = <String, int>{};
    Future<void> time(String name, Future<void> Function() f) async {
      final w = Stopwatch()..start();
      await f();
      times[name] = w.elapsedMilliseconds;
    }

    const n = 5000;
    final batch = store.raw.batch();
    for (var i = 0; i < n; i++) {
      batch.insert('invoices', LocalDb.invoiceRow('h$i', i, {
        'id': 'h$i', 'no': 'INV-1ZZZ-$i', 'issued': true, 'customer': i % 5 == 0 ? 'زبون ${i % 300}' : '', 'date': '2024-01-${'${1 + i % 28}'.padLeft(2, '0')}', 'paid': i % 9 == 0 ? '1000' : '',
        'items': [for (var k = 0; k < 4; k++) {'name': 'Sample item $k', 'qty': 2, 'price': 1500}],
      }));
    }
    await batch.commit(noResult: true);
    final repo = InvoiceRepo(db: store, remote: FirestoreSource(), onChanged: () {});
    await time('firstLoad', repo.reload);
    await time('decodeAllAsBefore', () async {
      for (final row in await store.raw.query('invoices', columns: ['json'])) {
        jsonDecode(row['json'] as String);
      }
    });
    await time('numberLookup', () async => store.raw.query('invoices', columns: ['id'], where: 'no = ?', whereArgs: ['INV-1ZZZ-4999'], limit: 1));
    await time('reloadAfterSale', () async {
      await store.raw.insert('invoices', LocalDb.invoiceRow('new', 1, {'id': 'new', 'no': 'INV-new', 'date': '2026-12-26'}));
      await repo.reload();
    });
    await time('customers', () async => cuGroups(repo.list));
    expect(repo.list, hasLength(n + 1));
    await rest('PATCH', 'rt_signal/perf', {'invoices': n, ...times, ...printTimes});
    await store.close();
    expect(times['reloadAfterSale'], lessThan(1500));
  }, timeout: const Timeout(Duration(minutes: 5)));

  // Together with tool/emulator/roundtrip.js, which drives the real web app.
  // ---- stock changes ----
  Future<void> seen(AppState app, int id) async {
    final qty = await qtyOf(id);
    await until(() async => intOf(app.rawStock(id)?['qty']) == qty, 'the phone sees stock $id');
  }

  Future<bool> receive(AppState app, int id, int q, {String e = '2028-05', int l = 0, int pr = 0}) => app.saveStock(pid: id, type: 'receive', body: {
        'receive': {'q': q, 'l': l, 'e': e, 'pr': pr}
      });
  Future<bool> count(AppState app, int id, List<Json> rows) async {
    await seen(app, id);
    return app.saveStock(pid: id, type: 'count', body: {'rows': rows}, shown: stockMeaning(app.product('$id')!));
  }

  Future<bool> editItem(AppState app, int id, Json edit) => app.saveStock(pid: id, type: 'edit', body: {'edit': edit});

  Future<int> batchUnits(int id, [int sc = 1]) async {
    final bt = (await server('pharmacy_stock/$id'))!['bt'] as Map;
    return bt.values.fold<int>(0, (s, b) => s + intOf((b as Map)['q']) * sc + (sc > 1 ? intOf(b['l']) : 0));
  }

  Future<void> drain(AppState app) => until(() async {
        await app.outbox.pump().timeout(const Duration(seconds: 5), onTimeout: () {});
        return app.outbox.pendingCount == 0;
      }, 'sent: ${app.outbox.ops.map((o) => '${o.kind} ${o.state} ${o.error}').join(', ')}');

  test('stock changes: the rules accept the manager and «stockEdit»', () async {
    for (final (who, id) in [('owner', 21), ('editor', 22)]) {
      final app = await signIn(who);
      if (who == 'owner') await app.setSelling(true);
      expect(app.canEditStock, isTrue, reason: who);
      expect(await receive(app, id, 4), isTrue, reason: who);
      expect(await qtyOf(id), 34);
      expect(await batchUnits(id), 34);
      final first = sent.batches.last;
      final move = first.map((w) => w['path'] as String).firstWhere((p) => p.startsWith('pharmacy_moves/'));
      expect((await server(move))?['kind'], 'count');
      expect(await server('pharmacy_log/${move.split('/')[1]}_$id'), isNotNull);
      // the same batch again is refused as a whole
      await expectLater(FirestoreWriter().commit(first), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
      expect(await qtyOf(id), 34);
      expect(await count(app, id, [{'e': '2027-07', 'q': 12, 'l': 0, 'pr': 0}, {'e': '2028-05', 'q': 3, 'l': 0, 'pr': 1750}]), isTrue);
      expect(await qtyOf(id), 15);
      expect(await batchUnits(id), 15);
      expect(await editItem(app, id, {'price': 1250, 'barcode': '${id}55550000111', 'minQty': 4}), isTrue);
      expect((await server('pharmacy_products/$id'))?['price'], 1250);
      expect((await server('pharmacy_stock/$id'))?['minQty'], 4);
      expect(await server('pharmacy_cost/$id'), isNull);
      // the window on the sale card: a new price and count, then saved again unchanged
      for (final n in [8, 8]) {
        await seen(app, id);
        expect(await app.saveStock(pid: id, type: 'card', body: {'price': 1500, 'rows': [{'e': '2027-07', 'q': n, 'l': 0, 'pr': 0}]}, shown: stockMeaning(app.product('$id')!)), isTrue, reason: '$who card');
        final last = sent.batches.last.map((w) => w['path'] as String).firstWhere((p) => p.startsWith('pharmacy_moves/'));
        expect((await server(last))?['kind'], 'count');
        expect(await qtyOf(id), 8);
        expect(await batchUnits(id), 8);
        expect((await server('pharmacy_products/$id'))?['price'], 1500);
      }
    }
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('stock changes: a seller and «invList» are refused and nothing changes', () async {
    for (final who in ['seller', 'invlist']) {
      final app = await signIn(who);
      expect(app.canEditStock, isFalse, reason: who);
      await expectLater(receive(app, 23, 1), throwsA(isA<Refused>()));
      // and by the rules, with the very writes the app would send
      final pub = (await server('pharmacy_products/23'))!, stock = (await server('pharmacy_stock/23'))!;
      final intents = <Json>[
        {'type': 'receive', 'receive': {'q': 2, 'l': 0, 'e': '2028-05', 'pr': 0}},
        {'type': 'count', 'rows': [{'e': '2027-07', 'q': 7, 'l': 0, 'pr': 0}]},
        {'type': 'edit', 'edit': {'price': 9999, 'minQty': 9}},
      ];
      for (var i = 0; i < intents.length; i++) {
        final chunk = buildStockChunk(pub: pub, stock: stock, intent: {...intents[i], 'pid': 23, 'key': 'cno$who$i', 'ts': '2026-12-26T09:00:00.000Z', 'mt': 1, 'by': who, 'uid': app.role!.uid, 'email': '$who@demo.invalid'});
        await expectLater(FirestoreWriter().commit(chunk.writes), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')), reason: '$who ${intents[i]['type']}');
        if (chunk.move.isNotEmpty) expect(await server(chunk.move), isNull);
      }
      expect(await server('pharmacy_stock/23'), stock);
      expect(await server('pharmacy_products/23'), pub);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('stock changes: a sale and a receive interleaved, and a lost answer', () async {
    final app = await signIn('owner');
    await receive(app, 23, 1);
    await seen(app, 23);
    expect(await batchUnits(23), 31);
    // the received quantity waits; another device sells meanwhile
    sent.stuck = true;
    try {
      expect(await receive(app, 23, 5), isFalse);
      await FirestoreWriter().commit([
        {'m': 'setMerge', 'path': 'pharmacy_stock/23', 'data': {'qty': {r'$inc': -2}, 'bt': {'none': {'q': 28}}}}
      ]);
    } finally {
      sent.stuck = false;
    }
    await drain(app);
    expect(await qtyOf(23), 34);
    expect(await batchUnits(23), 34);
    await seen(app, 23);
    // received and then sold on the phone before either has left it
    sent.stuck = true;
    try {
      expect(await receive(app, 23, 3), isFalse);
      await app.issue(billOf(app, [(23, 'pack', 2)]));
      expect(await qtyOf(23), 34);
    } finally {
      sent.stuck = false;
    }
    await drain(app);
    expect(await qtyOf(23), 35);
    expect(await batchUnits(23), 35);
    await seen(app, 23);
    sent.loseAnswer = true;
    try {
      expect(await receive(app, 23, 4), isFalse);
    } finally {
      sent.loseAnswer = false;
    }
    await drain(app);
    expect(await qtyOf(23), 39, reason: 'not doubled');
    expect(await batchUnits(23), 39);
  }, timeout: const Timeout(Duration(minutes: 5)));

  Json newItem(String name, {List<String> barcodes = const [], int packs = 6}) => {
        'name': name,
        'department': 'Sample',
        'category': 'Sample cat',
        'price': 4000,
        'pricing': 'manual',
        'barcodes': barcodes,
        'rows': [
          {'e': '2028-05', 'q': packs, 'l': 0, 'pr': 0}
        ],
      };
  int freshId(AppState app) => app.outbox.serverNow.millisecondsSinceEpoch;

  test('«حذف الصنف»: the rules take the manager\'s and «stockEdit»\'s deletion with its copy, tombstone and log line; a seller is refused', () async {
    Future<void> seed(int id) async {
      await rest('PATCH', 'pharmacy_products/$id', {'id': id, 'name': 'Doomed $id', 'price': 1000, 'inStock': true});
      await rest('PATCH', 'pharmacy_stock/$id', {'id': id, 'qty': 2, 'loose': 0});
    }
    await seed(901);
    await rest('PATCH', 'pharmacy_cost/901', {'id': 901, 'costPrice': 700});
    await seed(902);
    // a seller signed in, with a role that claims the manager's: the rules say no
    final seller = await signIn('seller');
    final fake = Role(uid: seller.role!.uid, owner: true);
    final plan = itemDeletePlan(product: {'id': 902, 'name': 'Doomed 902'}, now: DateTime.now(), actor: 'test');
    await expectLater(FirestoreWriter().commitItemDelete(fake, 902, plan.entry, plan.log, plan.logId), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    expect(await server('pharmacy_products/902'), isNotNull);
    await expectLater(seller.deleteItem(902), throwsA(isA<StockRefused>()));
    for (final (who, id) in [('owner', 901), ('editor', 902)]) {
      final app = await signIn(who);
      if (who == 'owner') await app.setSelling(true);
      await app.deleteItem(id);
      expect(await server('pharmacy_products/$id'), isNull, reason: who);
      expect(await server('pharmacy_stock/$id'), isNull, reason: who);
      final bin = (await server('pharmacy_trash/$id'))!;
      expect(intOf(bin['id']), id);
      expect((bin['product'] as Map)['name'], 'Doomed $id');
      expect(intOf((bin['product'] as Map)['qty']), 2);
      expect((await server('pharmacy_tomb/$id'))?['c'], 'products');
      expect(app.product('$id'), isNull);
      // once more: nothing left to delete, nothing written
      await app.deleteItem(id);
    }
    expect(await server('pharmacy_cost/901'), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('«ضم لمادة أخرى»: the rules take the manager\'s merge in one transaction: the count, the trash, the alias, the tombstone', () async {
    for (final id in [903, 904]) {
      await rest('PATCH', 'pharmacy_products/$id', {'id': id, 'name': 'Merge $id', 'price': 1000, 'inStock': true, 'barcode': '${id}000', 'barcodes': ['${id}000']});
      await rest('PATCH', 'pharmacy_stock/$id', {'id': id, 'qty': id == 903 ? 2 : 5, 'loose': 0});
    }
    final app = await signIn('owner');
    await app.setSelling(true);
    await until(() async => app.product('903') != null && app.product('904') != null, 'items listed');
    await app.mergeItems(903, 904);
    expect(await server('pharmacy_products/903'), isNull);
    expect(await server('pharmacy_stock/903'), isNull);
    expect(intOf((await server('pharmacy_stock/904'))!['qty']), 7);
    expect(((await server('pharmacy_products/904'))!['barcodes'] as List), containsAll(['904000', '903000']));
    expect(intOf((await server('pharmacy_trash/903'))!['id']), 903);
    expect(intOf((await server('pharmacy_ledger/alias-903'))!['to']), 904);
    expect((await server('pharmacy_tomb/903'))?['c'], 'products');
    expect(app.product('903'), isNull);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new item: the rules accept the manager and «stockEdit», once', () async {
    for (final who in ['owner', 'editor']) {
      final app = await signIn(who);
      expect(app.canEditStock, isTrue, reason: who);
      final done = await app.saveNewItem(id: freshId(app), item: newItem('Sample New $who'));
      expect(done.sent, isTrue, reason: who);
      final id = done.id;
      expect((await server('pharmacy_products/$id'))?['name'], 'Sample New $who');
      expect((await server('pharmacy_products/$id'))?.containsKey('dlim'), isFalse);
      expect(await qtyOf(id), 6);
      expect((await server('pharmacy_moves/n$id'))?['kind'], 'count');
      expect((await server('pharmacy_log/n$id'))?['action'], 'add');
      expect(await server('pharmacy_cost/$id'), isNull);
      await until(() async => app.product('$id') != null, 'the new item is in the catalogue');
      // the same batch again is refused as a whole
      await expectLater(FirestoreWriter().commit(sent.batches.last), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('new item: a seller and «invList» are refused and nothing is left', () async {
    var n = 0;
    for (final who in ['seller', 'invlist']) {
      final app = await signIn(who);
      expect(app.canEditStock, isFalse, reason: who);
      final id = freshId(app) + ++n;
      await expectLater(app.saveNewItem(id: id, item: newItem('No $who')), throwsA(isA<Refused>()));
      // and by the rules, with the very writes the app would send
      final chunk = buildNewItem({'type': 'new', 'pid': id, 'ts': '2026-12-26T09:00:00.000Z', 'mt': id, 'by': who, 'uid': app.role!.uid, 'email': '$who@demo.invalid', 'item': newItem('No $who')});
      await expectLater(FirestoreWriter().commit(chunk.writes), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')), reason: who);
      for (final c in ['pharmacy_products/$id', 'pharmacy_stock/$id', 'pharmacy_moves/n$id', 'pharmacy_log/n$id']) {
        expect(await server(c), isNull, reason: '$who $c');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  /// The edit screen's cart for the server's copy [opened].
  Cart editing(AppState app, Json opened) => Cart(billOfInvoice(opened), app.saleEnv().copyWith(restore: deductedOf(opened)));

  Future<int> units2() async => await qtyOf(2) * 10 + await looseOf(2);

  /// Every document an edit wrote is on the server.
  Future<void> allThere(List<Map<String, dynamic>> writes) async {
    for (final w in writes) {
      expect(await server(w['path'] as String), isNotNull, reason: '${w['path']}');
    }
  }

  var ownersInvoice = '';

  test('edit: the rules accept the manager; stock follows the difference', () async {
    final app = await signIn('owner');
    final q1 = await qtyOf(1), q2 = await units2(), q3 = await qtyOf(3);
    final id = '${(await sell(app, [(1, 'pack', 2), (2, 'part', 3)]))['id']}';
    ownersInvoice = id;
    var opened = await app.openEdit(id);
    final cart = editing(app, opened)
      ..setQty(1, 'pack', 5)
      ..remove(2, 'part');
    cart.add(3, 'pack', 1);
    expect(await app.saveItemEdit(opened, cart.bill), isTrue);
    expect((await qtyOf(1), await units2(), await qtyOf(3)), (q1 - 5, q2, q3 - 1));
    var stored = (await server('pharmacy_invoices/$id'))!;
    expect(stored['total'], cart.bill.total);
    expect(stored['editedAt'], isNotNull);
    expect(sent.edits.last.map((w) => '${w['path']}'.split('/').first).toSet(), {'pharmacy_invoices', 'pharmacy_stock', 'pharmacy_products', 'pharmacy_moves', 'pharmacy_log'});
    await allThere(sent.edits.last);

    // changed on the server after the screen was opened: refused as a whole
    opened = await app.openEdit(id);
    await FirestoreWriter().commit([
      {'m': 'update', 'path': 'pharmacy_invoices/$id', 'data': {'notes': 'web', '_su': serverTs}}
    ]);
    await expectLater(app.saveItemEdit(opened, (editing(app, opened)..setQty(1, 'pack', 1)).bill), throwsA(isA<Refused>().having((e) => e.message, 'message', invoiceChanged)));
    expect(await qtyOf(1), q1 - 5);

    // the answer of an edit that arrived is lost
    opened = await app.openEdit(id);
    sent.loseAnswer = true;
    expect(await app.saveItemEdit(opened, (editing(app, opened)..setQty(1, 'pack', 4)).bill), isFalse);
    sent.loseAnswer = false;
    await app.outbox.pump();
    await until(() async => app.outbox.ops.isEmpty, 'the edit is found');
    expect(await qtyOf(1), q1 - 4);

    // the data alone: no move, no stock
    opened = await app.openEdit(id);
    final edits = sent.edits.length;
    expect(await app.saveDataEdit(opened, DataForm.of(opened)..customer = 'زبون'..paid = '100'), isTrue);
    expect(sent.edits.length, edits + 1);
    expect(sent.edits.last.single['path'], 'pharmacy_invoices/$id');
    stored = (await server('pharmacy_invoices/$id'))!;
    expect((stored['customer'], stored['paid']), ('زبون', 100));
    expect(await qtyOf(1), q1 - 4);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('edit: a seller edits their own invoice twice and is refused on another\'s', () async {
    final app = await signIn('seller');
    if (!app.sellingOn) fail('selling is on on this phone');
    final q1 = await qtyOf(1), q2 = await units2();
    final id = '${(await sell(app, [(1, 'pack', 2), (2, 'part', 3)]))['id']}';
    for (final n in [3, 1]) {
      final opened = await app.openEdit(id);
      expect(await app.saveItemEdit(opened, (editing(app, opened)..setQty(1, 'pack', n)).bill), isTrue);
      expect(await qtyOf(1), q1 - n);
      await allThere(sent.edits.last.where((w) => !'${w['path']}'.startsWith('pharmacy_log/')).toList());
    }
    expect(await units2(), q2 - 3);
    var opened = await app.openEdit(id);
    expect(await app.saveDataEdit(opened, DataForm.of(opened)..notes = 'ملاحظة'), isTrue);
    expect((await server('pharmacy_invoices/$id'))?['notes'], 'ملاحظة');

    // another's: the app does not offer it, and the rules refuse the writes
    final before = (await server('pharmacy_invoices/$ownersInvoice'))!;
    final stock = await qtyOf(1);
    await expectLater(app.openEdit(ownersInvoice), throwsA(isA<Refused>().having((e) => e.message, 'message', contains('لا تملك صلاحية'))));
    await expectLater(
      FirestoreWriter().commitEdit(['pharmacy_invoices/$ownersInvoice'], (docs) => [
            {'m': 'update', 'path': 'pharmacy_invoices/$ownersInvoice', 'data': {'notes': 'x', '_su': serverTs}},
            {'m': 'update', 'path': 'pharmacy_stock/1', 'data': {'qty': {r'$inc': 1}, '_su': serverTs}},
          ]),
      throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')),
    );
    expect((await server('pharmacy_invoices/$ownersInvoice'))?['notes'], before['notes']);
    expect(await qtyOf(1), stock);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('purchases: the manager and «purchases» read them; delta, then a full read drops a deleted list', () async {
    Future<int> cached() async => await db.count('pu') + await db.count('pusup') + await db.count('pulg');
    for (final who in ['owner', 'buyer']) {
      final app = await signIn(who);
      expect(await cached(), 0, reason: '$who: nothing is read at sign in');
      await app.purchases.open();
      final d = app.purchases.data!;
      expect(d.purchases.length, 5, reason: who);
      expect([for (final e in d.pays) e['id']], ['lgpay']);
      expect(d.owedTotal, 15000 - 250);
      expect(d.estimateTotal, 15000 - 250 - 2000);
    }
    final app = current!;
    // the real delta query, a page size under the number of lists
    var at = DateTime.now();
    final repo = PurchaseRepo(db: db, remote: FirestoreSource(), onChanged: () {}, now: () => at, pageSize: 2);
    await repo.setRole(app.role!);
    await repo.refresh(full: true);
    expect(repo.data!.purchases.length, 5);
    await rest('PATCH', 'pharmacy_purchases/pu6', {'id': 'pu6', 'supplier': 'Sample Store', 'date': '2026-10-06', 'items': [{'qty': 1, 'cost': 500}], '_su': DateTime.now()});
    await rest('DELETE', 'pharmacy_purchases/pu2');
    at = at.add(const Duration(minutes: 4));
    await repo.refresh();
    expect(repo.data!.list('pu6'), isNotNull);
    expect(repo.data!.list('pu2'), isNotNull);
    await repo.refresh(full: true);
    expect(repo.data!.list('pu2'), isNull);
    expect(repo.data!.purchases.length, 5);

    // the right taken away: the next role check deletes the cache
    final user = (await server('pharmacy_users/buyUid0000001'))!;
    await rest('PATCH', 'pharmacy_users/buyUid0000001', {...user, 'perms': {'sell': true}});
    expect(await app.recheckRole(), isTrue);
    expect(await cached(), 0);
    expect(app.purchases.data, isNull);
    // and the rules refuse a phone that has not heard of it yet
    await expectLater(FirestoreSource().fetchPage('pharmacy_purchases', null, 2), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    await rest('PATCH', 'pharmacy_users/buyUid0000001', user);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('purchases: a seller and «stockEdit» are refused and receive nothing', () async {
    for (final who in ['seller', 'editor']) {
      final app = await signIn(who);
      expect(app.can('purchases'), isFalse, reason: who);
      await app.purchases.open();
      await app.purchases.refresh(full: true);
      expect(app.purchases.data, isNull);
      expect((await db.rawJson()).where((j) => j.contains('Bought ')), isEmpty);
      for (final c in PurchaseRepo.collections.values) {
        for (final read in [() => FirestoreSource().fetchPage(c, null, 2), () => FirestoreSource().fetchSince(c, 0), () => FirestoreSource().latestSu(c)]) {
          await expectLater(read(), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')), reason: '$who $c');
        }
      }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('supplier payment: written once under the rules; only the manager', () async {
    var app = await signIn('owner');
    await app.setSelling(true);
    await app.purchases.open();
    final before = app.purchases.data!.estimateTotal, owed = app.purchases.data!.owedTotal;
    final now = app.outbox.serverNow;
    final pay = buildSupplierPay(id: newLedgerId(now), now: now, supplier: 'Sample Store', date: '2026-10-20', math: supplierPayMath(net: '970', pct: '3')!, by: 'me', note: 'emulator');
    expect(await app.supplierPay.send(pay), PaySent.saved);
    final stored = (await server('pharmacy_ledger/${pay['id']}'))!;
    expect([stored['gross'], stored['disc'], stored['net'], stored['kind']], [1000, 30, 970, 'pay']);
    expect(stored['_su'], isNotNull);
    // a second try, even a different one under the same id, creates nothing
    expect(await FirestoreWriter().commitSupplierPay(app.role!, {...pay, 'note': 'other'}), isFalse);
    expect((await server('pharmacy_ledger/${pay['id']}'))!['note'], 'emulator');
    await app.purchases.refresh(soon: true);
    expect(app.purchases.data!.estimateTotal, before - 1000);
    expect(app.purchases.data!.owedTotal, owed);

    // «purchases» may by the rules, but not from this app
    app = await signIn('buyer');
    expect(app.supplierPay.blocked, isNotNull);
    await expectLater(app.supplierPay.send(pay), throwsStateError);
    // a seller claiming to be the manager is refused by the rules
    await signIn('seller');
    final second = {...pay, 'id': newLedgerId(now.add(const Duration(seconds: 1)))};
    await expectLater(FirestoreWriter().commitSupplierPay(Role.owner(ownerUid), second), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    expect(await server('pharmacy_ledger/${second['id']}'), isNull);
  }, timeout: const Timeout(Duration(minutes: 4)));

  test('list payment: one transaction, four fields, once; only the manager', () async {
    for (final (id, amount) in [('lp1', 3000), ('lp2', 2000)]) {
      await rest('PATCH', 'pharmacy_purchases/$id', {'id': id, 'supplier': 'Payable', 'no': id, 'date': '2026-10-11', 'items': [{'qty': 1, 'cost': amount}], 'paid': 0, 'notes': 'kept', '_su': DateTime.now()});
    }
    var app = await signIn('owner');
    await app.purchases.open();
    await app.purchases.refresh(full: true);
    final d = app.purchases.data!;
    final shares = spreadPayment(d, owingLists(d, 'payable'), 3500);
    final pay = buildListPay(pid: newPayPid(app.outbox.serverNow), today: app.today, supplier: 'Payable', shares: shares);
    expect(await app.listPay.send(pay), ListSent.saved);
    Future<List<Object?>> paid() async => [(await server('pharmacy_purchases/lp1'))!['paid'], (await server('pharmacy_purchases/lp2'))!['paid']];
    final after = await paid();
    expect((after[0] as int) + (after[1] as int), 3500);
    final one = (await server('pharmacy_purchases/lp1'))!;
    expect([one['notes'], one['no'], (one['items'] as List).length], ['kept', 'lp1', 1]);
    expect((one['payments'] as List).single, containsPair('src', 'm'));
    // again, straight to the writer: nothing is added
    expect(await FirestoreWriter().commitListPay(app.role!, pay, const {}), ListPayOutcome.duplicate);
    expect(await paid(), after);
    // more than is left: refused, nothing written
    final big = buildListPay(pid: newPayPid(app.outbox.serverNow), today: app.today, supplier: 'Payable', shares: [(id: 'lp2', no: 'lp2', amount: 1600)]);
    expect(await app.listPay.send(big), ListSent.tooMuch);
    expect(await paid(), after);

    app = await signIn('buyer');
    await expectLater(app.listPay.send(pay), throwsStateError);
    await signIn('seller');
    final fresh = {...pay, 'pid': newPayPid(DateTime.now())};
    await expectLater(FirestoreWriter().commitListPay(Role.owner(ownerUid), fresh, const {}), throwsA(isA<RemoteError>().having((e) => e.code, 'code', 'permission-denied')));
    expect(await paid(), after);
  }, timeout: const Timeout(Duration(minutes: 4)));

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
    // 5: a debt paid from the phone, then from the web
    await history(app);
    final debt = '${(await sellOnCredit(app, 36, 10, '5000', 'زبون الجولة'))['id']}';
    await until(() async => app.invoiceView.any((i) => i['id'] == debt), 'listed');
    expect(await payOn(app, debt, 2000), 'تم تسجيل الدفعة');
    final group = app.customers.values.firstWhere((g) => g.name == 'زبون الجولة');
    await say('pay1', {
      'id': debt,
      'owed': group.owed.round(),
      'stmt': [for (final x in cuStmt(group)) '${x.date}|${x.kind}|${x.no}|${x.debit.round()}|${x.credit.round()}|${x.bal.round()}'].join(';'),
    });
    await hear('pay2');
    await until(() async => invRemaining(viewOf(app, debt)) == 2000, 'the web payment arrives: ${viewOf(app, debt)['paid']}');
    expect(paymentsOf(viewOf(app, debt)), hasLength(2));
    // 6: one down-payment invoice: the web paid, then the phone, then the web
    final chain = '${(await hear('chain1'))['id']}';
    await app.invoices.refresh();
    await until(() async => app.invoiceView.any((i) => i['id'] == chain && i['paid'] == 6000), 'the first web payment arrives');
    expect(await payOn(app, chain, 2000), 'تم تسجيل الدفعة');
    await say('chain2', {'ok': true});
    await hear('chain3');
    await until(() async => viewOf(app, chain)['paid'] == 8500, 'the second web payment arrives: ${viewOf(app, chain)['paid']}');
    expect(invRemaining(viewOf(app, chain)), 1500);
    expect(paymentsOf(viewOf(app, chain)), hasLength(3));
    // 7: stock changes from the phone, read and sold from by the web
    await seen(app, 24);
    expect(await receive(app, 24, 5, pr: 1750), isTrue);
    expect(await count(app, 25, [{'e': '2027-07', 'q': 12, 'l': 0, 'pr': 0}]), isTrue);
    expect(await receive(app, 26, 2, e: '2028-01', l: 13), isTrue);
    expect(await editItem(app, 24, {'price': 1250}), isTrue);
    await say('stock1', {
      'stock': {
        '24': {'qty': 35, 'loose': 0},
        '25': {'qty': 12, 'loose': 0},
        '26': {'qty': 33, 'loose': 3},
      }
    });
    final sold = await hear('stock2');
    await mirrors((sold['stock'] as Map).cast<String, dynamic>());
    // 8: an item added on the phone, then used by the web
    final added = await app.saveNewItem(id: freshId(app), item: newItem('Phone Added Item', barcodes: ['6291041500237']));
    expect(added.sent, isTrue);
    await say('new1', {'id': added.id});
    final after = await hear('new2');
    await mirrors((after['stock'] as Map).cast<String, dynamic>());
    await until(() async => app.product('${added.id}')?['price'] == 4500, 'the web edit arrives');
    expect(app.product('${added.id}')?['dlim'], isNotNull);
    // 9: the phone edits an invoice; the web edits it again and cancels it
    await say('edit0', {'ok': true});
    await hear('edit0web');
    final made = '${(await sell(app, [(26, 'part', 5), (29, 'pack', 3)]))['id']}';
    final opened = await app.openEdit(made);
    final changed = editing(app, opened)
      ..setQty(29, 'pack', 1)
      ..setQty(26, 'part', 9);
    changed.add(30, 'pack', 2);
    expect(await app.saveItemEdit(opened, changed.bill), isTrue);
    await say('edit1', {'id': made, 'total': changed.bill.total.round()});
    final back = await hear('edit2');
    await mirrors((back['stock'] as Map).cast<String, dynamic>());
    await app.invoices.refresh();
    await until(() async => app.invoices.list.any((i) => i['id'] == made && i['cancelled'] == true), 'the web cancel of the edited invoice shown');
    // 10: a supplier payment recorded on the phone is counted by the web
    final now = app.outbox.serverNow;
    final supplierPaid = buildSupplierPay(id: newLedgerId(now), now: now, supplier: 'Sample Store', date: '2026-10-21', math: supplierPayMath(net: '500')!, by: 'accounts');
    expect(await app.supplierPay.send(supplierPaid), PaySent.saved);
    await app.purchases.open();
    await app.purchases.refresh(full: true);
    final numbers = app.purchases.data!;
    await say('supay', {'id': supplierPaid['id'], 'owed': numbers.debt[puKey('Sample Store')]!.owed.round(), 'estimate': numbers.balances[puKey('Sample Store')]!.bal.round()});
    await hear('supayweb');
    // 11: the web holds a copy of the lists from before; the phone pays one; the
    // web then changes and pays that list: the phone payment survives, once
    await rest('PATCH', 'pharmacy_purchases/rtpay', {'id': 'rtpay', 'supplier': 'Round Trip', 'no': 'RT-1', 'date': '2026-10-12', 'items': [{'qty': 1, 'cost': 10000}], 'paid': 0, 'cancelled': false, '_su': DateTime.now()});
    await say('lpay0', {'ok': true});
    await hear('lpay0web');
    await app.purchases.refresh(full: true);
    final onList = buildListPay(pid: newPayPid(app.outbox.serverNow), today: app.today, supplier: 'Round Trip', shares: [(id: 'rtpay', no: 'RT-1', amount: 4000)]);
    expect(await app.listPay.send(onList), ListSent.saved);
    await say('lpay1', {'pid': onList['pid']});
    await hear('lpay2');
    await app.purchases.refresh(full: true);
    final list = app.purchases.data!.list('rtpay')!;
    expect([list['paid'], list['stmt'], app.purchases.data!.remaining(list)], [5000, true, 5000]);
    expect(app.listPay.lost(app.purchases.data!, app.clock().add(const Duration(hours: 1))).where((m) => m['id'] == 'rtpay'), isEmpty);
    // 12: a new purchase list typed on the phone; the web edits and cancels it
    await seen(app, 37);
    await seen(app, 38);
    Future<Json> saveList(String uid, List<Json> items) async {
      final draft = <String, dynamic>{'uid': uid, 'supplier': 'Phone Store', 'no': uid, 'date': '2026-10-22', 'items': items};
      final review = priceCandidates(draft, (id) => app.product('$id'), app.pricing, false);
      final ids = [for (final it in items) it['pid'] as int];
      final at = app.outbox.serverNow;
      final saved = await app.outbox.purchase(
        by: app.role!,
        listId: purchaseId(draft),
        no: uid,
        move: purchaseMove(draft),
        items: ids.toSet(),
        reads: entryReads(draft, supplierId: 's${at.millisecondsSinceEpoch}'),
        refresh: entryItemPaths(draft),
        plan: (docs) => buildPurchase(draft: draft, docs: docs, keepOrReplace: {for (final r in review) r.pid: 'replace'}, seq: 1, supplierId: 's${at.millisecondsSinceEpoch}', createdTs: DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch, isUtc: true).toIso8601String(), mt: at.millisecondsSinceEpoch, actor: app.actor(), dispName: (p) => app.forms.dispName(p)),
      );
      expect(saved, isTrue);
      expect(app.outbox.ops, isEmpty);
      return draft;
    }

    final bought = await saveList('urtbuy1', [
      {'pid': 37, 'qty': '4', 'cost': '600', 'pprice': '1500', 'expiry': '2028-01'},
      {'pid': 38, 'q0': '1', 'bonus': '1', 'cost': '500', 'expiry': '2028-02', 'xb': [{'q': '1', 'expiry': '2029-02'}]},
    ]);
    // created once
    await expectLater(saveList('urtbuy1', draftItems(bought)), throwsA(isA<EntryExists>()));
    expect(app.outbox.ops, isEmpty);
    await say('buy1', {'id': purchaseId(bought)});
    await hear('buy2');
    // with cost kept apart, under the same rules
    await rest('PATCH', 'pharmacy_cost/_meta', {'on': true});
    await seen(app, 39);
    await saveList('urtbuy2', [{'pid': 39, 'qty': '2', 'cost': '700'}]);
    final cost = await FirestoreSource().getDoc('pharmacy_cost', '39');
    expect([cost?['costPrice'], (cost?['lastPurchase'] as Map?)?['supplier']], [700, 'Phone Store']);
    await say('done', {'ok': true});
  }, timeout: const Timeout(Duration(minutes: 12)));
}
