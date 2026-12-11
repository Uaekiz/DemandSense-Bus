import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';
import 'package:demandsense_bus/services/real_auth_service.dart';

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';

  const userJson = {
    'id': 1,
    'email': 'demo@demandsense.local',
    'display_name': 'Demo User',
    'role': 'user',
  };

  const loginJson = {
    'access_token': 'test-access-token',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': userJson,
  };

  late MemoryTokenStorage storage;

  setUp(() {
    storage = MemoryTokenStorage();
  });

  http.Response jsonResponse(Map<String, dynamic> body, int statusCode) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  RealAuthService createService(MockClientHandler handler) {
    final apiClient = ApiClient(client: MockClient(handler), baseUrl: baseUrl);

    addTearDown(apiClient.close);

    return RealAuthService(apiClient: apiClient, tokenStorage: storage);
  }

  Matcher throwsApiCode(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  group('RealAuthService login', () {
    test('Sends credentials and stores the access token', () async {
      final service = createService((request) async {
        expect(request.method, 'POST');

        expect(request.url.toString(), '$baseUrl/auth/login');

        expect(request.headers.containsKey('authorization'), isFalse);

        expect(jsonDecode(request.body), {
          'email': 'demo@demandsense.local',
          'password': 'Demo1234!',
        });

        return jsonResponse(loginJson, 200);
      });

      final response = await service.login(
        email: ' demo@demandsense.local ',
        password: 'Demo1234!',
      );

      expect(response.user.id, 1);
      expect(response.user.displayName, 'Demo User');
      expect(response.expiresIn, 3600);
      expect(response.tokenType, 'bearer');

      expect(await storage.readToken(), 'test-access-token');
    });

    test('Rejects invalid credentials without storing a token', () async {
      final service = createService((request) async {
        return jsonResponse({
          'error': {
            'code': 'INVALID_CREDENTIALS',
            'message': 'Incorrect credentials.',
          },
        }, 401);
      });

      await expectLater(
        service.login(
          email: 'demo@demandsense.local',
          password: 'wrong-password',
        ),
        throwsApiCode('INVALID_CREDENTIALS'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Clears an existing token before a new login', () async {
      await storage.saveToken('old-token');

      final service = createService((request) async {
        expect(await storage.readToken(), isNull);

        return jsonResponse(loginJson, 200);
      });

      await service.login(
        email: 'demo@demandsense.local',
        password: 'Demo1234!',
      );

      expect(await storage.readToken(), 'test-access-token');
    });

    test('Rejects an empty access token', () async {
      final service = createService((request) async {
        return jsonResponse({...loginJson, 'access_token': ''}, 200);
      });

      await expectLater(
        service.login(email: 'demo@demandsense.local', password: 'Demo1234!'),
        throwsApiCode('INVALID_RESPONSE'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Rejects an unsupported token type', () async {
      final service = createService((request) async {
        return jsonResponse({...loginJson, 'token_type': 'unsupported'}, 200);
      });

      await expectLater(
        service.login(email: 'demo@demandsense.local', password: 'Demo1234!'),
        throwsApiCode('INVALID_RESPONSE'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Rejects a non-positive token lifetime', () async {
      final service = createService((request) async {
        return jsonResponse({...loginJson, 'expires_in': 0}, 200);
      });

      await expectLater(
        service.login(email: 'demo@demandsense.local', password: 'Demo1234!'),
        throwsApiCode('INVALID_RESPONSE'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Rejects malformed authentication payloads', () async {
      final service = createService((request) async {
        return jsonResponse({'access_token': 'test-access-token'}, 200);
      });

      await expectLater(
        service.login(email: 'demo@demandsense.local', password: 'Demo1234!'),
        throwsApiCode('INVALID_RESPONSE'),
      );

      expect(await storage.readToken(), isNull);
    });
  });

  group('RealAuthService session', () {
    test('Retrieves the current user using a stored token', () async {
      await storage.saveToken('stored-token');

      final service = createService((request) async {
        expect(request.method, 'GET');

        expect(request.url.toString(), '$baseUrl/auth/me');

        expect(request.headers['authorization'], 'Bearer stored-token');

        return jsonResponse(userJson, 200);
      });

      final user = await service.getCurrentUser();

      expect(user.id, 1);
      expect(user.displayName, 'Demo User');
      expect(user.role, 'user');
    });

    test('Rejects requests without a stored token', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return jsonResponse(userJson, 200);
      });

      await expectLater(
        service.getCurrentUser(),
        throwsApiCode('TOKEN_MISSING'),
      );

      expect(requestCount, 0);
    });

    test('Clears an expired token', () async {
      await storage.saveToken('expired-token');

      final service = createService((request) async {
        return jsonResponse({
          'error': {'code': 'TOKEN_EXPIRED', 'message': 'Token expired.'},
        }, 401);
      });

      await expectLater(
        service.getCurrentUser(),
        throwsApiCode('TOKEN_EXPIRED'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Clears an invalid token', () async {
      await storage.saveToken('invalid-token');

      final service = createService((request) async {
        return jsonResponse({
          'error': {'code': 'TOKEN_INVALID', 'message': 'Invalid token.'},
        }, 401);
      });

      await expectLater(
        service.getCurrentUser(),
        throwsApiCode('TOKEN_INVALID'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Preserves token after a network failure', () async {
      await storage.saveToken('stored-token');

      final service = createService((request) async {
        throw http.ClientException('Connection failed');
      });

      await expectLater(
        service.getCurrentUser(),
        throwsApiCode('NETWORK_ERROR'),
      );

      expect(await storage.readToken(), 'stored-token');
    });

    test('Rejects malformed user responses', () async {
      await storage.saveToken('stored-token');

      final service = createService((request) async {
        return jsonResponse({'id': 'invalid'}, 200);
      });

      await expectLater(
        service.getCurrentUser(),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Logout clears token without an API request', () async {
      await storage.saveToken('stored-token');

      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return jsonResponse({}, 200);
      });

      await service.logout();

      expect(await storage.readToken(), isNull);
      expect(requestCount, 0);
    });

    test('Repeated logout is safe', () async {
      final service = createService((request) async {
        return jsonResponse({}, 200);
      });

      await service.logout();
      await service.logout();

      expect(await storage.readToken(), isNull);
    });
  });

  group('RealAuthService concurrency', () {
    test('Logout cancels a pending login', () async {
      final requestStarted = Completer<void>();
      final responseCompleter = Completer<http.Response>();

      final service = createService((request) {
        requestStarted.complete();

        return responseCompleter.future;
      });

      final loginFuture = service.login(
        email: 'demo@demandsense.local',
        password: 'Demo1234!',
      );

      final assertion = expectLater(
        loginFuture,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await requestStarted.future;

      await service.logout();

      responseCompleter.complete(jsonResponse(loginJson, 200));

      await assertion;

      expect(await storage.readToken(), isNull);
    });

    test('A newer login replaces an older pending login', () async {
      final firstRequestStarted = Completer<void>();
      final firstResponse = Completer<http.Response>();

      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        if (requestCount == 1) {
          firstRequestStarted.complete();

          return firstResponse.future;
        }

        return jsonResponse({...loginJson, 'access_token': 'new-token'}, 200);
      });

      final oldLogin = service.login(
        email: 'demo@demandsense.local',
        password: 'Demo1234!',
      );

      final assertion = expectLater(
        oldLogin,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await firstRequestStarted.future;

      await service.login(
        email: 'demo@demandsense.local',
        password: 'Demo1234!',
      );

      firstResponse.complete(
        jsonResponse({...loginJson, 'access_token': 'old-token'}, 200),
      );

      await assertion;

      expect(await storage.readToken(), 'new-token');
    });

    test('An old unauthorized response cannot clear a new session', () async {
      await storage.saveToken('old-token');

      final requestStarted = Completer<void>();
      final oldResponse = Completer<http.Response>();

      final service = createService((request) async {
        if (request.url.path.endsWith('/auth/me')) {
          requestStarted.complete();

          return oldResponse.future;
        }

        return jsonResponse({...loginJson, 'access_token': 'new-token'}, 200);
      });

      final oldRequest = service.getCurrentUser();

      final assertion = expectLater(
        oldRequest,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await requestStarted.future;

      await service.login(
        email: 'demo@demandsense.local',
        password: 'Demo1234!',
      );

      oldResponse.complete(
        jsonResponse({
          'error': {'code': 'TOKEN_EXPIRED', 'message': 'Expired token.'},
        }, 401),
      );

      await assertion;

      expect(await storage.readToken(), 'new-token');
    });

    test('Cancels a pending protected request after logout', () async {
      await storage.saveToken('stored-token');

      final requestStarted = Completer<void>();
      final responseCompleter = Completer<http.Response>();

      final service = createService((request) {
        requestStarted.complete();

        return responseCompleter.future;
      });

      final pendingRequest = service.getCurrentUser();

      final assertion = expectLater(
        pendingRequest,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await requestStarted.future;

      await service.logout();

      responseCompleter.complete(jsonResponse(userJson, 200));

      await assertion;

      expect(await storage.readToken(), isNull);
    });
  });

  group('RealAuthService protected operations', () {
    test('Provides the stored token to a protected operation', () async {
      await storage.saveToken('stored-token');

      final service = createService((request) async {
        return jsonResponse({}, 200);
      });

      final result = await service.withAccessToken((token) async {
        expect(token, 'stored-token');

        return 42;
      });

      expect(result, 42);
    });

    test('Clears token when a protected operation returns 401', () async {
      await storage.saveToken('stored-token');

      final service = createService((request) async {
        return jsonResponse({}, 200);
      });

      await expectLater(
        service.withAccessToken<void>((token) async {
          throw const ApiException(
            code: 'TOKEN_EXPIRED',
            message: 'Token expired.',
            statusCode: 401,
          );
        }),
        throwsApiCode('TOKEN_EXPIRED'),
      );

      expect(await storage.readToken(), isNull);
    });
  });
}
