import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/app.dart';

import 'package:demandsense_bus/core/config/app_constants.dart';
import 'package:demandsense_bus/core/dwell_timer.dart';
import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/services/app_services.dart';
import 'package:demandsense_bus/services/real_service_factory.dart';

class TestApiBackend {
  static const baseUrl = 'http://localhost:8000/api/v1';

  static const token = 'integration-access-token';

  static const userJson = {
    'id': 1,
    'email': 'demo@demandsense.local',
    'display_name': 'Demo User',
    'role': 'user',
  };

  static const lineJson = {'id': 1, 'code': '19K', 'name': 'Kampüs / Merkez'};

  static const stopsJson = [
    {'id': 100, 'name': 'Esentepe Kampüs Son Durak', 'sequence': 1},
    {'id': 101, 'name': 'Mühendislik Fakültesi Durağı', 'sequence': 2},
    {'id': 102, 'name': 'Serdivan Belediyesi', 'sequence': 3},
    {'id': 103, 'name': 'Kent Meydanı', 'sequence': 4},
    {'id': 104, 'name': 'Sakarya Park', 'sequence': 5},
  ];

  static const timestamp = '2026-12-06T12:30:00Z';

  static const cooldownUntil = '2026-12-06T12:45:00Z';

  final List<http.Request> requests = [];

  final List<Map<String, dynamic>> eventBodies = [];

  final List<int> awardedPoints = [];

  final List<String> eventStatuses = [];

  final MemoryTokenStorage storage = MemoryTokenStorage();

  int currentScore;

  double? baselineScore;

  int contribution = 0;

  int nextEventId = 5000;

  bool tokenExpired = false;

  bool failEvent = false;

  String eventFailureCode = 'COOLDOWN_UNAVAILABLE';

  bool failDemand = false;

  Completer<void>? eventGate;

  TestApiBackend({this.currentScore = 7, this.baselineScore = 10.0});

  int get demandRequestCount => requests
      .where((request) => request.url.path == '/api/v1/lines/1/demand')
      .length;

  int get loginRequestCount => requests
      .where((request) => request.url.path == '/api/v1/auth/login')
      .length;

  int get meRequestCount =>
      requests.where((request) => request.url.path == '/api/v1/auth/me').length;

  http.Response jsonResponse(Map<String, dynamic> body, int statusCode) {
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      statusCode,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }

  http.Response errorResponse(String code, int statusCode) {
    return jsonResponse({
      'error': {'code': code, 'message': 'Request failed.'},
    }, statusCode);
  }

  AppServices createServices() {
    return RealServiceFactory.create(
      apiClient: ApiClient(baseUrl: baseUrl, client: MockClient(handleRequest)),
      tokenStorage: storage,
    );
  }

  Future<http.Response> handleRequest(http.Request request) async {
    requests.add(request);

    final path = request.url.path;

    if (path == '/api/v1/auth/login') {
      expect(request.method, 'POST');

      expect(request.headers.containsKey('authorization'), isFalse);

      final body = jsonDecode(request.body) as Map<String, dynamic>;

      if (body['email'] != 'demo@demandsense.local' ||
          body['password'] != 'Demo1234!') {
        return errorResponse('INVALID_CREDENTIALS', 401);
      }

      tokenExpired = false;

      return jsonResponse({
        'access_token': token,
        'token_type': 'bearer',
        'expires_in': 3600,
        'user': userJson,
      }, 200);
    }

    expect(request.headers['authorization'], 'Bearer $token');

    if (tokenExpired) {
      return errorResponse('TOKEN_EXPIRED', 401);
    }

    switch (path) {
      case '/api/v1/auth/me':
        expect(request.method, 'GET');

        return jsonResponse(userJson, 200);

      case '/api/v1/lines':
        expect(request.method, 'GET');

        return jsonResponse({
          'items': [lineJson],
        }, 200);

      case '/api/v1/lines/1':
        expect(request.method, 'GET');

        return jsonResponse({...lineJson, 'stops': stopsJson}, 200);

      case '/api/v1/lines/1/demand':
        expect(request.method, 'GET');

        if (failDemand) {
          return errorResponse('UNKNOWN_ERROR', 500);
        }

        return buildDemandResponse();

      case '/api/v1/events':
        expect(request.method, 'POST');

        return handleEvent(request);

      default:
        return errorResponse('NOT_FOUND', 404);
    }
  }

  Future<http.Response> handleEvent(http.Request request) async {
    final body = jsonDecode(request.body) as Map<String, dynamic>;

    eventBodies.add(body);

    expect(body['line_id'], 1);

    expect(body.containsKey('user_id'), isFalse);

    expect(body.containsKey('timestamp'), isFalse);

    expect(body.containsKey('server_timestamp'), isFalse);

    final gate = eventGate;

    if (gate != null) {
      await gate.future;
    }

    if (failEvent) {
      return errorResponse(eventFailureCode, 503);
    }

    final int points;

    if (body['event_type'] == 'STOP_VIEW') {
      expect(
        body.keys,
        unorderedEquals(['event_type', 'line_id', 'stop_id', 'dwell_seconds']),
      );

      expect(stopsJson.any((stop) => stop['id'] == body['stop_id']), isTrue);

      final dwell = body['dwell_seconds'] as num;

      expect(dwell.isFinite, isTrue);

      expect(dwell, greaterThanOrEqualTo(0));

      if (dwell < 3) {
        return buildEventResponse(status: 'NOT_ELIGIBLE', points: 0);
      }

      points = contribution == 0 ? 1 : 0;
    } else {
      expect(body['event_type'], 'LINE_TRACKING');

      expect(body.keys, unorderedEquals(['event_type', 'line_id']));

      points = 3 - contribution;
    }

    if (points == 0) {
      return buildEventResponse(status: 'SUPPRESSED_COOLDOWN', points: 0);
    }

    contribution += points;

    currentScore += points;

    return buildEventResponse(status: 'ACCEPTED', points: points);
  }

  http.Response buildEventResponse({
    required String status,
    required int points,
  }) {
    awardedPoints.add(points);

    eventStatuses.add(status);

    return jsonResponse({
      'event_id': status == 'SUPPRESSED_COOLDOWN' ? null : nextEventId++,
      'status': status,
      'points': points,
      'server_timestamp': timestamp,
      if (status == 'ACCEPTED') 'cooldown_until': cooldownUntil,
      if (status == 'SUPPRESSED_COOLDOWN') 'retry_after_seconds': 600,
    }, 200);
  }

  http.Response buildDemandResponse() {
    final baseline = baselineScore;

    final double? ratio;

    final String category;
    final String label;

    if (baseline == null || baseline <= 0) {
      ratio = null;

      category = 'INSUFFICIENT_DATA';
      label = 'Insufficient reference data';
    } else {
      ratio = currentScore / baseline;

      if (ratio < 0.8) {
        category = 'QUIETER';
        label = 'Quieter than usual';
      } else if (ratio <= 1.2) {
        category = 'NORMAL';
        label = 'Normal';
      } else {
        category = 'BUSIER';
        label = 'Busier than usual';
      }
    }

    return jsonResponse({
      'line_id': 1,
      'category': category,
      'label': label,
      'current_score': currentScore,
      'baseline_score': baseline,
      'ratio': ratio,
      'window': {'start': '2026-12-06T12:15:00Z', 'end': timestamp},
      'calculated_at': timestamp,
      'disclaimer':
          'Estimated from in-app interest. '
          'Not a passenger count or vehicle occupancy.',
    }, 200);
  }
}

Future<void> openApp(WidgetTester tester, TestApiBackend backend) async {
  await tester.pumpWidget(
    DemandSenseApp(
      services: backend.createServices(),
      isMockMode: false,
      dwellTimerFactory: () {
        final startedAt = tester.binding.clock.now();

        return DwellTimer(
          now: () => tester.binding.clock.now().difference(startedAt),
        );
      },
    ),
  );

  await tester.pumpAndSettle();
}

Future<void> login(WidgetTester tester, {String password = 'Demo1234!'}) async {
  await tester.enterText(
    find.byKey(const Key('login_email_field')),
    'demo@demandsense.local',
  );

  await tester.enterText(
    find.byKey(const Key('login_password_field')),
    password,
  );

  final button = find.byKey(const Key('login_submit_button'));

  await tester.ensureVisible(button);

  await tester.tap(button);

  await tester.pumpAndSettle();
}

Future<void> openLine(WidgetTester tester) async {
  final card = find.byKey(const ValueKey('line_card_1'));

  expect(card, findsOneWidget);

  await tester.ensureVisible(card);

  await tester.tap(card);

  await tester.pumpAndSettle();

  expect(find.text('Hat detayı'), findsOneWidget);
}

Future<void> openStop(WidgetTester tester, {int stopId = 101}) async {
  final stop = find.byKey(ValueKey('stop_tile_$stopId'));

  await tester.scrollUntilVisible(
    stop,
    150,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );

  await tester.pumpAndSettle();

  await tester.ensureVisible(stop);

  await tester.pumpAndSettle();

  expect(stop.hitTestable(), findsOneWidget);

  await tester.tap(stop);

  await tester.pumpAndSettle();

  expect(find.text('Durak detayı'), findsOneWidget);
}

Future<void> visitStop(
  WidgetTester tester, {
  int stopId = 101,
  Duration dwell = const Duration(seconds: 4),
}) async {
  await openStop(tester, stopId: stopId);

  await tester.pump(dwell);

  await tester.pageBack();

  await tester.pumpAndSettle();
}

Future<void> tapTracking(WidgetTester tester) async {
  final button = find.byKey(const Key('track_line_button'));

  await tester.scrollUntilVisible(
    button,
    150,
    scrollable: find.byType(Scrollable).first,
  );

  await tester.tap(button);

  await tester.pump();
}

Future<void> logout(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Çıkış yap'));

  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Real API mode completes login and transit navigation', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(backend.requests, isEmpty);

    await login(tester);

    expect(find.text('Otobüs hatları'), findsOneWidget);

    expect(await backend.storage.readToken(), TestApiBackend.token);

    await openLine(tester);

    expect(find.text('Normalden sakin'), findsOneWidget);

    expect(find.text(AppConstants.demandDisclaimer), findsOneWidget);

    expect(find.text('Demo modu · Örnek veriler'), findsNothing);

    await openStop(tester);

    expect(find.text('Mühendislik Fakültesi Durağı'), findsOneWidget);

    expect(backend.eventBodies, isEmpty);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(backend.eventBodies, hasLength(1));

    expect(backend.eventBodies.single['stop_id'], 101);

    expect(backend.loginRequestCount, 1);
  });

  testWidgets('Invalid credentials do not open protected screens', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester, password: 'wrong-password');

    expect(find.text('E-posta veya parola hatalı.'), findsOneWidget);

    expect(find.text('Otobüs hatları'), findsNothing);

    expect(await backend.storage.readToken(), isNull);

    expect(backend.requests, hasLength(1));
  });

  testWidgets('Short stop view sends an event without scoring', (tester) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    await visitStop(tester, dwell: const Duration(milliseconds: 300));

    expect(backend.eventBodies, hasLength(1));

    final event = backend.eventBodies.single;

    expect(event['event_type'], 'STOP_VIEW');

    expect(event['dwell_seconds'], lessThan(3));

    expect(backend.eventStatuses, ['NOT_ELIGIBLE']);

    expect(backend.awardedPoints, [0]);

    expect(backend.currentScore, 7);

    expect(find.text('Normalden sakin'), findsOneWidget);
  });

  testWidgets('Full v0.4 contribution flow updates demand correctly', (
    tester,
  ) async {
    final backend = TestApiBackend(currentScore: 10);

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    expect(find.text('Normal'), findsOneWidget);

    await visitStop(tester, stopId: 101);

    expect(backend.currentScore, 11);

    expect(backend.contribution, 1);

    await visitStop(tester, stopId: 102);

    expect(backend.currentScore, 11);

    expect(backend.contribution, 1);

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(backend.currentScore, 13);

    expect(backend.contribution, 3);

    expect(find.text('Normalden yoğun'), findsOneWidget);

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(backend.currentScore, 13);

    await visitStop(tester, stopId: 103);

    expect(backend.currentScore, 13);

    expect(backend.contribution, 3);

    expect(backend.awardedPoints, [1, 0, 2, 0, 0]);

    expect(backend.eventStatuses, [
      'ACCEPTED',
      'SUPPRESSED_COOLDOWN',
      'ACCEPTED',
      'SUPPRESSED_COOLDOWN',
      'SUPPRESSED_COOLDOWN',
    ]);

    expect(backend.eventBodies, hasLength(5));

    expect(find.text('Normalden yoğun'), findsOneWidget);
  });

  testWidgets('Direct tracking scores three points and caps further views', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    expect(find.text('Normalden sakin'), findsOneWidget);

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(backend.currentScore, 10);

    expect(find.text('Normal'), findsOneWidget);

    await visitStop(tester);

    expect(backend.awardedPoints, [3, 0]);

    expect(backend.contribution, 3);

    expect(backend.currentScore, 10);

    expect(backend.eventStatuses.last, 'SUPPRESSED_COOLDOWN');

    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('Demand refresh waits for successful event response', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    final initialRequests = backend.demandRequestCount;

    final gate = Completer<void>();

    backend.eventGate = gate;

    await tapTracking(tester);

    await tester.pump(const Duration(milliseconds: 100));

    expect(backend.eventBodies, hasLength(1));

    expect(backend.demandRequestCount, initialRequests);

    expect(backend.currentScore, 7);

    final button = tester.widget<FilledButton>(
      find.byKey(const Key('track_line_button')),
    );

    expect(button.onPressed, isNull);

    gate.complete();

    await tester.pumpAndSettle();

    expect(backend.demandRequestCount, initialRequests + 1);

    expect(backend.currentScore, 10);

    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('Failed event preserves session and does not retry POST', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    backend.failEvent = true;

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(backend.eventBodies, hasLength(1));

    expect(backend.currentScore, 7);

    expect(backend.awardedPoints, isEmpty);

    expect(find.text('Hat detayı'), findsOneWidget);

    expect(
      find.textContaining('İşlem şu anda gerçekleştirilemiyor'),
      findsOneWidget,
    );

    expect(await backend.storage.readToken(), TestApiBackend.token);

    backend.failEvent = false;

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(backend.eventBodies, hasLength(2));

    expect(backend.currentScore, 10);

    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets(
    'Event persistence failure allows explicit retry without logout',
    (tester) async {
      final backend = TestApiBackend();

      await openApp(tester, backend);

      await login(tester);

      await openLine(tester);

      backend.failEvent = true;
      backend.eventFailureCode = 'EVENT_NOT_SAVED';

      await tapTracking(tester);

      await tester.pumpAndSettle();

      expect(backend.eventBodies, hasLength(1));

      expect(backend.currentScore, 7);

      expect(backend.contribution, 0);

      expect(backend.awardedPoints, isEmpty);

      expect(find.text('Hat detayı'), findsOneWidget);

      expect(
        find.textContaining('Etkileşiminiz kaydedilemedi.'),
        findsOneWidget,
      );

      expect(await backend.storage.readToken(), TestApiBackend.token);

      await tester.pump(const Duration(seconds: 5));

      expect(backend.eventBodies, hasLength(1));

      backend.failEvent = false;

      await tapTracking(tester);

      await tester.pumpAndSettle();

      expect(backend.eventBodies, hasLength(2));

      expect(backend.awardedPoints, [3]);

      expect(backend.contribution, 3);

      expect(backend.currentScore, 10);

      expect(find.text('Normal'), findsOneWidget);

      expect(await backend.storage.readToken(), TestApiBackend.token);
    },
  );

  testWidgets('Demand error can be recovered without losing session', (
    tester,
  ) async {
    final backend = TestApiBackend();

    backend.failDemand = true;

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    expect(find.text('Tekrar dene'), findsOneWidget);

    expect(await backend.storage.readToken(), TestApiBackend.token);

    backend.failDemand = false;

    final retry = find.text('Tekrar dene');

    await tester.ensureVisible(retry);

    await tester.tap(retry);

    await tester.pumpAndSettle();

    expect(find.text('Normalden sakin'), findsOneWidget);

    expect(find.text('Tekrar dene'), findsNothing);
  });

  testWidgets('Missing baseline is displayed as insufficient reference data', (
    tester,
  ) async {
    final backend = TestApiBackend(baselineScore: null);

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    expect(find.text('Yetersiz referans verisi'), findsOneWidget);

    expect(find.text(AppConstants.demandDisclaimer), findsOneWidget);

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(backend.currentScore, 10);

    expect(find.text('Yetersiz referans verisi'), findsOneWidget);
  });

  testWidgets('Expired token during event submission closes session', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    backend.tokenExpired = true;

    await tapTracking(tester);

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Hat detayı'), findsNothing);

    expect(await backend.storage.readToken(), isNull);

    expect(backend.currentScore, 7);

    expect(backend.awardedPoints, isEmpty);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Application restart restores the persisted session', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    expect(backend.loginRequestCount, 1);

    expect(backend.meRequestCount, 0);

    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpAndSettle();

    expect(await backend.storage.readToken(), TestApiBackend.token);

    await openApp(tester, backend);

    expect(find.text('Otobüs hatları'), findsOneWidget);

    expect(find.text('Giriş yap'), findsNothing);

    expect(backend.loginRequestCount, 1);

    expect(backend.meRequestCount, 1);
  });

  testWidgets('Logout prevents session restoration on application restart', (
    tester,
  ) async {
    final backend = TestApiBackend();

    await openApp(tester, backend);

    await login(tester);

    await openLine(tester);

    await tapTracking(tester);

    await tester.pumpAndSettle();

    await tester.pageBack();

    await tester.pumpAndSettle();

    await logout(tester);

    expect(await backend.storage.readToken(), isNull);

    expect(find.text('Giriş yap'), findsOneWidget);

    final requestCount = backend.requests.length;

    await tester.pumpWidget(const SizedBox.shrink());

    await tester.pumpAndSettle();

    await openApp(tester, backend);

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Otobüs hatları'), findsNothing);

    expect(backend.requests.length, requestCount);
  });
}
