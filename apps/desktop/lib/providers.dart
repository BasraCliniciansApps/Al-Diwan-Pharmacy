import 'package:diwan_core/diwan_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final restProvider = Provider<FirebaseRest>((ref) {
  final r = FirebaseRest();
  ref.onDispose(r.close);
  return r;
});

final authRepoProvider = Provider<AuthRepository>((ref) => RestAuthRepository(ref.watch(restProvider)));
final productRepoProvider = Provider<ProductRepository>((ref) => RestProductRepository(ref.watch(restProvider)));

final profileProvider = StreamProvider<UserProfile?>((ref) => ref.watch(authRepoProvider).watchProfile());
