// Firebase start-up and authentication (sign in, sign out, state only).
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'remote_source.dart';

/// Public web configuration, same values as data.js.
const firebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyDimxdd2vaKdOFw-IDYfWaivslosGMFVh4',
  appId: '1:670194103463:web:ab22898112c5a5b9a69782',
  messagingSenderId: '670194103463',
  projectId: 'al-d1-pharmacy',
  storageBucket: 'al-d1-pharmacy.firebasestorage.app',
);

class FirebaseAuthSource implements AuthSource {
  final FirebaseAuth _auth = FirebaseAuth.instance;

  @override
  String? get email => _auth.currentUser?.email;

  @override
  Stream<String?> get uidChanges => _auth.authStateChanges().map((u) => u?.uid).distinct();

  @override
  Future<void> signIn(String email, String password) async {
    try {
      await _auth.signInWithEmailAndPassword(email: email, password: password);
    } on FirebaseAuthException catch (e) {
      throw RemoteError(e.code, e.message ?? '');
    } catch (e) {
      throw RemoteError('unknown', '$e');
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();
}
