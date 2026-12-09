import '../models/auth_user.dart';

abstract interface class AuthRepository {
  AuthUser? getCurrentUser();
  Stream<AuthUser?> watchAuthState();
  Future<AuthUser> login({required String email, required String password});
  Future<AuthUser> register({required String email, required String password});
  Future<void> sendPasswordReset(String email);
  Future<void> logout();
}
