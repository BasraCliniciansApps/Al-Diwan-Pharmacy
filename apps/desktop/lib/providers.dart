import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:diwan_core/diwan_core.dart';
import 'package:diwan_ui/diwan_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// وضع التطوير: DIWAN_EMULATOR=1 → الكتابة والقراءة من محاكي Firestore المحلي (127.0.0.1:8085) بجلسة المالك التجريبية، لا السحابة.
final bool kEmulator = Platform.environment['DIWAN_EMULATOR'] == '1';

String devJwt(String uid) {
  String b(Map m) => base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');
  return '${b({'alg': 'none', 'typ': 'JWT'})}.${b({'user_id': uid, 'sub': uid, 'aud': 'demo-diwan-test', 'firebase': {'sign_in_provider': 'password'}})}.';
}

final restProvider = Provider<FirebaseRest>((ref) {
  final r = kEmulator
      ? (FirebaseRest(docsBase: 'http://127.0.0.1:8085/v1/projects/demo-diwan-test/databases/(default)/documents')
        ..session = RestSession(uid: diwanOwnerUid, email: '', idToken: devJwt(diwanOwnerUid), refreshToken: '', expiresAt: DateTime.now().add(const Duration(days: 30))))
      : FirebaseRest();
  ref.onDispose(r.close);
  return r;
});

/// وضع التطوير: DIWAN_FIXTURE=مجلد بيانات تركيبية → قاعدة في الذاكرة بلا دخول ولا شبكة (لفحص الواجهة فقط).
final String? kFixtureDir = Platform.environment['DIWAN_FIXTURE'];

final dbProvider = Provider<LocalDb>((ref) {
  final d = kFixtureDir != null ? LocalDb(NativeDatabase.memory()) : LocalDb();
  ref.onDispose(d.close);
  return d;
});

const _secure = FlutterSecureStorage();
const _kRefresh = 'diwan_refresh_token';

/// الجلسة: تُحفظ بمخزن ويندوز الآمن (رمز التحديث فقط، لا كلمة المرور).
class SessionController extends AsyncNotifier<UserProfile?> {
  @override
  Future<UserProfile?> build() async {
    if (kFixtureDir != null) return UserProfile.owner(diwanOwnerUid);
    final rest = ref.read(restProvider);
    final saved = await _secure.read(key: _kRefresh);
    if (saved == null) return null;
    try {
      final s = await rest.restore(saved);
      await _secure.write(key: _kRefresh, value: s.refreshToken);
      return await _profile(rest, s.uid);
    } catch (_) {
      await _secure.delete(key: _kRefresh);
      return null;
    }
  }

  Future<UserProfile> _profile(FirebaseRest rest, String uid) async {
    if (UserProfile.isOwnerUid(uid)) return UserProfile.owner(uid);
    final d = await rest.getDoc('pharmacy_users/$uid');
    if (d == null || d['active'] != true) {
      rest.signOut();
      throw const AuthFailure('بيانات الدخول غير صحيحة');
    }
    return UserProfile.fromDoc(uid, d);
  }

  Future<void> signIn(String login, String password) async {
    final rest = ref.read(restProvider);
    var email = login.trim();
    if (email.isEmpty || password.isEmpty) throw const AuthFailure('أدخل اسم المستخدم (أو البريد) وكلمة المرور');
    try {
      if (!email.contains('@')) {
        final ld = await rest.getDoc('pharmacy_logins/${loginKey(email)}');
        final em = ld?['email']?.toString() ?? '';
        if (em.isEmpty) throw const AuthFailure('بيانات الدخول غير صحيحة');
        email = em;
      }
      final s = await rest.signIn(email, password);
      final p = await _profile(rest, s.uid);
      await _secure.write(key: _kRefresh, value: s.refreshToken);
      state = AsyncData(p);
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('تعذّر إتمام الدخول. تحقق من الإنترنت.');
    }
  }

  Future<void> signOut() async {
    ref.read(restProvider).signOut();
    await _secure.delete(key: _kRefresh);
    state = const AsyncData(null);
  }
}

final sessionProvider = AsyncNotifierProvider<SessionController, UserProfile?>(SessionController.new);

/// لقطة البيانات المعروضة (قراءة فقط).
class CatalogState {
  CatalogState({required this.engine, required this.summary, required this.byId, required this.syncedAt, this.report, this.error});
  final CatalogEngine engine;
  final CatalogSummary summary;
  final Map<int, Map<String, dynamic>> byId;
  final DateTime syncedAt;
  final SyncReport? report;
  final String? error;
  late final Map<int, CatalogRow> rowById = {for (final r in summary.rows) r.id: r};
}

class CatalogController extends AsyncNotifier<CatalogState?> {
  CatalogEngine? _eng;

  @override
  Future<CatalogState?> build() async {
    final u = ref.watch(sessionProvider).value;
    if (u == null) return null;
    final db = ref.read(dbProvider);
    if (kFixtureDir != null) {
      final fx = jsonDecode(await File('$kFixtureDir/fixture.json').readAsString()) as Map<String, dynamic>;
      _eng ??= await CatalogEngine.load(fixMs: fx['fixMs'] as int);
      await db.upsertDocs('pharmacy_products', {for (final p in fx['pub'] as List) '${(p as Map)['id']}': jsonEncode(p)});
      await db.upsertDocs('pharmacy_stock', {for (final e in (fx['stock'] as Map).entries) e.key as String: jsonEncode(e.value)});
      await db.upsertDocs('pharmacy_cost', {for (final e in (fx['cost'] as Map).entries) e.key as String: jsonEncode(e.value)});
      if (fx['meta'] != null) await db.setKv('meta', jsonEncode(fx['meta']));
      return _compose(u, DateTime.now());
    }
    _eng ??= await CatalogEngine.load();
    // 1) الكاش المحلي فوراً (إن وُجد) ثم 2) مزامنة بالفرق
    if (await db.countColl(SyncService.products) > 0) {
      final cached = await _compose(u, DateTime.fromMillisecondsSinceEpoch(0));
      state = AsyncData(cached);
    }
    unawaited(Future.microtask(() => sync()));
    return state.value;
  }

  Future<CatalogState> _compose(UserProfile u, DateTime at, {SyncReport? rep, String? err}) async {
    final db = ref.read(dbProvider);
    _eng!.setData(
      pub: await db.readColl(SyncService.products),
      stock: await db.readColl(SyncService.stock),
      cost: await db.readColl(SyncService.cost),
      owner: u.isOwner,
    );
    final meta = await db.getKv('meta');
    if (meta != null) _eng!.setMeta(meta);
    final sum = _eng!.summary();
    final by = {for (final p in _eng!.products()) (p['id'] as num).toInt(): p};
    return CatalogState(engine: _eng!, summary: sum, byId: by, syncedAt: at, report: rep, error: err);
  }

  /// يعيد بناء المحرك من القاعدة المحلية (بعد إصدار فاتورة أو فشلها) دون شبكة.
  Future<void> reload() async {
    final u = ref.read(sessionProvider).value;
    if (u == null || _eng == null) return;
    state = AsyncData(await _compose(u, state.value?.syncedAt ?? DateTime.now(), rep: state.value?.report));
  }

  /// [manual]: ضغطة زر → يظهر الشريط الذهبي؛ المزامنة الخلفية بلا شريط.
  Future<void> sync({bool manual = false}) async {
    final u = ref.read(sessionProvider).value;
    if (u == null || ref.read(syncingProvider)) return;
    ref.read(syncingProvider.notifier).state = true;
    Future<void> job() async {
      final svc = SyncService(ref.read(restProvider), ref.read(dbProvider));
      final rep = await svc.sync(owner: u.isOwner);
      state = AsyncData(await _compose(u, DateTime.now(), rep: rep));
    }
    try {
      if (manual) {
        await DiwanBusy.instance.run(job);
      } else {
        await job();
      }
    } catch (e) {
      final cur = state.value;
      if (cur != null) {
        state = AsyncData(CatalogState(engine: cur.engine, summary: cur.summary, byId: cur.byId, syncedAt: cur.syncedAt, report: cur.report, error: '$e'));
      } else {
        state = AsyncError(e, StackTrace.current);
      }
    } finally {
      ref.read(syncingProvider.notifier).state = false;
    }
  }
}

final syncingProvider = StateProvider<bool>((ref) => false);
final catalogProvider = AsyncNotifierProvider<CatalogController, CatalogState?>(CatalogController.new);
