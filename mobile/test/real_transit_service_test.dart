import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/services/real_auth_service.dart';
import 'package:demandsense_bus/services/real_transit_service.dart';

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';

  const token = 'test-access-token';

  const lineJson = {'id': 1, 'code': '19K', 'name': 'Kampüs / Merkez'};

  const stopsJson = [
    {'id': 100, 'name': 'Esentepe Kampüs Son Durak', 'sequence': 1},
    {'id': 101, 'name': 'Mühendislik Fakültesi Durağı', 'sequence': 2},
    {'id': 102, 'name': 'Serdivan Belediyesi', 'sequence': 3},
    {'id': 103, 'name': 'Kent Meydanı', 'sequence': 4},
    {'id': 104, 'name': 'Sakarya Park', 'sequence': 5},
  ];

  const detailJson = {...lineJson, 'stops': stopsJson};

  late MemoryTokenStorage storage;

  late RealAuthService authService;

  setUp(() async {
    storage = MemoryTokenStorage();

    await storage.saveToken(token);
  });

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

  RealTransitService createService(MockClientHandler handler) {
    final apiClient = ApiClient(client: MockClient(handler), baseUrl: baseUrl);

    addTearDown(apiClient.close);

    authService = RealAuthService(apiClient: apiClient, tokenStorage: storage);

    return RealTransitService(apiClient: apiClient, authService: authService);
  }

  Matcher throwsApiCode(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  group('RealTransitService getLines', () {
    test('Retrieves lines using an authenticated GET request', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        expect(request.method, 'GET');
        expect(request.url.toString(), '$baseUrl/lines');

        expect(request.headers['authorization'], 'Bearer $token');

        expect(request.body, isEmpty);

        return jsonResponse({
          'items': [lineJson],
        }, 200);
      });

      final lines = await service.getLines();

      expect(lines, hasLength(1));
      expect(lines.single.id, 1);
      expect(lines.single.code, '19K');
      expect(lines.single.name, 'Kampüs / Merkez');
      expect(lines.single.stops, isEmpty);

      expect(requestCount, 1);
    });

    test('Supports multiple bus lines', () async {
      final service = createService((request) async {
        return jsonResponse({
          'items': [
            lineJson,
            {'id': 2, 'code': '20K', 'name': 'Example Line'},
          ],
        }, 200);
      });

      final lines = await service.getLines();

      expect(lines, hasLength(2));
      expect(lines[0].id, 1);
      expect(lines[1].id, 2);
    });

    test('Accepts an empty line list', () async {
      final service = createService((request) async {
        return jsonResponse({'items': []}, 200);
      });

      expect(await service.getLines(), isEmpty);
    });

    test('Rejects a response without items', () async {
      final service = createService((request) async {
        return jsonResponse({}, 200);
      });

      await expectLater(service.getLines(), throwsApiCode('INVALID_RESPONSE'));
    });

    test('Rejects items with an invalid type', () async {
      final service = createService((request) async {
        return jsonResponse({'items': 'invalid'}, 200);
      });

      await expectLater(service.getLines(), throwsApiCode('INVALID_RESPONSE'));
    });

    test('Rejects malformed line entries', () async {
      final service = createService((request) async {
        return jsonResponse({
          'items': [
            {'id': 1},
          ],
        }, 200);
      });

      await expectLater(service.getLines(), throwsApiCode('INVALID_RESPONSE'));
    });

    test('Rejects non-object line entries', () async {
      final service = createService((request) async {
        return jsonResponse({
          'items': [42],
        }, 200);
      });

      await expectLater(service.getLines(), throwsApiCode('INVALID_RESPONSE'));
    });
  });

  group('RealTransitService getLineDetail', () {
    test('Retrieves line details and all five pilot stops', () async {
      final service = createService((request) async {
        expect(request.method, 'GET');

        expect(request.url.toString(), '$baseUrl/lines/1');

        expect(request.headers['authorization'], 'Bearer $token');

        return jsonResponse(detailJson, 200);
      });

      final line = await service.getLineDetail(1);

      expect(line.id, 1);
      expect(line.code, '19K');
      expect(line.name, 'Kampüs / Merkez');

      expect(line.stops, hasLength(5));

      expect(line.stops.map((stop) => stop.id).toList(), [
        100,
        101,
        102,
        103,
        104,
      ]);

      expect(line.stops.map((stop) => stop.sequence).toList(), [1, 2, 3, 4, 5]);

      expect(line.stops[1].name, 'Mühendislik Fakültesi Durağı');
    });

    test('Uses the requested line ID in the endpoint', () async {
      final service = createService((request) async {
        expect(request.url.toString(), '$baseUrl/lines/42');

        return jsonResponse({
          'id': 42,
          'code': '42K',
          'name': 'Example Line',
          'stops': [],
        }, 200);
      });

      final line = await service.getLineDetail(42);

      expect(line.id, 42);
      expect(line.stops, isEmpty);
    });

    test('Rejects a missing stops field', () async {
      final service = createService((request) async {
        return jsonResponse(lineJson, 200);
      });

      await expectLater(
        service.getLineDetail(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects an invalid stops field', () async {
      final service = createService((request) async {
        return jsonResponse({...lineJson, 'stops': 'invalid'}, 200);
      });

      await expectLater(
        service.getLineDetail(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects malformed stop entries', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...lineJson,
          'stops': [
            {'id': 101},
          ],
        }, 200);
      });

      await expectLater(
        service.getLineDetail(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects a mismatched response line ID', () async {
      final service = createService((request) async {
        return jsonResponse({...detailJson, 'id': 999}, 200);
      });

      await expectLater(
        service.getLineDetail(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Preserves NOT_FOUND errors from the API', () async {
      final service = createService((request) async {
        return jsonResponse({
          'error': {'code': 'NOT_FOUND', 'message': 'Bus line not found.'},
        }, 404);
      });

      await expectLater(service.getLineDetail(999), throwsApiCode('NOT_FOUND'));

      expect(await storage.readToken(), token);
    });
  });

  group('RealTransitService authentication and errors', () {
    test('Does not request lines without a token', () async {
      await storage.clearToken();

      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return jsonResponse({
          'items': [lineJson],
        }, 200);
      });

      await expectLater(service.getLines(), throwsApiCode('TOKEN_MISSING'));

      expect(requestCount, 0);
    });

    test('Does not request line details without a token', () async {
      await storage.clearToken();

      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return jsonResponse(detailJson, 200);
      });

      await expectLater(
        service.getLineDetail(1),
        throwsApiCode('TOKEN_MISSING'),
      );

      expect(requestCount, 0);
    });

    test('Clears expired tokens returned by the lines API', () async {
      final service = createService((request) async {
        return jsonResponse({
          'error': {'code': 'TOKEN_EXPIRED', 'message': 'Token expired.'},
        }, 401);
      });

      await expectLater(service.getLines(), throwsApiCode('TOKEN_EXPIRED'));

      expect(await storage.readToken(), isNull);
    });

    test('Clears invalid tokens returned by the detail API', () async {
      final service = createService((request) async {
        return jsonResponse({
          'error': {'code': 'TOKEN_INVALID', 'message': 'Invalid token.'},
        }, 401);
      });

      await expectLater(
        service.getLineDetail(1),
        throwsApiCode('TOKEN_INVALID'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Preserves the session on network errors', () async {
      final service = createService((request) async {
        throw http.ClientException('Connection failed.');
      });

      await expectLater(service.getLines(), throwsApiCode('NETWORK_ERROR'));

      expect(await storage.readToken(), token);
    });

    test('Preserves rate limit information', () async {
      final service = createService((request) async {
        return jsonResponse(
          {
            'error': {'code': 'RATE_LIMITED', 'message': 'Too many requests.'},
          },
          429,
          headers: {'retry-after': '30'},
        );
      });

      await expectLater(
        service.getLines(),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'RATE_LIMITED')
              .having(
                (error) => error.retryAfterSeconds,
                'retryAfterSeconds',
                30,
              ),
        ),
      );

      expect(await storage.readToken(), token);
    });

    test('Rejects malformed JSON without clearing the session', () async {
      final service = createService((request) async {
        return http.Response('invalid JSON', 200);
      });

      await expectLater(service.getLines(), throwsApiCode('INVALID_RESPONSE'));

      expect(await storage.readToken(), token);
    });

    test('Discards a pending response after logout', () async {
      final started = Completer<void>();

      final response = Completer<http.Response>();

      final service = createService((request) async {
        started.complete();

        return response.future;
      });

      final pending = service.getLines();

      final assertion = expectLater(
        pending,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await started.future;

      await authService.logout();

      response.complete(
        jsonResponse({
          'items': [lineJson],
        }, 200),
      );

      await assertion;

      expect(await storage.readToken(), isNull);
    });
  });
}
