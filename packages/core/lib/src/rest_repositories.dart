import 'dart:async';

import 'firebase_config.dart';
import 'repositories.dart';
import 'rest_client.dart';
import 'user_profile.dart';

class RestAuthRepository implements AuthRepository {
  RestAuthRepository(this.rest);
  final FirebaseRest rest;
  final _ctl = StreamController<UserProfile?>.broadcast();

  @override
  Stream<UserProfile?> watchProfile() => _ctl.stream;

  @override
  Future<void> signIn(String login, String password) async {
    var email = login.trim();
    if (email.isEmpty || password.isEmpty) {
      throw const AuthFailure('أدخل اسم المستخدم (أو البريد) وكلمة المرور');
    }
    try {
      if (!email.contains('@')) {
        final ld = await rest.getDoc('pharmacy_logins/${loginKey(email)}');
        final em = ld?['email']?.toString() ?? '';
        if (em.isEmpty) throw const AuthFailure('بيانات الدخول غير صحيحة');
        email = em;
      }
      final s = await rest.signIn(email, password);
      if (UserProfile.isOwnerUid(s.uid)) {
        _ctl.add(UserProfile.owner(s.uid));
        return;
      }
      final d = await rest.getDoc('pharmacy_users/${s.uid}');
      if (d == null || d['active'] != true) {
        rest.signOut();
        throw const AuthFailure('بيانات الدخول غير صحيحة');
      }
      _ctl.add(UserProfile.fromDoc(s.uid, d));
    } on AuthFailure {
      rethrow;
    } catch (_) {
      throw const AuthFailure('تعذّر إتمام الدخول. تحقق من الإنترنت.');
    }
  }

  @override
  Future<void> signOut() async {
    rest.signOut();
    _ctl.add(null);
  }
}

class RestProductRepository implements ProductRepository {
  RestProductRepository(this.rest);
  final FirebaseRest rest;

  @override
  Future<int> countProducts() => rest.count('pharmacy_products');
}

const kOwnerUid = diwanOwnerUid;
