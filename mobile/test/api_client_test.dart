import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';

  ApiClient createClient(
    MockClientHandler handler, {
    Duration timeout = const Duration(seconds: 15),
  }) {
    final client = ApiClient(
      client: MockClient(handler),
      baseUrl: baseUrl,
      timeout: timeout,
    );

    addTearDown(client.close);

    return client;
  }

  http.Response jsonResponse(
    Map<String, dynamic> body,
    int statusCode, {
    Map<String, String> headers = const {},
  }) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8', ...headers},
    );
  }

  group('ApiClient requests', () {
    test('Builds correct endpoint URL', () async {
      final client = createClient((request) async {
        expect(request.url.toString(), '$baseUrl/lines');

        expect(request.method, 'GET');

        return jsonResponse({'items': []}, 200);
      });

      final result = await client.get('/lines');

      expect(result['items'], isEmpty);
    });

    test('Supports paths without a leading slash', () async {
      final client = createClient((request) async {
        expect(request.url.toString(), '$baseUrl/lines/1');

        return jsonResponse({'id': 1}, 200);
      });

      final result = await client.get('lines/1');

      expect(result['id'], 1);
    });

    test('Removes trailing slash from base URL', () async {
      final client = ApiClient(
        baseUrl: '$baseUrl/',
        client: MockClient((request) async {
          expect(request.url.toString(), '$baseUrl/lines');

          return jsonResponse({'items': []}, 200);
        }),
      );

      addTearDown(client.close);

      await client.get('/lines');
    });

    test('Adds bearer authorization header', () async {
      final client = createClient((request) async {
        expect(request.headers['authorization'], 'Bearer test-access-token');

        return jsonResponse({'id': 1}, 200);
      });

      await client.get('/auth/me', accessToken: 'test-access-token');
    });

    test('Does not add authorization without a token', () async {
      final client = createClient((request) async {
        expect(request.headers.containsKey('authorization'), isFalse);

        return jsonResponse({}, 200);
      });

      await client.get('/health');
    });

    test('Sends JSON POST body correctly', () async {
      final client = createClient((request) async {
        expect(request.method, 'POST');

        expect(request.headers['content-type'], contains('application/json'));

        expect(jsonDecode(request.body), {
          'email': 'demo@demandsense.local',
          'password': 'Demo1234!',
        });

        return jsonResponse({'access_token': 'test-access-token'}, 200);
      });

      final response = await client.post(
        '/auth/login',
        body: {'email': 'demo@demandsense.local', 'password': 'Demo1234!'},
      );

      expect(response['access_token'], 'test-access-token');
    });

    test('Preserves Turkish characters in responses', () async {
      final client = createClient((request) async {
        return jsonResponse({'name': 'Mühendislik Fakültesi Durağı'}, 200);
      });

      final result = await client.get('/lines/1');

      expect(result['name'], 'Mühendislik Fakültesi Durağı');
    });
  });

  group('ApiClient error handling', () {
    test('Parses invalid credentials error', () async {
      final client = createClient((request) async {
        return jsonResponse({
          'error': {
            'code': 'INVALID_CREDENTIALS',
            'message': 'Incorrect credentials.',
          },
        }, 401);
      });

      await expectLater(
        client.post('/auth/login', body: {}),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'INVALID_CREDENTIALS')
              .having((error) => error.statusCode, 'statusCode', 401),
        ),
      );
    });

    test('Parses expired token error', () async {
      final client = createClient((request) async {
        return jsonResponse({
          'error': {'code': 'TOKEN_EXPIRED', 'message': 'Token expired.'},
        }, 401);
      });

      await expectLater(
        client.get('/auth/me'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'TOKEN_EXPIRED')
              .having(
                (error) => error.isAuthenticationError,
                'isAuthenticationError',
                isTrue,
              ),
        ),
      );
    });

    test('Reads Retry-After on rate limit errors', () async {
      final client = createClient((request) async {
        return jsonResponse(
          {
            'error': {'code': 'RATE_LIMITED', 'message': 'Too many requests.'},
          },
          429,
          headers: {'retry-after': '30'},
        );
      });

      await expectLater(
        client.get('/lines'),
        throwsA(
          isA<ApiException>()
              .having((error) => error.isRateLimited, 'isRateLimited', isTrue)
              .having(
                (error) => error.retryAfterSeconds,
                'retryAfterSeconds',
                30,
              ),
        ),
      );
    });

    test('Uses fallback for non-JSON error responses', () async {
      final client = createClient((request) async {
        return http.Response('<html>Not Found</html>', 404);
      });

      await expectLater(
        client.get('/lines/999'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'NOT_FOUND',
          ),
        ),
      );
    });

    test('Rejects malformed successful JSON responses', () async {
      final client = createClient((request) async {
        return http.Response('invalid-json', 200);
      });

      await expectLater(
        client.get('/lines'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'INVALID_RESPONSE',
          ),
        ),
      );
    });

    test('Rejects unexpected top-level JSON arrays', () async {
      final client = createClient((request) async {
        return http.Response('[]', 200);
      });

      await expectLater(
        client.get('/lines'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'INVALID_RESPONSE',
          ),
        ),
      );
    });

    test('Handles network failures', () async {
      final client = createClient((request) async {
        throw http.ClientException('Connection failed');
      });

      await expectLater(
        client.get('/lines'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'NETWORK_ERROR',
          ),
        ),
      );
    });

    test('Handles request timeout', () async {
      final client = createClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 150));

        return jsonResponse({}, 200);
      }, timeout: const Duration(milliseconds: 20));

      await expectLater(
        client.get('/lines'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'REQUEST_TIMEOUT',
          ),
        ),
      );
    });

    test('Does not automatically retry failed POST requests', () async {
      var requestCount = 0;

      final client = createClient((request) async {
        requestCount++;

        throw http.ClientException('Connection failed');
      });

      await expectLater(
        client.post(
          '/events',
          body: {'event_type': 'LINE_TRACKING', 'line_id': 1},
        ),
        throwsA(isA<ApiException>()),
      );

      expect(requestCount, 1);
    });

    test('Treats suppressed cooldown as a successful response', () async {
      final client = createClient((request) async {
        return jsonResponse({
          'event_id': null,
          'status': 'SUPPRESSED_COOLDOWN',
          'points': 0,
          'server_timestamp': '2026-11-30T12:00:00Z',
          'retry_after_seconds': 650,
        }, 200);
      });

      final result = await client.post(
        '/events',
        body: {'event_type': 'LINE_TRACKING', 'line_id': 1},
      );

      expect(result['status'], 'SUPPRESSED_COOLDOWN');
      expect(result['event_id'], isNull);
      expect(result['points'], 0);
    });

    test('Parses cooldown service unavailable error', () async {
      final client = createClient((request) async {
        return jsonResponse({
          'error': {
            'code': 'COOLDOWN_UNAVAILABLE',
            'message': 'Redis unavailable.',
          },
        }, 503);
      });

      await expectLater(
        client.post('/events', body: {}),
        throwsA(
          isA<ApiException>().having(
            (error) => error.code,
            'code',
            'COOLDOWN_UNAVAILABLE',
          ),
        ),
      );
    });
  });
}
