import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/app_services.dart';
import 'package:demandsense_bus/services/real_service_factory.dart';
import 'package:demandsense_bus/services/real_auth_service.dart';
import 'package:demandsense_bus/services/real_transit_service.dart';
import 'package:demandsense_bus/services/real_event_service.dart';
import 'package:demandsense_bus/services/real_demand_service.dart';

class TrackingApiClient extends ApiClient {
  bool isClosed = false;

  TrackingApiClient()
    : super(client: MockClient((request) async => http.Response('{}', 200)));

  @override
  void close() {
    isClosed = true;

    super.close();
  }
}

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';
  const token = 'test-access-token';

  const userJson = {
    'id': 1,
    'email': 'demo@demandsense.local',
    'display_name': 'Demo User',
    'role': 'user',
  };

  const loginJson = {
    'access_token': token,
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': userJson,
  };

  const lineJson = {'id': 1, 'code': '19K', 'name': 'Kampüs / Merkez'};

  const eventJson = {
    'event_id': 5021,
    'status': 'ACCEPTED',
    'points': 3,
    'server_timestamp': '2026-12-06T12:30:00Z',
    'cooldown_until': '2026-12-06T12:45:00Z',
  };

  const demandJson = {
    'line_id': 1,
    'category': 'NORMAL',
    'label': 'Normal',
    'current_score': 10,
    'baseline_score': 10.0,
    'ratio': 1.0,
    'window': {'start': '2026-12-06T12:15:00Z', 'end': '2026-12-06T12:30:00Z'},
    'calculated_at': '2026-12-06T12:30:00Z',
    'disclaimer':
        'Estimated from in-app interest. '
        'Not a passenger count or vehicle occupancy.',
  };

  late MemoryTokenStorage storage;
  late List<http.Request> requests;

  setUp(() {
    storage = MemoryTokenStorage();
    requests = [];
  });

  http.Response jsonResponse(Map<String, dynamic> body, int statusCode) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  AppServices createServices({MemoryTokenStorage? tokenStorage}) {
    final apiClient = ApiClient(
      baseUrl: baseUrl,
      client: MockClient((request) async {
        requests.add(request);

        final path = request.url.path;

        if (path == '/api/v1/auth/login') {
          return jsonResponse(loginJson, 200);
        }

        if (request.headers['authorization'] != 'Bearer $token') {
          return jsonResponse({
            'error': {
              'code': 'TOKEN_MISSING',
              'message': 'Missing access token.',
            },
          }, 401);
        }

        switch (path) {
          case '/api/v1/auth/me':
            return jsonResponse(userJson, 200);

          case '/api/v1/lines':
            return jsonResponse({
              'items': [lineJson],
            }, 200);

          case '/api/v1/lines/1':
            return jsonResponse({
              ...lineJson,
              'stops': [
                {
                  'id': 101,
                  'name': 'Mühendislik Fakültesi Durağı',
                  'sequence': 2,
                },
              ],
            }, 200);

          case '/api/v1/events':
            return jsonResponse(eventJson, 200);

          case '/api/v1/lines/1/demand':
            return jsonResponse(demandJson, 200);

          default:
            return jsonResponse({
              'error': {'code': 'NOT_FOUND', 'message': 'Endpoint not found.'},
            }, 404);
        }
      }),
    );

    final services = RealServiceFactory.create(
      apiClient: apiClient,
      tokenStorage: tokenStorage ?? storage,
    );

    addTearDown(services.dispose);

    return services;
  }

  Future<void> login(AppServices services) async {
    await services.auth.login(
      email: 'demo@demandsense.local',
      password: 'Demo1234!',
    );
  }

  Matcher throwsApiCode(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  test('Factory creates all four real services', () {
    final services = createServices();

    expect(services.auth, isA<RealAuthService>());
    expect(services.transit, isA<RealTransitService>());
    expect(services.events, isA<RealEventService>());
    expect(services.demand, isA<RealDemandService>());

    expect(requests, isEmpty);
  });

  test('All real services share the authenticated session', () async {
    final services = createServices();

    await login(services);

    final user = await services.auth.getCurrentUser();

    final lines = await services.transit.getLines();

    final line = await services.transit.getLineDetail(1);

    final event = await services.events.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    final demand = await services.demand.getDemand(1);

    expect(user.id, 1);
    expect(lines.single.id, 1);
    expect(line.stops.single.id, 101);
    expect(event.status, EventStatus.accepted);
    expect(event.points, 3);
    expect(demand.category, DemandCategory.normal);

    expect(await storage.readToken(), token);
  });

  test('Protected services use the same stored access token', () async {
    final services = createServices();

    await login(services);

    await services.transit.getLines();

    await services.events.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    await services.demand.getDemand(1);

    expect(requests, hasLength(4));

    expect(requests.first.headers.containsKey('authorization'), isFalse);

    for (final request in requests.skip(1)) {
      expect(request.headers['authorization'], 'Bearer $token');
    }
  });

  test('All protected services reject missing sessions', () async {
    final services = createServices();

    await expectLater(
      services.auth.getCurrentUser(),
      throwsApiCode('TOKEN_MISSING'),
    );

    await expectLater(
      services.transit.getLines(),
      throwsApiCode('TOKEN_MISSING'),
    );

    await expectLater(
      services.events.submitEvent(InteractionEvent.lineTracking(lineId: 1)),
      throwsApiCode('TOKEN_MISSING'),
    );

    await expectLater(
      services.demand.getDemand(1),
      throwsApiCode('TOKEN_MISSING'),
    );

    expect(requests, isEmpty);
  });

  test('Logout invalidates all protected services', () async {
    final services = createServices();

    await login(services);

    await services.auth.logout();

    await expectLater(
      services.transit.getLines(),
      throwsApiCode('TOKEN_MISSING'),
    );

    await expectLater(
      services.events.submitEvent(InteractionEvent.lineTracking(lineId: 1)),
      throwsApiCode('TOKEN_MISSING'),
    );

    await expectLater(
      services.demand.getDemand(1),
      throwsApiCode('TOKEN_MISSING'),
    );

    expect(await storage.readToken(), isNull);

    expect(requests, hasLength(1));
  });

  test(
    'Separate factories with independent storage isolate sessions',
    () async {
      final first = createServices();

      final second = createServices(tokenStorage: MemoryTokenStorage());

      await login(first);

      expect(await storage.readToken(), token);

      await expectLater(
        second.transit.getLines(),
        throwsApiCode('TOKEN_MISSING'),
      );

      final lines = await first.transit.getLines();

      expect(lines.single.id, 1);
    },
  );

  test('Factory supports an existing stored token', () async {
    await storage.saveToken(token);

    final services = createServices();

    final user = await services.auth.getCurrentUser();

    final lines = await services.transit.getLines();

    expect(user.id, 1);
    expect(lines.single.id, 1);

    expect(requests, hasLength(2));

    expect(
      requests.every(
        (request) => request.headers['authorization'] == 'Bearer $token',
      ),
      isTrue,
    );
  });

  test('Disposing services closes the shared API client', () {
    final apiClient = TrackingApiClient();

    final services = RealServiceFactory.create(
      apiClient: apiClient,
      tokenStorage: storage,
    );

    expect(apiClient.isClosed, isFalse);

    services.dispose();

    expect(apiClient.isClosed, isTrue);
  });
}
