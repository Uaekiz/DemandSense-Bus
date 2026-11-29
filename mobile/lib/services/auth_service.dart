import '../models/auth_response.dart';
import '../models/user.dart';

abstract class AuthService {
  Future<AuthResponse> login({required String email, required String password});

  Future<User> getCurrentUser();

  Future<void> logout();
}
