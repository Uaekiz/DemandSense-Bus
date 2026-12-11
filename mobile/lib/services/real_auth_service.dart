import 'dart:async';

import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';
import '../core/storage/token_storage.dart';

import '../models/auth_response.dart';
import '../models/user.dart';

import 'auth_service.dart';
import 'session_invalidation_source.dart';

class RealAuthService implements AuthService, SessionInvalidationSource {
  final ApiClient _apiClient;
  final TokenStorage _tokenStorage;

  int _sessionVersion = 0;

  bool _sessionBlocked = false;
  bool _isDisposed = false;

  Future<void> _storageTail = Future<void>.value();

  final _sessionInvalidations = StreamController<ApiException>.broadcast();

  RealAuthService({required this._apiClient, required this._tokenStorage});

  @override
  Stream<ApiException> get sessionInvalidations => _sessionInvalidations.stream;

  Future<T> _storageOperation<T>(Future<T> Function() operation) {
    final result = _storageTail.then((_) => operation());

    _storageTail = result.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    );

    return result;
  }

  void _ensureSessionVersion(int version) {
    if (_isDisposed || version != _sessionVersion) {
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

  ApiException _missingToken() {
    return const ApiException(
      code: 'TOKEN_MISSING',
      message: 'No access token is available.',
      statusCode: 401,
    );
  }

  ApiException _storageError() {
    return const ApiException(
      code: 'TOKEN_STORAGE_ERROR',
      message: 'Secure token storage operation failed.',
    );
  }

  Future<void> _clearStoredToken() async {
    try {
      await _storageOperation(_tokenStorage.clearToken);
    } catch (_) {
      throw _storageError();
    }
  }

  Future<void> _invalidateSession(int version, ApiException error) async {
    _ensureSessionVersion(version);

    final invalidatedVersion = ++_sessionVersion;

    _sessionBlocked = true;

    ApiException notification = error;

    try {
      await _clearStoredToken();
    } on ApiException catch (storageError) {
      notification = storageError;
    }

    _ensureSessionVersion(invalidatedVersion);

    if (!_sessionInvalidations.isClosed) {
      _sessionInvalidations.add(notification);
    }

    if (notification.code == 'TOKEN_STORAGE_ERROR') {
      throw notification;
    }
  }

  @override
  Future<AuthResponse> login({
    required String email,
    required String password,
  }) async {
    _ensureSessionVersion(_sessionVersion);

    final version = ++_sessionVersion;

    _sessionBlocked = true;

    await _clearStoredToken();

    _ensureSessionVersion(version);

    final Map<String, dynamic> json;

    try {
      json = await _apiClient.post(
        ApiConfig.login,
        body: {'email': email.trim(), 'password': password},
      );
    } on ApiException {
      _ensureSessionVersion(version);
      rethrow;
    }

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

    try {
      await _storageOperation(() async {
        _ensureSessionVersion(version);

        await _tokenStorage.saveToken(response.accessToken);
      });
    } on ApiException {
      rethrow;
    } catch (_) {
      _ensureSessionVersion(version);

      throw _storageError();
    }

    _ensureSessionVersion(version);

    _sessionBlocked = false;

    return response;
  }

  Future<T> withAccessToken<T>(
    Future<T> Function(String token) operation,
  ) async {
    final version = _sessionVersion;

    _ensureSessionVersion(version);

    if (_sessionBlocked) {
      throw _missingToken();
    }

    final String? token;

    try {
      token = await _storageOperation(_tokenStorage.readToken);
    } catch (_) {
      _ensureSessionVersion(version);

      throw _storageError();
    }

    _ensureSessionVersion(version);

    if (token == null || token.trim().isEmpty) {
      final error = _missingToken();

      await _invalidateSession(version, error);

      throw error;
    }

    try {
      final result = await operation(token);

      _ensureSessionVersion(version);

      return result;
    } on ApiException catch (error) {
      _ensureSessionVersion(version);

      if (error.isAuthenticationError) {
        await _invalidateSession(version, error);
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
    _ensureSessionVersion(_sessionVersion);

    _sessionVersion++;

    _sessionBlocked = true;

    await _clearStoredToken();
  }

  void dispose() {
    if (_isDisposed) return;

    _isDisposed = true;

    _sessionVersion++;

    _sessionBlocked = true;

    unawaited(_sessionInvalidations.close());
  }
}
