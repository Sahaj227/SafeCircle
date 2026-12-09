import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/auth_user.dart';
import 'auth_repository.dart';

/// Firebase Auth implementation of [AuthRepository].
class FirebaseAuthRepository implements AuthRepository {
  FirebaseAuthRepository({FirebaseAuth? auth, FirebaseFirestore? firestore})
    : _auth = auth ?? FirebaseAuth.instance,
      _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  @override
  AuthUser? getCurrentUser() => _mapUser(_auth.currentUser);

  @override
  Stream<AuthUser?> watchAuthState() =>
      _auth.authStateChanges().map(_mapUser);

  @override
  Future<AuthUser> login({required String email, required String password}) async {
    final credential = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    return _requireUser(credential.user);
  }

  @override
  Future<AuthUser> register({required String email, required String password}) async {
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = _requireUser(credential.user);
    await _firestore.collection('users').doc(user.id).set({
      'displayName': credential.user?.displayName ?? '',
    }, SetOptions(merge: true));
    return user;
  }

  @override
  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

  @override
  Future<void> logout() => _auth.signOut();

  static AuthUser? _mapUser(User? user) => user == null
      ? null
      : AuthUser(id: user.uid, email: user.email ?? '');

  static AuthUser _requireUser(User? user) =>
      _mapUser(user) ?? (throw StateError('Firebase Auth returned no user.'));
}
