import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/app.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/services/app_services.dart';
import 'package:demandsense_bus/services/real_service_factory.dart';

class ControlledTokenStorage extends MemoryTokenStorage {
  bool failClear = false;

  Completer<void>? clearGate;

  int clearCount = 0;

  @override
  Future<void> clearToken() async {
    clearCount++;

    final gate = clearGate;

    if (gate != null) {
      await gate.future;
    }

    if (failClear) {
      throw StateError('Token deletion failed.');
    }

    await super.clearToken();
  }
}

void main() {
  const token = 'stored-access-token';

  const baseUrl = 'http://localhost:8000/api/v1';

  const userJson = {
    'id': 1,
    'email': 'demo@demandsense.local',
    'display_name': 'Demo User',
    'role': 'user',
  };

  const lineJson = {'id': 1, 'code': '19K', 'name': 'Kampüs / Merkez'};

  const detailJson = {
    ...lineJson,
    'stops': [
      {'id': 100, 'name': 'Esentepe Kampüs Son Durak', 'sequence': 1},
      {'id': 101, 'name': 'Mühendislik Fakültesi Durağı', 'sequence': 2},
    ],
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

  late ControlledTokenStorage storage;

  late List<http.Request> requests;

  late Map<String, int> endpointFailures;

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

  setUp(() async {
    storage = ControlledTokenStorage();

    await storage.saveToken(token);

    requests = [];

    endpointFailures = {};
  });

  AppServices createServices() {
    final client = ApiClient(
      baseUrl: baseUrl,
      client: MockClient((request) async {
        requests.add(request);

        final path = request.url.path;

        final failure = endpointFailures[path];

        if (failure != null) {
          switch (failure) {
            case 401:
              return errorResponse('TOKEN_EXPIRED', 401);

            case 429:
              return errorResponse('RATE_LIMITED', 429);

            case 503:
              return errorResponse('COOLDOWN_UNAVAILABLE', 503);

            default:
              return errorResponse('UNKNOWN_ERROR', failure);
          }
        }

        switch (path) {
          case '/api/v1/auth/me':
            return jsonResponse(userJson, 200);

          case '/api/v1/lines':
            return jsonResponse({
              'items': [lineJson],
            }, 200);

          case '/api/v1/lines/1':
            return jsonResponse(detailJson, 200);

          case '/api/v1/lines/1/demand':
            return jsonResponse(demandJson, 200);

          case '/api/v1/events':
            return jsonResponse({
              'event_id': 5001,
              'status': 'ACCEPTED',
              'points': 3,
              'server_timestamp': '2026-12-06T12:30:00Z',
              'cooldown_until': '2026-12-06T12:45:00Z',
            }, 200);

          default:
            return errorResponse('NOT_FOUND', 404);
        }
      }),
    );

    return RealServiceFactory.create(apiClient: client, tokenStorage: storage);
  }

  Future<void> openApp(WidgetTester tester) async {
    await tester.pumpWidget(DemandSenseApp(services: createServices()));

    await tester.pumpAndSettle();
  }

  Future<void> openLine(WidgetTester tester) async {
    final line = find.byKey(const ValueKey('line_card_1'));

    expect(line, findsOneWidget);

    await tester.tap(line);

    await tester.pumpAndSettle();
  }

  Future<void> tapLogout(WidgetTester tester) async {
    final linesScreen = find.byType(Scaffold).last;

    expect(linesScreen, findsOneWidget);

    final logoutButton = find.byTooltip('Çıkış yap');

    expect(logoutButton, findsOneWidget);

    await tester.tap(logoutButton);

    await tester.pump();
  }

  testWidgets('Unauthorized line list automatically closes session', (
    tester,
  ) async {
    endpointFailures['/api/v1/lines'] = 401;

    await openApp(tester);

    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Otobüs hatları'), findsNothing);

    expect(await storage.readToken(), isNull);
    expect(storage.clearCount, 1);
  });

  testWidgets('Unauthorized line detail returns to login', (tester) async {
    await openApp(tester);

    endpointFailures['/api/v1/lines/1'] = 401;

    await openLine(tester);

    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Hat detayı'), findsNothing);

    expect(await storage.readToken(), isNull);
    expect(storage.clearCount, 1);
  });

  testWidgets('Unauthorized demand response returns to login', (tester) async {
    await openApp(tester);

    endpointFailures['/api/v1/lines/1/demand'] = 401;

    await openLine(tester);

    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Hat detayı'), findsNothing);

    expect(await storage.readToken(), isNull);
    expect(storage.clearCount, 1);
  });

  testWidgets('Concurrent unauthorized responses invalidate only once', (
    tester,
  ) async {
    await openApp(tester);

    endpointFailures['/api/v1/lines/1'] = 401;

    endpointFailures['/api/v1/lines/1/demand'] = 401;

    await openLine(tester);

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(await storage.readToken(), isNull);

    expect(storage.clearCount, 1);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Rate limiting preserves the authenticated session', (
    tester,
  ) async {
    await openApp(tester);

    endpointFailures['/api/v1/lines/1/demand'] = 429;

    await openLine(tester);

    expect(find.text('Hat detayı'), findsOneWidget);
    expect(find.text('Giriş yap'), findsNothing);

    expect(find.textContaining('Çok fazla istek'), findsOneWidget);

    expect(await storage.readToken(), token);

    expect(storage.clearCount, 0);
  });

  testWidgets('Server failure preserves the authenticated session', (
    tester,
  ) async {
    await openApp(tester);

    endpointFailures['/api/v1/lines/1/demand'] = 503;

    await openLine(tester);

    expect(find.text('Hat detayı'), findsOneWidget);
    expect(find.text('Giriş yap'), findsNothing);

    expect(
      find.textContaining('İşlem şu anda gerçekleştirilemiyor'),
      findsOneWidget,
    );

    expect(await storage.readToken(), token);

    expect(storage.clearCount, 0);
  });

  testWidgets('Successful logout clears token and opens login', (tester) async {
    await openApp(tester);

    await tapLogout(tester);

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Otobüs hatları'), findsNothing);

    expect(await storage.readToken(), isNull);

    expect(storage.clearCount, 1);
  });

  testWidgets('Pending logout hides protected screens', (tester) async {
    await openApp(tester);

    final gate = Completer<void>();

    storage.clearGate = gate;

    await tapLogout(tester);

    await tester.pump();

    expect(find.text('Güvenli çıkış yapılıyor...'), findsOneWidget);

    expect(find.text('Otobüs hatları'), findsNothing);
    expect(find.text('Giriş yap'), findsNothing);

    gate.complete();

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(await storage.readToken(), isNull);
  });

  testWidgets('Failed logout prevents returning to protected screens', (
    tester,
  ) async {
    await openApp(tester);

    storage.failClear = true;

    await tapLogout(tester);

    await tester.pumpAndSettle();

    expect(find.text('Güvenli çıkış tamamlanamadı'), findsOneWidget);

    expect(find.text('Tekrar dene'), findsOneWidget);

    expect(find.text('Otobüs hatları'), findsNothing);
    expect(find.text('Giriş yap'), findsNothing);

    expect(await storage.readToken(), token);

    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );

    expect(navigator.canPop(), isFalse);
  });

  testWidgets('Logout can be retried after storage recovery', (tester) async {
    await openApp(tester);

    storage.failClear = true;

    await tapLogout(tester);

    await tester.pumpAndSettle();

    expect(find.text('Güvenli çıkış tamamlanamadı'), findsOneWidget);

    storage.failClear = false;

    await tester.tap(find.text('Tekrar dene'));

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Güvenli çıkış tamamlanamadı'), findsNothing);

    expect(await storage.readToken(), isNull);

    expect(storage.clearCount, 2);
  });

  testWidgets('Failed automatic token deletion shows secure logout error', (
    tester,
  ) async {
    await openApp(tester);

    storage.failClear = true;

    endpointFailures['/api/v1/lines/1'] = 401;

    await openLine(tester);

    expect(find.text('Güvenli çıkış tamamlanamadı'), findsOneWidget);

    expect(find.text('Hat detayı'), findsNothing);
    expect(find.text('Giriş yap'), findsNothing);

    expect(await storage.readToken(), token);

    storage.failClear = false;

    await tester.tap(find.text('Tekrar dene'));

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(await storage.readToken(), isNull);
  });

  testWidgets('Startup invalidation handles failed token deletion', (
    tester,
  ) async {
    storage.failClear = true;

    endpointFailures['/api/v1/auth/me'] = 401;

    await openApp(tester);

    expect(find.text('Güvenli çıkış tamamlanamadı'), findsOneWidget);

    expect(find.text('Giriş yap'), findsNothing);
    expect(find.text('Otobüs hatları'), findsNothing);

    expect(await storage.readToken(), token);

    storage.failClear = false;

    await tester.tap(find.text('Tekrar dene'));

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(await storage.readToken(), isNull);
  });
}
