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
import 'package:demandsense_bus/services/mock_service_factory.dart';

void main() {
  const baseUrl = 'http://localhost:8000/api/v1';
  const token = 'stored-access-token';

  const userJson = {
    'id': 1,
    'email': 'demo@demandsense.local',
    'display_name': 'Demo User',
    'role': 'user',
  };

  const linesJson = {
    'items': [
      {'id': 1, 'code': '19K', 'name': 'Kampüs / Merkez'},
    ],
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

  http.Response errorResponse(String code, int statusCode) {
    return jsonResponse({
      'error': {'code': code, 'message': 'Request failed.'},
    }, statusCode);
  }

  AppServices createServices({
    Future<http.Response> Function(http.Request)? onMe,
  }) {
    final apiClient = ApiClient(
      baseUrl: baseUrl,
      client: MockClient((request) async {
        requests.add(request);

        if (request.url.path == '/api/v1/auth/me') {
          expect(request.headers['authorization'], 'Bearer $token');

          if (onMe != null) {
            return onMe(request);
          }

          return jsonResponse(userJson, 200);
        }

        if (request.url.path == '/api/v1/lines') {
          expect(request.headers['authorization'], 'Bearer $token');

          return jsonResponse(linesJson, 200);
        }

        return errorResponse('NOT_FOUND', 404);
      }),
    );

    return RealServiceFactory.create(
      apiClient: apiClient,
      tokenStorage: storage,
    );
  }

  Future<void> openApp(
    WidgetTester tester,
    AppServices services, {
    bool isMockMode = false,
  }) async {
    await tester.pumpWidget(
      DemandSenseApp(services: services, isMockMode: isMockMode),
    );

    await tester.pumpAndSettle();
  }

  testWidgets('Restores a valid stored session', (tester) async {
    await storage.saveToken(token);

    final services = createServices();

    await openApp(tester, services);

    expect(find.text('Otobüs hatları'), findsOneWidget);
    expect(find.text('19K'), findsOneWidget);
    expect(find.text('Giriş yap'), findsNothing);

    expect(await storage.readToken(), token);

    expect(requests.map((request) => request.url.path).toList(), [
      '/api/v1/auth/me',
      '/api/v1/lines',
    ]);
  });

  testWidgets('Shows login when no token is stored', (tester) async {
    final services = createServices();

    await openApp(tester, services);

    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Otobüs hatları'), findsNothing);

    expect(requests, isEmpty);
  });

  testWidgets('Shows loading while stored session is validated', (
    tester,
  ) async {
    await storage.saveToken(token);

    final response = Completer<http.Response>();

    final services = createServices(onMe: (_) => response.future);

    await tester.pumpWidget(DemandSenseApp(services: services));

    await tester.pump();

    expect(find.text('Oturumunuz kontrol ediliyor...'), findsOneWidget);

    expect(find.text('Giriş yap'), findsNothing);
    expect(find.text('Otobüs hatları'), findsNothing);

    response.complete(jsonResponse(userJson, 200));

    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);
  });

  testWidgets('Clears expired token and opens login', (tester) async {
    await storage.saveToken(token);

    final services = createServices(
      onMe: (_) async => errorResponse('TOKEN_EXPIRED', 401),
    );

    await openApp(tester, services);

    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Otobüs hatları'), findsNothing);

    expect(await storage.readToken(), isNull);
    expect(requests, hasLength(1));
  });

  testWidgets('Clears invalid token and opens login', (tester) async {
    await storage.saveToken(token);

    final services = createServices(
      onMe: (_) async => errorResponse('TOKEN_INVALID', 401),
    );

    await openApp(tester, services);

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(await storage.readToken(), isNull);
    expect(requests, hasLength(1));
  });

  testWidgets('Preserves stored token on network failure', (tester) async {
    await storage.saveToken(token);

    final services = createServices(
      onMe: (_) async {
        throw http.ClientException('Connection failed.');
      },
    );

    await openApp(tester, services);

    expect(find.text('Oturum doğrulanamadı'), findsOneWidget);
    expect(find.text('Tekrar dene'), findsOneWidget);
    expect(find.text('Giriş ekranına dön'), findsOneWidget);

    expect(find.text('Giriş yap'), findsNothing);

    expect(await storage.readToken(), token);
    expect(requests, hasLength(1));
  });

  testWidgets('Retries session validation after network recovery', (
    tester,
  ) async {
    await storage.saveToken(token);

    var attempts = 0;

    final services = createServices(
      onMe: (_) async {
        attempts++;

        if (attempts == 1) {
          throw http.ClientException('Connection failed.');
        }

        return jsonResponse(userJson, 200);
      },
    );

    await openApp(tester, services);

    expect(find.text('Oturum doğrulanamadı'), findsOneWidget);

    await tester.tap(find.text('Tekrar dene'));

    await tester.pumpAndSettle();

    expect(attempts, 2);

    expect(find.text('Otobüs hatları'), findsOneWidget);
    expect(find.text('Oturum doğrulanamadı'), findsNothing);

    expect(await storage.readToken(), token);
  });

  testWidgets('Returns to login without deleting token after network error', (
    tester,
  ) async {
    await storage.saveToken(token);

    final services = createServices(
      onMe: (_) async {
        throw http.ClientException('Connection failed.');
      },
    );

    await openApp(tester, services);

    await tester.tap(find.byKey(const Key('session_return_to_login')));

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Oturum doğrulanamadı'), findsNothing);

    expect(await storage.readToken(), token);
  });

  testWidgets('Preserves session on server failure', (tester) async {
    await storage.saveToken(token);

    final services = createServices(
      onMe: (_) async => errorResponse('UNKNOWN_ERROR', 500),
    );

    await openApp(tester, services);

    expect(find.text('Oturum doğrulanamadı'), findsOneWidget);

    expect(await storage.readToken(), token);
  });

  testWidgets('Does not restore a malformed user response', (tester) async {
    await storage.saveToken(token);

    final services = createServices(
      onMe: (_) async => jsonResponse({'id': 1}, 200),
    );

    await openApp(tester, services);

    expect(find.text('Oturum doğrulanamadı'), findsOneWidget);
    expect(find.text('Otobüs hatları'), findsNothing);

    expect(await storage.readToken(), token);
  });

  testWidgets('Ignores session restoration after app disposal', (tester) async {
    await storage.saveToken(token);

    final response = Completer<http.Response>();

    final services = createServices(onMe: (_) => response.future);

    await tester.pumpWidget(DemandSenseApp(services: services));

    await tester.pump();

    expect(find.text('Oturumunuz kontrol ediliyor...'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());

    response.complete(jsonResponse(userJson, 200));

    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    expect(find.text('Otobüs hatları'), findsNothing);
  });

  testWidgets('Mock mode continues to open login directly', (tester) async {
    final services = MockServiceFactory.create();

    await openApp(tester, services, isMockMode: true);

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Oturumunuz kontrol ediliyor...'), findsNothing);

    expect(find.text('Oturum doğrulanamadı'), findsNothing);
  });
}
