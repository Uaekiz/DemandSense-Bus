import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/services/real_auth_service.dart';

class FailingTokenStorage extends MemoryTokenStorage {
  bool failClear = false;
  bool failRead = false;

  @override
  Future<void> clearToken() async {
    if (failClear) {
      throw StateError('Storage deletion failed.');
    }

    await super.clearToken();
  }

  @override
  Future<String?> readToken() async {
    if (failRead) {
      throw StateError('Storage read failed.');
    }

    return super.readToken();
  }
}

void main() {
  const token = 'stored-token';

  late FailingTokenStorage storage;
  late RealAuthService service;
  late List<ApiException> notifications;

  setUp(() async {
    storage = FailingTokenStorage();

    await storage.saveToken(token);

    notifications = [];

    final client = ApiClient(
      client: MockClient((_) async => http.Response('{}', 200)),
    );

    service = RealAuthService(apiClient: client, tokenStorage: storage);

    final subscription = service.sessionInvalidations.listen(notifications.add);

    addTearDown(() async {
      await subscription.cancel();

      service.dispose();

      client.close();
    });
  });

  const expiredError = ApiException(
    code: 'TOKEN_EXPIRED',
    message: 'Token expired.',
    statusCode: 401,
  );

  Matcher throwsApiCode(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  Future<void> flushNotifications() async {
    await Future<void>.delayed(Duration.zero);
  }

  test('Authentication failure publishes session invalidation', () async {
    await expectLater(
      service.withAccessToken<void>((_) async {
        throw expiredError;
      }),
      throwsApiCode('TOKEN_EXPIRED'),
    );

    await flushNotifications();

    expect(notifications, hasLength(1));
    expect(notifications.single.code, 'TOKEN_EXPIRED');
    expect(await storage.readToken(), isNull);
  });

  test('Network failure does not invalidate the session', () async {
    await expectLater(
      service.withAccessToken<void>((_) async {
        throw const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Connection failed.',
        );
      }),
      throwsApiCode('NETWORK_ERROR'),
    );

    await flushNotifications();

    expect(notifications, isEmpty);
    expect(await storage.readToken(), token);
  });

  test('Rate limiting does not invalidate the session', () async {
    await expectLater(
      service.withAccessToken<void>((_) async {
        throw const ApiException(
          code: 'RATE_LIMITED',
          message: 'Too many requests.',
          statusCode: 429,
          retryAfterSeconds: 30,
        );
      }),
      throwsApiCode('RATE_LIMITED'),
    );

    await flushNotifications();

    expect(notifications, isEmpty);
    expect(await storage.readToken(), token);
  });

  test('Manual logout does not publish automatic invalidation', () async {
    await service.logout();

    await flushNotifications();

    expect(notifications, isEmpty);
    expect(await storage.readToken(), isNull);
  });

  test('Missing token publishes only one invalidation', () async {
    await storage.clearToken();

    for (var i = 0; i < 3; i++) {
      await expectLater(
        service.withAccessToken<void>((_) async {}),
        throwsApiCode('TOKEN_MISSING'),
      );
    }

    await flushNotifications();

    expect(notifications, hasLength(1));
    expect(notifications.single.code, 'TOKEN_MISSING');
  });

  test('Concurrent authentication failures invalidate session once', () async {
    final bothStarted = Completer<void>();
    final release = Completer<void>();

    var startedCount = 0;

    Future<void> operation(String token) async {
      startedCount++;

      if (startedCount == 2) {
        bothStarted.complete();
      }

      await release.future;

      throw expiredError;
    }

    final first = service.withAccessToken(operation);
    final second = service.withAccessToken(operation);

    final firstAssertion = expectLater(
      first,
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          anyOf('TOKEN_EXPIRED', 'REQUEST_CANCELLED'),
        ),
      ),
    );

    final secondAssertion = expectLater(
      second,
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          anyOf('TOKEN_EXPIRED', 'REQUEST_CANCELLED'),
        ),
      ),
    );

    await bothStarted.future;

    release.complete();

    await Future.wait([firstAssertion, secondAssertion]);

    await flushNotifications();

    expect(notifications, hasLength(1));
    expect(notifications.single.code, 'TOKEN_EXPIRED');
    expect(await storage.readToken(), isNull);
  });

  test('Failed logout blocks further use of stored token', () async {
    storage.failClear = true;

    await expectLater(service.logout(), throwsApiCode('TOKEN_STORAGE_ERROR'));

    expect(await storage.readToken(), token);

    var operationExecuted = false;

    await expectLater(
      service.withAccessToken<void>((_) async {
        operationExecuted = true;
      }),
      throwsApiCode('TOKEN_MISSING'),
    );

    expect(operationExecuted, isFalse);
  });

  test(
    'Failed invalidation reports storage error and blocks session',
    () async {
      storage.failClear = true;

      await expectLater(
        service.withAccessToken<void>((_) async {
          throw expiredError;
        }),
        throwsApiCode('TOKEN_STORAGE_ERROR'),
      );

      await flushNotifications();

      expect(notifications, hasLength(1));
      expect(notifications.single.code, 'TOKEN_STORAGE_ERROR');

      expect(await storage.readToken(), token);

      var operationExecuted = false;

      await expectLater(
        service.withAccessToken<void>((_) async {
          operationExecuted = true;
        }),
        throwsApiCode('TOKEN_MISSING'),
      );

      expect(operationExecuted, isFalse);
    },
  );

  test('Storage read failure is reported without using a token', () async {
    storage.failRead = true;

    var operationExecuted = false;

    await expectLater(
      service.withAccessToken<void>((_) async {
        operationExecuted = true;
      }),
      throwsApiCode('TOKEN_STORAGE_ERROR'),
    );

    expect(operationExecuted, isFalse);

    await flushNotifications();

    expect(notifications, isEmpty);
  });

  test('Token deletion can be retried after storage recovery', () async {
    storage.failClear = true;

    await expectLater(service.logout(), throwsApiCode('TOKEN_STORAGE_ERROR'));

    storage.failClear = false;

    await service.logout();

    expect(await storage.readToken(), isNull);
  });

  test(
    'Disposed authentication service rejects protected operations',
    () async {
      service.dispose();

      var operationExecuted = false;

      await expectLater(
        service.withAccessToken<void>((_) async {
          operationExecuted = true;
        }),
        throwsApiCode('REQUEST_CANCELLED'),
      );

      expect(operationExecuted, isFalse);
    },
  );
}
