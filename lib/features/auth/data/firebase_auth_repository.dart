import 'package:firebase_auth/firebase_auth.dart';

import '../models/auth_user.dart';
import 'auth_repository.dart';

class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({FirebaseAuth? auth})
    : auth = auth ?? FirebaseAuth.instance;

  final FirebaseAuth auth;

  AuthUser? _user(User? user) =>
      user == null ? null : AuthUser(id: user.uid, email: user.email ?? '');

  @override
  AuthUser? getCurrentUser() => _user(auth.currentUser);

  @override
  Stream<AuthUser?> watchAuthState() => auth.authStateChanges().map(_user);

  @override
  Future<AuthUser> login({
    required String email,
    required String password,
  }) async => _user(
    (await auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    )).user,
  )!;

  @override
  Future<AuthUser> register({
    required String email,
    required String password,
  }) async => _user(
    (await auth.createUserWithEmailAndPassword(
      email: email,
      password: password,
    )).user,
  )!;

  @override
  Future<void> sendPasswordReset(String email) =>
      auth.sendPasswordResetEmail(email: email);

  Future<void> sendVerification() async =>
      auth.currentUser?.sendEmailVerification();

  @override
  Future<void> logout() => auth.signOut();
}
