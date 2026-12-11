import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/models/demand_result.dart';

import 'package:demandsense_bus/services/real_auth_service.dart';
import 'package:demandsense_bus/services/real_demand_service.dart';

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';

  const token = 'test-access-token';

  const windowStart = '2026-12-06T12:15:00Z';
  const windowEnd = '2026-12-06T12:30:00Z';

  const disclaimer =
      'Estimated from in-app interest. '
      'Not a passenger count or vehicle occupancy.';

  const demandJson = {
    'line_id': 1,
    'category': 'BUSIER',
    'label': 'Busier than usual',
    'current_score': 13,
    'baseline_score': 10.0,
    'ratio': 1.3,
    'window': {'start': windowStart, 'end': windowEnd},
    'calculated_at': windowEnd,
    'disclaimer': disclaimer,
  };

  final insufficientJson = {
    ...demandJson,
    'category': 'INSUFFICIENT_DATA',
    'label': 'Insufficient reference data',
    'current_score': 4,
    'baseline_score': null,
    'ratio': null,
  };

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

  http.Response errorResponse(
    String code,
    int statusCode, {
    Map<String, String> headers = const {},
  }) {
    return jsonResponse(
      {
        'error': {'code': code, 'message': 'Request failed.'},
      },
      statusCode,
      headers: headers,
    );
  }

  RealDemandService createService(MockClientHandler handler) {
    final apiClient = ApiClient(client: MockClient(handler), baseUrl: baseUrl);

    addTearDown(apiClient.close);

    authService = RealAuthService(apiClient: apiClient, tokenStorage: storage);

    return RealDemandService(apiClient: apiClient, authService: authService);
  }

  Matcher throwsApiCode(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  group('RealDemandService request and response', () {
    test('Retrieves demand using authenticated GET request', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        expect(request.method, 'GET');

        expect(request.url.toString(), '$baseUrl/lines/1/demand');

        expect(request.headers['authorization'], 'Bearer $token');

        expect(request.body, isEmpty);

        return jsonResponse(demandJson, 200);
      });

      final result = await service.getDemand(1);

      expect(result.lineId, 1);
      expect(result.category, DemandCategory.busier);
      expect(result.label, 'Busier than usual');
      expect(result.currentScore, 13);
      expect(result.baselineScore, 10.0);
      expect(result.ratio, 1.3);
      expect(result.disclaimer, disclaimer);

      expect(result.window.start, DateTime.parse(windowStart));

      expect(result.window.end, DateTime.parse(windowEnd));

      expect(result.calculatedAt, DateTime.parse(windowEnd));

      expect(
        result.window.end.difference(result.window.start),
        const Duration(minutes: 15),
      );

      expect(requestCount, 1);
    });

    test('Uses the requested line ID in the endpoint', () async {
      final service = createService((request) async {
        expect(request.url.toString(), '$baseUrl/lines/42/demand');

        return jsonResponse({...demandJson, 'line_id': 42}, 200);
      });

      final result = await service.getDemand(42);

      expect(result.lineId, 42);
    });

    test('Supports quieter demand category', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'category': 'QUIETER',
          'label': 'Quieter than usual',
          'current_score': 7,
          'ratio': 0.7,
        }, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.quieter);
      expect(result.category.displayText, 'Normalden sakin');
      expect(result.ratio, 0.7);
    });

    test('Supports normal demand at lower boundary', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'category': 'NORMAL',
          'label': 'Normal',
          'current_score': 8,
          'ratio': 0.8,
        }, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.normal);
      expect(result.ratio, 0.8);
    });

    test('Supports normal demand at upper boundary', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'category': 'NORMAL',
          'label': 'Normal',
          'current_score': 12,
          'ratio': 1.2,
        }, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.normal);
      expect(result.ratio, 1.2);
    });

    test('Supports missing historical baseline', () async {
      final service = createService((request) async {
        return jsonResponse(insufficientJson, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.insufficientData);

      expect(result.currentScore, 4);
      expect(result.baselineScore, isNull);
      expect(result.ratio, isNull);
    });

    test('Supports zero historical baseline', () async {
      final service = createService((request) async {
        return jsonResponse({...insufficientJson, 'baseline_score': 0}, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.insufficientData);

      expect(result.baselineScore, 0.0);
      expect(result.ratio, isNull);
    });

    test('Supports zero current demand with positive baseline', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'category': 'QUIETER',
          'label': 'Quieter than usual',
          'current_score': 0,
          'ratio': 0,
        }, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.quieter);
      expect(result.currentScore, 0);
      expect(result.ratio, 0.0);
    });

    test('Uses category independently of the server label', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'label': 'Normalden yoğun'}, 200);
      });

      final result = await service.getDemand(1);

      expect(result.category, DemandCategory.busier);
      expect(result.label, 'Normalden yoğun');
    });
  });

  group('RealDemandService response validation', () {
    test('Rejects missing required fields', () async {
      final service = createService((request) async {
        return jsonResponse({'line_id': 1}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects missing baseline score field', () async {
      final payload = Map<String, dynamic>.from(insufficientJson)
        ..remove('baseline_score');

      final service = createService((request) async {
        return jsonResponse(payload, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects missing ratio field', () async {
      final payload = Map<String, dynamic>.from(insufficientJson)
        ..remove('ratio');

      final service = createService((request) async {
        return jsonResponse(payload, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects mismatched response line ID', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'line_id': 999}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects unknown demand categories', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'category': 'UNKNOWN_CATEGORY',
        }, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects negative current scores', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'current_score': -1}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects negative historical baselines', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'baseline_score': -10}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects negative demand ratios', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'ratio': -1.3}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects invalid window timestamps', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'window': {'start': 'invalid-timestamp', 'end': windowEnd},
        }, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects reversed demand window', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'window': {'start': windowEnd, 'end': windowStart},
        }, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects invalid calculation timestamps', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'calculated_at': 'invalid-timestamp',
        }, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects missing disclaimer', () async {
      final payload = Map<String, dynamic>.from(demandJson)
        ..remove('disclaimer');

      final service = createService((request) async {
        return jsonResponse(payload, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects blank disclaimer', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'disclaimer': '   '}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects insufficient data with positive baseline', () async {
      final service = createService((request) async {
        return jsonResponse({...insufficientJson, 'baseline_score': 10}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects insufficient data with non-null ratio', () async {
      final service = createService((request) async {
        return jsonResponse({...insufficientJson, 'ratio': 0.4}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects normal category without historical baseline', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...demandJson,
          'category': 'NORMAL',
          'baseline_score': null,
          'ratio': null,
        }, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects valid demand category without ratio', () async {
      final service = createService((request) async {
        return jsonResponse({...demandJson, 'ratio': null}, 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });
  });

  group('RealDemandService authentication and API errors', () {
    test('Does not request demand without an access token', () async {
      await storage.clearToken();

      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return jsonResponse(demandJson, 200);
      });

      await expectLater(service.getDemand(1), throwsApiCode('TOKEN_MISSING'));

      expect(requestCount, 0);
    });

    test('Clears expired access tokens', () async {
      final service = createService((request) async {
        return errorResponse('TOKEN_EXPIRED', 401);
      });

      await expectLater(service.getDemand(1), throwsApiCode('TOKEN_EXPIRED'));

      expect(await storage.readToken(), isNull);
    });

    test('Clears invalid access tokens', () async {
      final service = createService((request) async {
        return errorResponse('TOKEN_INVALID', 401);
      });

      await expectLater(service.getDemand(1), throwsApiCode('TOKEN_INVALID'));

      expect(await storage.readToken(), isNull);
    });

    test('Preserves NOT_FOUND errors', () async {
      final service = createService((request) async {
        return errorResponse('NOT_FOUND', 404);
      });

      await expectLater(service.getDemand(999), throwsApiCode('NOT_FOUND'));

      expect(await storage.readToken(), token);
    });

    test('Preserves the session on network errors', () async {
      final service = createService((request) async {
        throw http.ClientException('Connection failed.');
      });

      await expectLater(service.getDemand(1), throwsApiCode('NETWORK_ERROR'));

      expect(await storage.readToken(), token);
    });

    test('Preserves rate limit and retry information', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return errorResponse(
          'RATE_LIMITED',
          429,
          headers: {'retry-after': '30'},
        );
      });

      await expectLater(
        service.getDemand(1),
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

      expect(requestCount, 1);
      expect(await storage.readToken(), token);
    });

    test('Rejects malformed JSON without clearing the session', () async {
      final service = createService((request) async {
        return http.Response('invalid JSON', 200);
      });

      await expectLater(
        service.getDemand(1),
        throwsApiCode('INVALID_RESPONSE'),
      );

      expect(await storage.readToken(), token);
    });

    test('Discards pending demand response after logout', () async {
      final started = Completer<void>();

      final response = Completer<http.Response>();

      final service = createService((request) async {
        started.complete();

        return response.future;
      });

      final pending = service.getDemand(1);

      final assertion = expectLater(
        pending,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await started.future;

      await authService.logout();

      response.complete(jsonResponse(demandJson, 200));

      await assertion;

      expect(await storage.readToken(), isNull);
    });
  });
}
