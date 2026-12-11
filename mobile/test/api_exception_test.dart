import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';

void main() {
  group('ApiException', () {
    test('Parses standard API error response', () {
      final exception = ApiException.fromJson({
        'error': {
          'code': 'INVALID_CREDENTIALS',
          'message': 'Email or password is incorrect.',
        },
      }, statusCode: 401);

      expect(exception.code, 'INVALID_CREDENTIALS');
      expect(exception.statusCode, 401);
      expect(exception.isInvalidCredentials, isTrue);
      expect(exception.isAuthenticationError, isFalse);
      expect(exception.userMessage, 'E-posta veya parola hatalı.');
    });

    test('Recognizes expired token', () {
      const exception = ApiException(
        code: 'TOKEN_EXPIRED',
        message: 'Token expired.',
        statusCode: 401,
      );

      expect(exception.isAuthenticationError, isTrue);
      expect(exception.isInvalidCredentials, isFalse);
    });

    test('Recognizes missing and invalid tokens', () {
      for (final code in ['TOKEN_MISSING', 'TOKEN_INVALID']) {
        final exception = ApiException(
          code: code,
          message: 'Invalid session.',
          statusCode: 401,
        );

        expect(exception.isAuthenticationError, isTrue);
      }
    });

    test('Preserves rate limit retry duration', () {
      final exception = ApiException.fromJson(
        {
          'error': {'code': 'RATE_LIMITED', 'message': 'Too many requests.'},
        },
        statusCode: 429,
        retryAfterSeconds: 30,
      );

      expect(exception.isRateLimited, isTrue);
      expect(exception.retryAfterSeconds, 30);
    });

    test('Handles malformed error body safely', () {
      final exception = ApiException.fromJson({}, statusCode: 500);

      expect(exception.code, 'UNKNOWN_ERROR');
      expect(exception.statusCode, 500);
      expect(exception.userMessage, isNotEmpty);
    });

    test('Provides a network error message', () {
      const exception = ApiException(
        code: 'NETWORK_ERROR',
        message: 'Connection failed.',
      );

      expect(
        exception.userMessage,
        'Bağlantı kurulamadı. İnternet bağlantınızı kontrol edin.',
      );
    });

    test('Handles unavailable cooldown service', () {
      const exception = ApiException(
        code: 'COOLDOWN_UNAVAILABLE',
        message: 'Redis unavailable.',
        statusCode: 503,
      );

      expect(exception.isAuthenticationError, isFalse);
      expect(exception.isRateLimited, isFalse);
      expect(
        exception.userMessage,
        'İşlem şu anda gerçekleştirilemiyor. '
        'Lütfen daha sonra tekrar deneyin.',
      );
    });
    test('Handles event persistence failure', () {
      final exception = ApiException.fromJson({
        'error': {
          'code': 'EVENT_NOT_SAVED',
          'message': 'The event could not be saved. Please retry.',
        },
      }, statusCode: 503);

      expect(exception.code, 'EVENT_NOT_SAVED');
      expect(exception.statusCode, 503);
      expect(exception.isAuthenticationError, isFalse);
      expect(exception.isRateLimited, isFalse);
      expect(
        exception.userMessage,
        'Etkileşiminiz kaydedilemedi. '
        'Lütfen tekrar deneyin.',
      );
    });
  });
}
