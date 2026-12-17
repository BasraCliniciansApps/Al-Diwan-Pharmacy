// اختبار طبقة الكتابة على محاكي Firestore المحلي بقواعد firestore.rules الحقيقية (لا يمس السحابة أبداً).
// التشغيل: ابدأ المحاكي بـ tools/desktop/emulator/start.ps1 ثم: flutter test test/write_emulator_test.dart
// يُتخطى تلقائياً إن لم يكن المحاكي يعمل.
import 'dart:convert';
import 'dart:io';

import 'package:diwan_core/diwan_core.dart';
import 'package:flutter_test/flutter_test.dart';

const base = 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents';
const ownerUid = 'VrZUN6AMvTPMklvhlZcwKlqJciY2';

String jwt(String uid) {
  String b(Map m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b({'alg': 'none', 'typ': 'JWT'})}.${b({'user_id': uid, 'sub': uid, 'aud': 'demo-diwan-test', 'iss': 'https://securetoken.google.com/demo-diwan-test', 'firebase': {'sign_in_provider': 'password'}})}.';
}

FirebaseRest client(String uid) => FirebaseRest(docsBase: base)
  ..session = RestSession(uid: uid, email: '', idToken: jwt(uid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(hours: 1)));

Future<bool> emulatorUp() async {
  try {
    final s = await Socket.connect('127.0.0.1', 8085, timeout: const Duration(seconds: 1));
    s.destroy();
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> clearAll() async {
  final c = HttpClient();
  final r = await (await c.deleteUrl(Uri.parse('http://127.0.0.1:8085/emulator/v1/projects/demo-diwan-test/databases/(default)/documents'))).close();
  await r.drain<void>();
  c.close();
}

void main() async {
  saleServiceTests((await emulatorUp()) ? null : 'no emulator');
  final up = await emulatorUp();
  final skip = up ? null : 'محاكي Firestore لا يعمل (tools/desktop/emulator/start.ps1)';

  group('sale write path vs real rules', () {
    setUp(() async {
      await clearAll();
      final o = client(ownerUid);
      await o.commit([
        FsWrite.create('pharmacy_users/seller1', {'active': true, 'perms': {'sell': true}, 'name': 'بائع'}),
        FsWrite.create('pharmacy_users/seller2', {'active': true, 'perms': {'sell': true, 'ownInv': true}, 'name': 'بائع2'}),
        FsWrite.create('pharmacy_users/viewer', {'active': true, 'perms': {'stockView': true}, 'name': 'مشاهد'}),
        FsWrite.create('pharmacy_stock/1001', {'id': 1001, 'qty': 10, 'loose': 0}),
        FsWrite.create('pharmacy_products/1001', {'id': 1001, 'name': 'Test', 'inStock': true, 'price': 1000}),
      ]);
    });

    List<FsWrite> sale(String uid, String key, {int dq = -2}) => [
          FsWrite.merge('pharmacy_stock/1001', increments: {'qty': dq}, serverTime: ['_su']),
          FsWrite.create('pharmacy_moves/$key', {'key': key, 'kind': 'sale', 'inv': 'i1', 'no': '1', 'by': 'بائع', 'uid': uid, 'ts': '2026-12-17T10:00:00.000Z', 'lines': [{'p': 1001, 'dq': dq}]}),
          FsWrite.create('pharmacy_invoices/i1', {'id': 'i1', 'byUid': uid, 'total': 2000, 'items': [{'pid': 1001, 'qty': 2}]}),
        ];

    test('seller: atomic sale decrements stock by increment, stamps _su, records move + invoice', () async {
      final s = client('seller1');
      await s.commit(sale('seller1', 'i1:sale'));
      final o = client(ownerUid);
      final st = (await o.getDoc('pharmacy_stock/1001'))!;
      expect(st['qty'], 8);
      expect(st['_su'], isA<DateTime>());
      expect(await o.getDoc('pharmacy_moves/i1:sale'), isNotNull);
      expect(await o.getDoc('pharmacy_invoices/i1'), isNotNull);
    }, skip: skip);

    test('replaying the same op key is rejected atomically (no double deduction)', () async {
      final s = client('seller1');
      await s.commit(sale('seller1', 'i1:sale'));
      await expectLater(s.commit(sale('seller1', 'i1:sale')), throwsA(isA<FirestoreWriteError>().having((e) => e.alreadyExists || e.permissionDenied, 'rejected', true)));
      final st = (await client(ownerUid).getDoc('pharmacy_stock/1001'))!;
      expect(st['qty'], 8, reason: 'second attempt must not deduct again');
    }, skip: skip);

    test('seller cannot write absolute/other fields on stock', () async {
      final s = client('seller1');
      await expectLater(s.commit([FsWrite.merge('pharmacy_stock/1001', set: {'costPrice': 1})]), throwsA(isA<FirestoreWriteError>().having((e) => e.permissionDenied, 'denied', true)));
      await expectLater(s.commit([FsWrite.merge('pharmacy_stock/1001', set: {'minQty': 99}, increments: {'qty': -1})]), throwsA(isA<FirestoreWriteError>().having((e) => e.permissionDenied, 'denied', true)));
      expect((await client(ownerUid).getDoc('pharmacy_stock/1001'))!['qty'], 10);
    }, skip: skip);

    test('a user without sell permission cannot sell', () async {
      final v = client('viewer');
      await expectLater(v.commit(sale('viewer', 'i1:sale')), throwsA(isA<FirestoreWriteError>().having((e) => e.permissionDenied, 'denied', true)));
      expect((await client(ownerUid).getDoc('pharmacy_stock/1001'))!['qty'], 10);
    }, skip: skip);

    test('seller cannot record a move under another uid', () async {
      final s = client('seller1');
      await expectLater(s.commit(sale('someone-else', 'i2:sale')), throwsA(isA<FirestoreWriteError>()));
      expect((await client(ownerUid).getDoc('pharmacy_stock/1001'))!['qty'], 10);
    }, skip: skip);

    test('moves cannot be modified or deleted by a seller', () async {
      final s = client('seller1');
      await s.commit(sale('seller1', 'i1:sale'));
      await expectLater(s.commit([FsWrite.merge('pharmacy_moves/i1:sale', set: {'kind': 'x'})]), throwsA(isA<FirestoreWriteError>()));
    }, skip: skip);
  });
}

// ---- SaleService على المحاكي: نفس سجل الإصدار الذي يخرج من منطق الويب ----
void saleServiceTests(String? skip) {
  group('SaleService', () {
    Map<String, dynamic> issueOf(String id, {int dq = -2, bool bt = true}) => {
          'bill': {'id': id, 'no': 'INV-1AAA-0001', 'items': [{'pid': 1001, 'qty': 2, 'price': 1000}], 'issued': true, 'discount': ''},
          'total': 2000,
          'entries': [
            {'pid': 1001, 'dq': dq, 'dl': 0, 'tq': 10 + dq, 'tl': 0, if (bt) 'bt': {'2027_05': {'q': 8, 'l': 0, 'd': 0, 'pr': 0}}, if (bt) 'expiryDates': ['2027-05'], if (bt) 'expiryDate': '2027-05'}
          ]
        };

    setUp(() async {
      await clearAll();
      await client(ownerUid).commit([
        FsWrite.create('pharmacy_users/seller1', {'active': true, 'perms': {'sell': true}, 'name': 'بائع'}),
        FsWrite.create('pharmacy_stock/1001', {'id': 1001, 'qty': 10, 'loose': 0, 'bt': {'2027_05': {'q': 10, 'l': 0}}}),
      ]);
    });

    test('owner: invoice + move + qty increment + batch map in one commit', () async {
      final svc = SaleService(client(ownerUid), UserProfile.owner(ownerUid));
      expect(await svc.issue(issueOf('a1')), SaleOutcome.committed);
      final o = client(ownerUid);
      final st = (await o.getDoc('pharmacy_stock/1001'))!;
      expect(st['qty'], 8);
      expect((st['bt'] as Map)['2027_05']['q'], 8);
      expect(await o.getDoc('pharmacy_invoices/a1'), isNotNull);
      expect(await o.getDoc('pharmacy_moves/a1:sale'), isNotNull);
    }, skip: skip);

    test('resend of the same sale is detected and does not deduct twice', () async {
      final svc = SaleService(client(ownerUid), UserProfile.owner(ownerUid));
      await svc.issue(issueOf('a2'));
      expect(await svc.issue(issueOf('a2')), SaleOutcome.alreadyDone);
      expect((await client(ownerUid).getDoc('pharmacy_stock/1001'))!['qty'], 8);
    }, skip: skip);

    test('seller: only qty increment (no batch map), sale succeeds under real rules', () async {
      final u = UserProfile.fromDoc('seller1', {'perms': {'sell': true}, 'name': 'بائع'});
      final svc = SaleService(client('seller1'), u);
      expect(await svc.issue(issueOf('a3')), SaleOutcome.committed);
      final st = (await client(ownerUid).getDoc('pharmacy_stock/1001'))!;
      expect(st['qty'], 8);
      expect((st['bt'] as Map)['2027_05']['q'], 10, reason: 'seller must not touch batches');
    }, skip: skip);

    test('missing stock doc: nothing is written (invoice rolled back)', () async {
      final svc = SaleService(client(ownerUid), UserProfile.owner(ownerUid));
      final i = issueOf('a4');
      ((i['entries'] as List).first as Map)['pid'] = 9999;
      await expectLater(svc.issue(i), throwsA(isA<SaleException>()));
      expect(await client(ownerUid).getDoc('pharmacy_invoices/a4'), isNull);
    }, skip: skip);
  });
}
