import 'dart:async';
import 'dart:convert';

import 'package:demandsense_bus/admin/admin_app.dart';
import 'package:demandsense_bus/admin/admin_session.dart';
import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const verifiedAdmin = {
  'id': 1,
  'email': 'admin@example.test',
  'display_name': 'Doğrulanan Yönetici',
  'role': 'admin',
};

http.Response jsonResponse(Map<String, Object?> body, [int status = 200]) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

http.Response loginResponse({
  String token = 'test-token',
  int expiresIn = 900,
}) => jsonResponse({
  'access_token': token,
  'token_type': 'bearer',
  'expires_in': expiresIn,
  'user': {...verifiedAdmin, 'display_name': 'Giriş Yanıtındaki Kullanıcı'},
});

http.Response apiError(String code, int status) => jsonResponse({
  'error': {'code': code, 'message': 'Test message'},
}, status);

AdminSession createSession(
  MemoryTokenStorage storage,
  Future<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 15),
}) => AdminSession(
  client: ApiClient(
    client: MockClient(handler),
    baseUrl: 'https://admin.example.test/api/v1',
    timeout: timeout,
  ),
  storage: storage,
);

Future<void> fillForm(WidgetTester tester) async {
  await tester.enterText(
    find.byType(TextFormField).first,
    'admin@example.test',
  );
  await tester.enterText(find.byType(TextFormField).last, 'test-password');
}

void main() {
  testWidgets('bekleyen rol kontrolü paneli açmaz ve ikinci isteği engeller', (
    tester,
  ) async {
    final storage = MemoryTokenStorage();
    final me = Completer<http.Response>();
    final requests = <http.Request>[];
    final session = createSession(storage, (request) async {
      requests.add(request);
      return request.method == 'POST' ? loginResponse() : me.future;
    });
    await tester.pumpWidget(AdminApp(session: session));
    await fillForm(tester);
    final submit = find.widgetWithText(FilledButton, 'Giriş yap');
    final onPressed = tester.widget<FilledButton>(submit).onPressed!;
    onPressed();
    onPressed();
    await tester.pump();

    expect(requests.map((request) => '${request.method} ${request.url.path}'), [
      'POST /api/v1/auth/login',
      'GET /api/v1/auth/me',
    ]);
    expect(jsonDecode(requests.first.body), {
      'email': 'admin@example.test',
      'password': 'test-password',
    });
    expect(requests.last.headers['authorization'], 'Bearer test-token');
    expect(find.text('Çıkış'), findsNothing);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    final editables = tester.widgetList<EditableText>(
      find.byType(EditableText),
    );
    expect(editables, hasLength(2));
    expect(editables.every((field) => field.readOnly), isTrue);
    expect(
      tester.widget<IconButton>(find.byType(IconButton)).onPressed,
      isNull,
    );

    me.complete(jsonResponse(verifiedAdmin));
    await tester.pumpAndSettle();
    expect(find.text('Doğrulanan Yönetici'), findsOneWidget);
    expect(find.text('Giriş Yanıtındaki Kullanıcı'), findsNothing);
    expect(await storage.readToken(), 'test-token');

    await tester.tap(find.text('Çıkış'));
    await tester.pumpAndSettle();
    expect(await storage.readToken(), isNull);
    expect(session.user, isNull);
    expect(find.text('Doğrulanan Yönetici'), findsNothing);
    expect(find.text('Giriş yap'), findsOneWidget);
  });

  testWidgets('geçersiz parola Türkçe mesaj gösterir ve rol isteği yapmaz', (
    tester,
  ) async {
    final storage = MemoryTokenStorage();
    final session = createSession(storage, (request) async {
      expect(request.method, 'POST');
      return apiError('INVALID_CREDENTIALS', 401);
    });
    await tester.pumpWidget(AdminApp(session: session));
    await fillForm(tester);
    await tester.tap(find.text('Giriş yap'));
    await tester.pumpAndSettle();
    expect(find.text('E-posta veya parola hatalı.'), findsOneWidget);
    expect(find.text('Çıkış'), findsNothing);
    expect(await storage.readToken(), isNull);
  });

  final roleFailures = <String, http.Response Function()>{
    'güncel rol admin değil': () =>
        jsonResponse({...verifiedAdmin, 'role': 'passenger'}),
    'geçersiz kullanıcı yanıtı': () => jsonResponse({'role': 'admin'}),
    'sunucu hatası': () => apiError('INTERNAL_ERROR', 500),
    'standart token hatası': () => apiError('TOKEN_EXPIRED', 401),
    'farklı kodlu HTTP 401': () => apiError('UNAUTHORIZED', 401),
    'HTTP 403': () => apiError('FORBIDDEN', 403),
  };
  for (final entry in roleFailures.entries) {
    test('${entry.key}: yetki verilmez, token temizlenir', () async {
      final storage = MemoryTokenStorage();
      final session = createSession(storage, (request) async {
        return request.method == 'POST' ? loginResponse() : entry.value();
      });
      addTearDown(session.dispose);
      await session.signIn('admin@example.test', 'test-password');
      expect(session.user, isNull);
      expect(session.busy, isFalse);
      expect(await storage.readToken(), isNull);
      final message = switch (entry.key) {
        'güncel rol admin değil' || 'HTTP 403' => 'yönetici yetkisi',
        'standart token hatası' ||
        'farklı kodlu HTTP 401' => 'Oturumunuz sona erdi',
        _ => 'doğrulanamadı',
      };
      expect(session.message, contains(message));
    });
  }

  test('bağlantı kaybında token saklanmaz', () async {
    final storage = MemoryTokenStorage();
    final session = createSession(storage, (_) async {
      throw http.ClientException('Network unavailable');
    });
    addTearDown(session.dispose);
    await session.signIn('admin@example.test', 'test-password');
    expect(session.user, isNull);
    expect(session.busy, isFalse);
    expect(session.message, contains('Sunucuya bağlanılamadı'));
    expect(await storage.readToken(), isNull);
  });

  testWidgets('rol isteği zaman aşımından sonra geç gelen yanıt yok sayılır', (
    tester,
  ) async {
    final storage = MemoryTokenStorage();
    final me = Completer<http.Response>();
    final session = createSession(storage, (request) async {
      return request.method == 'POST' ? loginResponse() : me.future;
    }, timeout: const Duration(seconds: 1));
    await tester.pumpWidget(AdminApp(session: session));
    final login = session.signIn('admin@example.test', 'test-password');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await login;
    expect(await storage.readToken(), isNull);
    expect(session.message, contains('zaman aşımına'));
    me.complete(jsonResponse(verifiedAdmin));
    await tester.pumpAndSettle();
    expect(find.text('Çıkış'), findsNothing);
  });

  test('çıkış sırasında bekleyen rol yanıtı yeni oturuma karışmaz', () async {
    final storage = MemoryTokenStorage();
    final firstMe = Completer<http.Response>();
    final requested = Completer<void>();
    var loginCount = 0;
    final session = createSession(storage, (request) async {
      if (request.method == 'POST') {
        return loginResponse(token: 'test-token-${++loginCount}');
      }
      if (request.headers['authorization'] == 'Bearer test-token-1') {
        requested.complete();
        return firstMe.future;
      }
      return jsonResponse(verifiedAdmin);
    });
    addTearDown(session.dispose);
    final stale = session.signIn('admin@example.test', 'first-password');
    await requested.future;
    await session.signOut();
    expect(await storage.readToken(), isNull);
    await session.signIn('admin@example.test', 'second-password');

    firstMe.complete(apiError('TOKEN_EXPIRED', 401));
    await stale;
    expect(session.user?.displayName, 'Doğrulanan Yönetici');
    expect(session.message, isNull);
    expect(await storage.readToken(), 'test-token-2');
  });

  test('önceki login yanıtı yeni JWT üzerine yazılmaz', () async {
    final storage = MemoryTokenStorage();
    final firstLogin = Completer<http.Response>();
    final requested = Completer<void>();
    var loginCount = 0;
    final session = createSession(storage, (request) async {
      if (request.method == 'GET') {
        expect(request.headers['authorization'], 'Bearer new-test-token');
        return jsonResponse(verifiedAdmin);
      }
      if (++loginCount != 1) return loginResponse(token: 'new-test-token');
      requested.complete();
      return firstLogin.future;
    });
    addTearDown(session.dispose);
    final stale = session.signIn('admin@example.test', 'first-password');
    await requested.future;
    await session.signOut();
    await session.signIn('admin@example.test', 'second-password');
    firstLogin.complete(loginResponse(token: 'old-test-token'));
    await stale;
    expect(await storage.readToken(), 'new-test-token');
    expect(session.user?.displayName, 'Doğrulanan Yönetici');
  });

  testWidgets('dispose bekleyen login yanıtının token yazmasını engeller', (
    tester,
  ) async {
    final storage = MemoryTokenStorage();
    final response = Completer<http.Response>();
    final session = createSession(storage, (_) => response.future);
    await tester.pumpWidget(AdminApp(session: session));
    final login = session.signIn('admin@example.test', 'test-password');
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    response.complete(loginResponse());
    await login;
    await tester.pump();
    expect(await storage.readToken(), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('oturum süresi dolduğunda panel ve token temizlenir', (
    tester,
  ) async {
    final storage = MemoryTokenStorage();
    final session = createSession(storage, (request) async {
      return request.method == 'POST'
          ? loginResponse(expiresIn: 2)
          : jsonResponse(verifiedAdmin);
    });
    await tester.pumpWidget(AdminApp(session: session));
    await session.signIn('admin@example.test', 'test-password');
    await tester.pump();
    expect(find.text('Çıkış'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Çıkış'), findsNothing);
    expect(find.textContaining('Oturumunuz sona erdi'), findsOneWidget);
    expect(await storage.readToken(), isNull);
  });

  testWidgets(
    'boş formu doğrular, parola görünürlüğünü değiştirir ve Enter ile gönderir',
    (tester) async {
      var loginCount = 0;
      final session = createSession(MemoryTokenStorage(), (request) async {
        if (request.method == 'POST') {
          loginCount++;
          return loginResponse();
        }
        return jsonResponse(verifiedAdmin);
      });
      await tester.pumpWidget(AdminApp(session: session));
      expect(find.text('Çıkış'), findsNothing);
      await tester.tap(find.text('Giriş yap'));
      await tester.pump();
      expect(find.text('Geçerli bir e-posta adresi girin.'), findsOneWidget);
      expect(find.text('Parolanızı girin.'), findsOneWidget);
      expect(loginCount, 0);
      await fillForm(tester);
      await tester.tap(find.byTooltip('Parolayı göster'));
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
        isFalse,
      );
      await tester.tap(find.byTooltip('Parolayı gizle'));
      await tester.pump();
      expect(
        tester.widget<EditableText>(find.byType(EditableText).last).obscureText,
        isTrue,
      );
      await tester.tap(find.byType(TextFormField).last);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(loginCount, 1);
      expect(find.text('Çıkış'), findsOneWidget);
    },
  );

  for (final width in [1440.0, 1024.0, 768.0, 390.0]) {
    testWidgets('${width.toInt()} px giriş ekranında taşma oluşmaz', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = createSession(MemoryTokenStorage(), (_) async {
        fail('Yeni uygulama oturumu istek göndermemeli.');
      });
      await tester.pumpWidget(AdminApp(session: session));
      expect(tester.getSize(find.byType(Card)).width, lessThanOrEqualTo(440));
      expect(find.text('Giriş yap').hitTestable(), findsOneWidget);
      expect(find.text('Çıkış'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('390 px büyük metinde uzun e-posta ve klavyeyle giriş', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final email = '${List.filled(55, 'a').join()}@example.test';
    final requests = <http.Request>[];
    final session = createSession(MemoryTokenStorage(), (request) async {
      requests.add(request);
      return request.method == 'POST'
          ? loginResponse()
          : jsonResponse(verifiedAdmin);
    });
    await tester.pumpWidget(AdminApp(session: session));
    final editables = find.byType(EditableText);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      tester.widget<EditableText>(editables.first).focusNode.hasFocus,
      isTrue,
    );
    tester.testTextInput.enterText(email);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      tester.widget<EditableText>(editables.last).focusNode.hasFocus,
      isTrue,
    );
    tester.testTextInput.enterText('test-password');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final submit = find.text('Giriş yap');
    expect(submit.hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(requests.map((r) => r.method), ['POST', 'GET']);
    expect(jsonDecode(requests.first.body)['email'], email);
    expect(find.text('Çıkış'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
