import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';
import '../core/storage/token_storage.dart';
import '../models/auth_response.dart';
import '../models/user.dart';
import 'auth_service.dart';

class RealAuthService implements AuthService {
  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  int _sessionVersion = 0;

  Future<void> _storageTail = Future<void>.value();

  RealAuthService({required this._apiClient, required this._tokenStorage});

  Future<T> _storageOperation<T>(Future<T> Function() operation) {
    final result = _storageTail.then((_) => operation());

    _storageTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return result;
  }

  void _ensureSessionVersion(int version) {
    if (version != _sessionVersion) {
      throw const ApiException(
        code: 'REQUEST_CANCELLED',
        message: 'The session has changed.',
      );
    }
  }

  ApiException _invalidResponse() {
    return const ApiException(
      code: 'INVALID_RESPONSE',
      message: 'Invalid authentication response.',
    );
  }

  @override
  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    final version = ++_sessionVersion;

    await _storageOperation(_tokenStorage.clearToken);

    _ensureSessionVersion(version);

    final json = await _apiClient.post(
      ApiConfig.login,
      body: {'email': email.trim(), 'password': password},
    );

    _ensureSessionVersion(version);

    final AuthResponse response;

    try {
      response = AuthResponse.fromJson(json);
    } on TypeError {
      throw _invalidResponse();
    } on FormatException {
      throw _invalidResponse();
    }

    if (response.accessToken.trim().isEmpty ||
        response.tokenType.toLowerCase() != 'bearer' ||
        response.expiresIn <= 0) {
      throw _invalidResponse();
    }

    await _storageOperation(() async {
      _ensureSessionVersion(version);

      await _tokenStorage.saveToken(response.accessToken);
    });

    _ensureSessionVersion(version);

    return response;
  }

  Future<T> withAccessToken<T>(
    Future<T> Function(String token) operation,
  ) async {
    final version = _sessionVersion;

    final token = await _storageOperation(_tokenStorage.readToken);

    _ensureSessionVersion(version);

    if (token == null || token.trim().isEmpty) {
      throw const ApiException(
        code: 'TOKEN_MISSING',
        message: 'No access token is available.',
        statusCode: 401,
      );
    }

    try {
      final result = await operation(token);

      _ensureSessionVersion(version);

      return result;
    } on ApiException catch (error) {
      _ensureSessionVersion(version);

      if (error.isAuthenticationError) {
        await logout();
      }

      rethrow;
    }
  }

  @override
  Future<User> getCurrentUser() {
    return withAccessToken((token) async {
      final json = await _apiClient.get(ApiConfig.me, accessToken: token);

      try {
        return User.fromJson(json);
      } on TypeError {
        throw _invalidResponse();
      } on FormatException {
        throw _invalidResponse();
      }
    });
  }

  @override
  Future<void> logout() async {
    _sessionVersion++;

    await _storageOperation(_tokenStorage.clearToken);
  }
}
