import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/real_auth_service.dart';
import 'package:demandsense_bus/services/real_event_service.dart';

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';

  const token = 'test-access-token';

  const timestamp = '2026-12-06T12:30:00Z';
  const cooldownUntil = '2026-12-06T12:45:00Z';

  const acceptedJson = {
    'event_id': 5021,
    'status': 'ACCEPTED',
    'points': 1,
    'server_timestamp': timestamp,
    'cooldown_until': cooldownUntil,
  };

  const notEligibleJson = {
    'event_id': 5022,
    'status': 'NOT_ELIGIBLE',
    'points': 0,
    'server_timestamp': timestamp,
  };

  const suppressedJson = {
    'event_id': null,
    'status': 'SUPPRESSED_COOLDOWN',
    'points': 0,
    'server_timestamp': timestamp,
    'retry_after_seconds': 600,
  };

  final stopEvent = InteractionEvent.stopView(
    lineId: 1,
    stopId: 101,
    dwellSeconds: 4.2,
  );

  final shortStopEvent = InteractionEvent.stopView(
    lineId: 1,
    stopId: 101,
    dwellSeconds: 2.9,
  );

  final trackingEvent = InteractionEvent.lineTracking(lineId: 1);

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

  RealEventService createService(MockClientHandler handler) {
    final apiClient = ApiClient(client: MockClient(handler), baseUrl: baseUrl);

    addTearDown(apiClient.close);

    authService = RealAuthService(apiClient: apiClient, tokenStorage: storage);

    return RealEventService(apiClient: apiClient, authService: authService);
  }

  Matcher throwsApiCode(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  group('RealEventService request and response', () {
    test('Sends authenticated stop view with exact request body', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        expect(request.method, 'POST');

        expect(request.url.toString(), '$baseUrl/events');

        expect(request.headers['authorization'], 'Bearer $token');

        expect(jsonDecode(request.body), {
          'event_type': 'STOP_VIEW',
          'line_id': 1,
          'stop_id': 101,
          'dwell_seconds': 4.2,
        });

        return jsonResponse(acceptedJson, 200);
      });

      final result = await service.submitEvent(stopEvent);

      expect(result.status, EventStatus.accepted);
      expect(result.eventId, 5021);
      expect(result.points, 1);

      expect(result.serverTimestamp, DateTime.parse(timestamp));

      expect(result.cooldownUntil, DateTime.parse(cooldownUntil));

      expect(result.retryAfterSeconds, isNull);
      expect(requestCount, 1);
    });

    test('Sends short stop views without client-side suppression', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        expect(jsonDecode(request.body), {
          'event_type': 'STOP_VIEW',
          'line_id': 1,
          'stop_id': 101,
          'dwell_seconds': 2.9,
        });

        return jsonResponse(notEligibleJson, 200);
      });

      final result = await service.submitEvent(shortStopEvent);

      expect(result.status, EventStatus.notEligible);
      expect(result.eventId, 5022);
      expect(result.points, 0);
      expect(result.cooldownUntil, isNull);
      expect(result.retryAfterSeconds, isNull);

      expect(requestCount, 1);
    });

    test('Sends line tracking without stop or dwell fields', () async {
      final service = createService((request) async {
        expect(request.method, 'POST');

        expect(jsonDecode(request.body), {
          'event_type': 'LINE_TRACKING',
          'line_id': 1,
        });

        return jsonResponse({...acceptedJson, 'points': 3}, 200);
      });

      final result = await service.submitEvent(trackingEvent);

      expect(result.status, EventStatus.accepted);
      expect(result.points, 3);
    });

    test('Supports the v0.4 two-point tracking upgrade', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...acceptedJson,
          'event_id': 5023,
          'points': 2,
          'server_timestamp': '2026-12-06T12:33:00Z',
          'cooldown_until': '2026-12-06T12:48:00Z',
        }, 200);
      });

      final result = await service.submitEvent(trackingEvent);

      expect(result.status, EventStatus.accepted);
      expect(result.eventId, 5023);
      expect(result.points, 2);

      expect(
        result.cooldownUntil!.difference(result.serverTimestamp),
        const Duration(seconds: 900),
      );
    });

    test('Treats suppressed stop views as successful responses', () async {
      final service = createService((request) async {
        return jsonResponse(suppressedJson, 200);
      });

      final result = await service.submitEvent(stopEvent);

      expect(result.status, EventStatus.suppressedCooldown);
      expect(result.eventId, isNull);
      expect(result.points, 0);
      expect(result.cooldownUntil, isNull);
      expect(result.retryAfterSeconds, 600);
    });

    test('Treats suppressed line tracking as successful response', () async {
      final service = createService((request) async {
        return jsonResponse(suppressedJson, 200);
      });

      final result = await service.submitEvent(trackingEvent);

      expect(result.status, EventStatus.suppressedCooldown);
      expect(result.points, 0);
      expect(result.retryAfterSeconds, 600);

      expect(await storage.readToken(), token);
    });
  });

  group('RealEventService response validation', () {
    test('Rejects missing required response fields', () async {
      final service = createService((request) async {
        return jsonResponse({'status': 'ACCEPTED'}, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects unknown event statuses', () async {
      final service = createService((request) async {
        return jsonResponse({...acceptedJson, 'status': 'UNKNOWN_STATUS'}, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects invalid server timestamps', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...acceptedJson,
          'server_timestamp': 'invalid-timestamp',
        }, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects accepted events without an event ID', () async {
      final service = createService((request) async {
        return jsonResponse({...acceptedJson, 'event_id': null}, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects accepted events without cooldown metadata', () async {
      final service = createService((request) async {
        return jsonResponse({...acceptedJson, 'cooldown_until': null}, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects invalid cooldown timestamps', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...acceptedJson,
          'cooldown_until': timestamp,
        }, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects incorrect points for accepted stop views', () async {
      final service = createService((request) async {
        return jsonResponse({...acceptedJson, 'points': 3}, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects invalid points for accepted line tracking', () async {
      final service = createService((request) async {
        return jsonResponse({...acceptedJson, 'points': 4}, 200);
      });

      await expectLater(
        service.submitEvent(trackingEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects nonzero points for ineligible events', () async {
      final service = createService((request) async {
        return jsonResponse({...notEligibleJson, 'points': 1}, 200);
      });

      await expectLater(
        service.submitEvent(shortStopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects NOT_ELIGIBLE status for line tracking', () async {
      final service = createService((request) async {
        return jsonResponse(notEligibleJson, 200);
      });

      await expectLater(
        service.submitEvent(trackingEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects suppressed events with an event ID', () async {
      final service = createService((request) async {
        return jsonResponse({...suppressedJson, 'event_id': 5023}, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects suppressed events with missing retry metadata', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...suppressedJson,
          'retry_after_seconds': null,
        }, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });

    test('Rejects suppressed events with invalid retry duration', () async {
      final service = createService((request) async {
        return jsonResponse({
          ...suppressedJson,
          'retry_after_seconds': -1,
        }, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );
    });
  });

  group('RealEventService authentication and API errors', () {
    test('Does not send events without an access token', () async {
      await storage.clearToken();

      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return jsonResponse(acceptedJson, 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('TOKEN_MISSING'),
      );

      expect(requestCount, 0);
    });

    test('Clears expired access tokens', () async {
      final service = createService((request) async {
        return errorResponse('TOKEN_EXPIRED', 401);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('TOKEN_EXPIRED'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Clears invalid access tokens', () async {
      final service = createService((request) async {
        return errorResponse('TOKEN_INVALID', 401);
      });

      await expectLater(
        service.submitEvent(trackingEvent),
        throwsApiCode('TOKEN_INVALID'),
      );

      expect(await storage.readToken(), isNull);
    });

    test('Preserves INVALID_EVENT errors', () async {
      final service = createService((request) async {
        return errorResponse('INVALID_EVENT', 400);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_EVENT'),
      );

      expect(await storage.readToken(), token);
    });

    test('Preserves NOT_FOUND errors', () async {
      final service = createService((request) async {
        return errorResponse('NOT_FOUND', 404);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('NOT_FOUND'),
      );

      expect(await storage.readToken(), token);
    });

    test('Preserves VALIDATION_ERROR responses', () async {
      final service = createService((request) async {
        return errorResponse('VALIDATION_ERROR', 422);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('VALIDATION_ERROR'),
      );

      expect(await storage.readToken(), token);
    });

    test('Preserves rate limit and retry information', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return errorResponse(
          'RATE_LIMITED',
          429,
          headers: {'retry-after': '45'},
        );
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsA(
          isA<ApiException>()
              .having((error) => error.code, 'code', 'RATE_LIMITED')
              .having(
                (error) => error.retryAfterSeconds,
                'retryAfterSeconds',
                45,
              ),
        ),
      );

      expect(requestCount, 1);
      expect(await storage.readToken(), token);
    });

    test('Preserves cooldown unavailable errors without retry', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        return errorResponse('COOLDOWN_UNAVAILABLE', 503);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('COOLDOWN_UNAVAILABLE'),
      );

      expect(requestCount, 1);
      expect(await storage.readToken(), token);
    });

    test('Does not automatically retry failed network requests', () async {
      var requestCount = 0;

      final service = createService((request) async {
        requestCount++;

        throw http.ClientException('Connection failed.');
      });

      await expectLater(
        service.submitEvent(trackingEvent),
        throwsApiCode('NETWORK_ERROR'),
      );

      expect(requestCount, 1);
      expect(await storage.readToken(), token);
    });

    test('Rejects malformed JSON without clearing the session', () async {
      final service = createService((request) async {
        return http.Response('invalid JSON', 200);
      });

      await expectLater(
        service.submitEvent(stopEvent),
        throwsApiCode('INVALID_RESPONSE'),
      );

      expect(await storage.readToken(), token);
    });

    test('Discards pending event response after logout', () async {
      final started = Completer<void>();

      final response = Completer<http.Response>();

      final service = createService((request) async {
        started.complete();

        return response.future;
      });

      final pending = service.submitEvent(stopEvent);

      final assertion = expectLater(
        pending,
        throwsApiCode('REQUEST_CANCELLED'),
      );

      await started.future;

      await authService.logout();

      response.complete(jsonResponse(acceptedJson, 200));

      await assertion;

      expect(await storage.readToken(), isNull);
    });
  });
}
