import '../core/network/api_exception.dart';
import '../models/auth_response.dart';
import '../models/user.dart';
import 'auth_service.dart';

class MockAuthService implements AuthService {
  static const String demoEmail = 'demo@demandsense.local';

  static const String demoPassword = 'Demo1234!';

  static const Duration sessionDuration = Duration(hours: 1);

  static const User _demoUser = User(
    id: 1,
    email: demoEmail,
    displayName: 'Demo User',
    role: 'user',
  );

  final DateTime Function() _clock;
  final Future<void> Function() _loginDelay;

  User? _currentUser;
  DateTime? _expiresAt;

  int _requestVersion = 0;

  MockAuthService({
    DateTime Function()? clock,
    Future<void> Function()? loginDelay,
  }) : _clock = clock ?? DateTime.now,
       _loginDelay = loginDelay ?? _defaultLoginDelay;

  static Future<void> _defaultLoginDelay() {
    return Future<void>.delayed(const Duration(milliseconds: 500));
  }

  void _clearSession() {
    _currentUser = null;
    _expiresAt = null;
  }

  @override
  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    final requestVersion = ++_requestVersion;

    _clearSession();

    await _loginDelay();

    if (requestVersion != _requestVersion) {
      throw const ApiException(
        code: 'REQUEST_CANCELLED',
        message: 'Login request is no longer active.',
      );
    }

    if (email.trim().toLowerCase() != demoEmail || password != demoPassword) {
      throw const ApiException(
        code: 'INVALID_CREDENTIALS',
        message: 'Email or password is incorrect.',
        statusCode: 401,
      );
    }

    _currentUser = _demoUser;

    _expiresAt = _clock().add(sessionDuration);

    return AuthResponse(
      accessToken: 'mock-access-token',
      tokenType: 'bearer',
      expiresIn: sessionDuration.inSeconds,
      user: _demoUser,
    );
  }

  @override
  Future<User> getCurrentUser() async {
    final user = _currentUser;
    final expiresAt = _expiresAt;

    if (user == null || expiresAt == null) {
      throw const ApiException(
        code: 'TOKEN_MISSING',
        message: 'Authentication is required.',
        statusCode: 401,
      );
    }

    if (!_clock().isBefore(expiresAt)) {
      await logout();

      throw const ApiException(
        code: 'TOKEN_EXPIRED',
        message: 'Session expired.',
        statusCode: 401,
      );
    }

    return user;
  }

  @override
  Future<void> logout() async {
    _requestVersion++;

    _clearSession();
  }
}
