import 'dart:async';
import 'dart:convert';

import 'package:demandsense_bus/admin/admin_app.dart';
import 'package:demandsense_bus/admin/admin_session.dart';
import 'package:demandsense_bus/admin/models/simulation_result.dart';
import 'package:demandsense_bus/admin/models/simulation_run_state.dart';
import 'package:demandsense_bus/admin/models/simulation_selection.dart';
import 'package:demandsense_bus/admin/screens/admin_dashboard_screen.dart';
import 'package:demandsense_bus/admin/services/admin_simulation_service.dart';
import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';
import 'package:demandsense_bus/models/user.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const admin = User(
  id: 1,
  email: 'admin@example.test',
  displayName: 'Admin',
  role: 'admin',
);
const scenario = SimulationScenario.busier;
const fixture = SimulationFixture.pdf;
const base = 'https://example.test/api/v1';
const instant = '2026-12-14T14:23:04.123Z';

Map<String, dynamic> snapshot(num ratio, [String category = 'BUSIER']) => {
  'current_score': 21,
  'ratio': ratio,
  'category': category,
  'calculated_at': instant,
};

Map<String, dynamic> event(int number, String status, int points) => {
  'participant_no': number,
  'status': status,
  'points': points,
  'server_timestamp': instant,
};

Map<String, dynamic> payload({
  SimulationFixture profile = fixture,
  int active = 2,
}) => {
  'run_id': '12345678-1234-4234-8234-123456789abc',
  'status': 'completed',
  'scenario': 'busier',
  'fixture': profile.wireValue,
  'line_id': 8,
  'stop_id': 123,
  'synthetic_user_pool_size': 23,
  'active_participant_count': active,
  'baseline_score': 10,
  'baseline_slot': 95,
  'before': snapshot(0.5, 'QUIETER'),
  'after': snapshot(2),
  'accepted_events': [event(1, 'ACCEPTED', 3), event(2, 'ACCEPTED', 4)],
  'suppressed_events': [event(1, 'SUPPRESSED_COOLDOWN', 0)],
  'future_field': true,
};

SimulationResult parse(Map<String, dynamic> json) =>
    SimulationResult.fromJson(json, scenario: scenario, fixture: fixture);

http.Response reply(
  Object body, [
  int status = 200,
  Map<String, String>? headers,
]) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  status,
  headers: headers ?? const {},
);

http.Response error(int status, String code, {String? retryAfter}) => reply(
  {
    'error': {'code': code, 'message': 'Controlled test response'},
  },
  status,
  retryAfter == null ? null : {'retry-after': retryAfter},
);

AdminSimulationService service(
  Future<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 1),
}) => AdminSimulationService(
  ApiClient(client: MockClient(handler), baseUrl: base, timeout: timeout),
);

AdminSession session(
  MemoryTokenStorage storage,
  Future<http.Response> Function(http.Request) simulate, {
  int expiresIn = 900,
}) {
  var loginNumber = 0;
  return AdminSession(
    storage: storage,
    client: ApiClient(
      baseUrl: base,
      client: MockClient(
        (request) async => request.method == 'GET'
            ? reply(admin.toJson())
            : reply({
                'access_token': 'fixture-token-${++loginNumber}',
                'token_type': 'bearer',
                'expires_in': expiresIn,
                'user': admin.toJson(),
              }),
      ),
    ),
    simulation: service(simulate, timeout: const Duration(seconds: 30)),
  );
}

final start = find.widgetWithText(FilledButton, 'Simülasyonu başlat');

Future<void> choose(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pump();
}

Future<void> preparePage(
  WidgetTester tester,
  RunSimulation run, {
  double width = 1440,
  DateTime Function()? now,
  Key? key,
}) async {
  await tester.binding.setSurfaceSize(Size(width, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: AdminDashboardScreen(
        key: key,
        user: admin,
        onSignOut: () {},
        onRun: run,
        now: now ?? DateTime.now,
      ),
    ),
  );
}

Future<void> mountSession(WidgetTester tester, AdminSession session) async {
  await tester.binding.setSurfaceSize(const Size(1440, 1100));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(AdminApp(session: session));
  await session.signIn(admin.email, 'fixture-password');
  await tester.pump();
}

Future<void> startRun(WidgetTester tester) async {
  await choose(tester, 'Busier');
  await choose(tester, 'PDF');
  await tester.ensureVisible(start);
  await tester.tap(start);
  await tester.pump();
}

void main() {
  group('response modeli', () {
    test(
      'şema alanlarını, sayıları, olayları ve zamanları değişmeden okur',
      () {
        final result = parse(payload());
        expect(result.runId, '12345678-1234-4234-8234-123456789abc');
        expect(result.status, SimulationStatus.completed);
        expect(result.scenario, scenario);
        expect(result.fixture, fixture);
        expect((result.lineId, result.stopId), (8, 123));
        expect(
          (result.syntheticUserPoolSize, result.activeParticipantCount),
          (23, 2),
        );
        expect((result.baselineScore, result.baselineSlot), (10.0, 95));
        expect(result.before.ratio, 0.5);
        expect(result.after.ratio, 2.0);
        expect(result.after.currentScore, 21);
        expect(result.before.calculatedAt, DateTime.parse(instant));
        expect(result.acceptedEvents.map((e) => (e.participantNo, e.points)), [
          (1, 3),
          (2, 4),
        ]);
        expect(
          result.acceptedEvents.first.status,
          SimulationEventStatus.accepted,
        );
        expect(
          result.suppressedEvents.single.status,
          SimulationEventStatus.suppressedCooldown,
        );
        expect(
          result.suppressedEvents.single.serverTimestamp,
          DateTime.parse(instant),
        );
        expect(() => result.acceptedEvents.clear(), throwsUnsupportedError);
      },
    );

    test('INSUFFICIENT_DATA kategorisini okur ve admin şemasına göre null ratio reddeder', () {
      final json = payload()..['before'] = snapshot(0, 'INSUFFICIENT_DATA');
      expect(
        parse(json).before.category,
        SimulationDemandCategory.insufficientData,
      );
      (json['before'] as Map)['ratio'] = null;
      expect(() => parse(json), throwsFormatException);
    });

    test('eksik zorunlu alanı ve hatalı iç alanları reddeder', () {
      for (final field in payload().keys.where(
        (key) => key != 'future_field',
      )) {
        expect(
          () => parse(payload()..remove(field)),
          throwsFormatException,
          reason: field,
        );
      }
      for (final entry in <String, Object>{
        'run_id': 'not-a-uuid',
        'status': 'running',
        'baseline_slot': 96,
        'baseline_score': 0,
        'line_id': 1.2,
        'active_participant_count': 24,
        'before': snapshot(-1),
        'after': snapshot(1, 'UNSUPPORTED'),
        'accepted_events': [event(1, 'SUPPRESSED_COOLDOWN', 0)],
        'suppressed_events': [event(0, 'SUPPRESSED_COOLDOWN', 0)],
      }.entries) {
        expect(
          () => parse(payload()..[entry.key] = entry.value),
          throwsFormatException,
          reason: entry.key,
        );
      }
      for (final bad in [
        'not-a-date',
        '2026-02-30T14:23:04Z',
        '2026-12-14T25:23:04Z',
      ]) {
        expect(
          () => parse(
            payload()..['before'] = (snapshot(0)..['calculated_at'] = bad),
          ),
          throwsFormatException,
        );
      }
    });

    test('senaryo veya fixture değiştirilen yanıtı reddeder', () {
      expect(
        () => parse(payload()..['scenario'] = 'normal'),
        throwsFormatException,
      );
      expect(
        () => parse(payload(profile: SimulationFixture.markdown)),
        throwsFormatException,
      );
    });
  });

  group('HTTP ve hata sözleşmesi', () {
    test('tek prefix, Bearer, doğru JSON ve iki fixture', () async {
      final requests = <http.Request>[];
      final api = service((request) async {
        requests.add(request);
        final body = jsonDecode(request.body) as Map;
        return reply(
          payload(
            profile: body['fixture'] == 'pdf'
                ? fixture
                : SimulationFixture.markdown,
          ),
        );
      });
      addTearDown(api.close);
      for (final profile in SimulationFixture.values) {
        final result = await api.run(
          scenario,
          profile,
          accessToken: 'fixture-token',
        );
        final request = requests.last;
        expect(request.method, 'POST');
        expect(request.url.toString(), '$base/admin/scenarios/busier/run');
        expect(request.headers['authorization'], 'Bearer fixture-token');
        expect(request.headers['content-type'], startsWith('application/json'));
        expect(jsonDecode(request.body), {
          'scenario': 'busier',
          'fixture': profile.wireValue,
        });
        expect(result.fixture, profile);
      }
      expect(requests, hasLength(2));
    });

    test('HTTP hataları ve Retry-After tek çağrıyla iletilir, belirsizlik doğru sınıflanır', () async {
      final cases = [
        (401, 'TOKEN_EXPIRED', false),
        (403, 'FORBIDDEN', false),
        (422, 'VALIDATION_ERROR', false),
        (429, 'RATE_LIMITED', false),
        (503, 'SIMULATION_WORKER_UNAVAILABLE', false),
        (503, 'RATE_LIMIT_UNAVAILABLE', false),
        (503, 'SIMULATION_ISOLATION_FAILED', true),
        (503, 'SIMULATION_FAILED', true),
        (504, 'UNKNOWN_ERROR', true),
      ];
      for (final (status, code, unknown) in cases) {
        var count = 0;
        final api = service((_) async {
          count++;
          return error(status, code, retryAfter: status == 429 ? '3' : null);
        });
        addTearDown(api.close);
        await expectLater(
          api.run(scenario, fixture, accessToken: 'fixture-token'),
          throwsA(
            isA<ApiException>()
                .having((e) => e.statusCode, 'status', status)
                .having((e) => e.code, 'code', code)
                .having(
                  (e) => e.retryAfterSeconds,
                  'Retry-After',
                  status == 429 ? 3 : null,
                )
                .having(
                  (e) => simulationError(e) is SimulationUnknown,
                  'unknown',
                  unknown,
                ),
          ),
        );
        expect(count, 1);
      }
    });

    test(
      'timeout, bağlantı kaybı ve bozuk yanıt retry olmadan belirsiz kalır',
      () async {
        final delayed = Completer<http.Response>();
        final handlers = [
          ((http.Request _) => delayed.future, 'REQUEST_TIMEOUT'),
          (
            (http.Request request) async =>
                throw http.ClientException('test connection error'),
            'NETWORK_ERROR',
          ),
          (
            (http.Request _) async => http.Response('Invalid JSON', 200),
            'INVALID_RESPONSE',
          ),
          (
            (http.Request _) async => reply({'status': 'completed'}),
            'INVALID_RESPONSE',
          ),
          (
            (http.Request _) async =>
                reply(payload(profile: SimulationFixture.markdown)),
            'INVALID_RESPONSE',
          ),
        ];
        for (final (handler, code) in handlers) {
          var count = 0;
          final api = service((request) {
            count++;
            return handler(request);
          }, timeout: const Duration(milliseconds: 10));
          addTearDown(api.close);
          await expectLater(
            api.run(scenario, fixture, accessToken: 'fixture-token'),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.code, 'code', code)
                  .having(
                    (e) => simulationError(e),
                    'state',
                    isA<SimulationUnknown>(),
                  ),
            ),
          );
          expect(count, 1);
        }
        delayed.complete(reply(payload()));
      },
    );
  });

  testWidgets(
    'iki seçimle etkinleşir, ikinci tetiklemeyi ve seçim değişimini kilitler',
    (tester) async {
      final requests = <http.Request>[];
      final result = Completer<http.Response>();
      final storage = MemoryTokenStorage();
      final current = session(storage, (request) {
        requests.add(request);
        return result.future;
      });
      await mountSession(tester, current);
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      await choose(tester, 'Busier');
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      await choose(tester, 'PDF');
      final submit = tester.widget<FilledButton>(start).onPressed!;
      submit();
      submit();
      await tester.pump();
      expect(requests, hasLength(1));
      expect(
        requests.single.headers['authorization'],
        'Bearer fixture-token-1',
      );
      expect(jsonDecode(requests.single.body), {
        'scenario': 'busier',
        'fixture': 'pdf',
      });
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(
        tester
            .widgetList<RadioListTile<SimulationScenario>>(
              find.byType(RadioListTile<SimulationScenario>),
            )
            .every((tile) => tile.enabled == false),
        isTrue,
      );
      expect(
        tester
            .widgetList<RadioListTile<SimulationFixture>>(
              find.byType(RadioListTile<SimulationFixture>),
            )
            .every((tile) => tile.enabled == false),
        isTrue,
      );
      final progress = find.byType(LinearProgressIndicator);
      expect(tester.widget<LinearProgressIndicator>(progress).value, isNull);
      expect(find.text('Simülasyon gerçekleştiriliyor'), findsOneWidget);
      expect(find.text('Busier · PDF'), findsOneWidget);
      expect(find.textContaining('İşlem sunucuda yürütülüyor'), findsOneWidget);

      result.complete(reply(payload()));
      await tester.pumpAndSettle();
      expect(find.text('Tamamlandı'), findsOneWidget);
      expect(find.text('Busier · PDF · 2 etkin katılımcı'), findsOneWidget);
      expect(find.text('23'), findsOneWidget);
      expect(find.text('API sonucu · Hat 8 · Durak 123'), findsOneWidget);
      await choose(tester, 'Markdown');
      expect(find.text('Tamamlandı'), findsNothing);
      expect(find.text('—'), findsOneWidget);
    },
  );

  testWidgets(
    'belirsiz sonuç ve kesin istek reddi ayrılır, yeni gönderim açık eylem ister',
    (tester) async {
      var count = 0;
      final rejected = Completer<SimulationResult>();
      await preparePage(tester, (_, _) async {
        count++;
        if (count == 1) return parse(payload());
        if (count == 2) {
          throw const ApiException(
            code: 'SIMULATION_FAILED',
            statusCode: 503,
            message: '',
          );
        }
        return rejected.future;
      });
      await startRun(tester);
      expect(find.text('Tamamlandı'), findsOneWidget);
      await tester.tap(start);
      await tester.pump();
      expect(find.text('Sonuç belirsiz'), findsOneWidget);
      expect(find.textContaining(SimulationUnknown.message), findsOneWidget);
      expect(find.text('Tamamlandı'), findsNothing);
      await tester.pump(const Duration(seconds: 2));
      expect(count, 2);
      await choose(tester, 'Markdown');
      expect(
        find.textContaining('Son belirsiz çalışma: Busier · PDF'),
        findsOneWidget,
      );
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump();
      expect(count, 2);
      expect(
        find.textContaining(SimulationUnknown.retryNotice),
        findsOneWidget,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(count, 2);
      expect(find.text('Onayla ve başlat'), findsNothing);
      await tester.tap(start);
      await tester.pump();
      final previousApproval = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Onayla ve başlat'),
          )
          .onPressed!;
      await choose(tester, 'Normal');
      expect(find.text('Onayla ve başlat'), findsNothing);
      expect(
        find.textContaining('Son belirsiz çalışma: Busier · PDF'),
        findsOneWidget,
      );
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump();
      final approve = find.widgetWithText(FilledButton, 'Onayla ve başlat');
      expect(find.textContaining('Normal · Markdown.'), findsOneWidget);
      previousApproval();
      expect(count, 2);
      final submit = tester.widget<FilledButton>(approve).onPressed!;
      submit();
      submit();
      await tester.pump();
      expect(count, 3);
      rejected.completeError(
        const ApiException(
          code: 'VALIDATION_ERROR',
          statusCode: 422,
          message: '',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Simülasyon isteği geçersiz.'), findsOneWidget);
      expect(find.text('Sonuç belirsiz'), findsNothing);
      expect(
        find.textContaining('Son belirsiz çalışma: Busier · PDF'),
        findsOneWidget,
      );
    },
  );

  testWidgets('yalnızca geçerli Retry-After yanıtında gönderimi bekletir', (
    tester,
  ) async {
    var requests = 0;
    final current = session(MemoryTokenStorage(), (_) async {
      requests++;
      return error(
        429,
        'RATE_LIMITED',
        retryAfter: requests == 1 ? '3' : 'unknown',
      );
    });
    await mountSession(tester, current);
    await startRun(tester);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    expect(find.text('Kalan bekleme: 3 saniye'), findsOneWidget);
    await choose(tester, 'Markdown');
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(requests, 1);
    await tester.tap(start);
    await tester.pump();
    expect(requests, 2);
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(
      find.text('İstek sınırına ulaşıldı. Bir süre sonra tekrar deneyin.'),
      findsOneWidget,
    );
  });

  for (final (status, code) in [(401, 'TOKEN_EXPIRED'), (403, 'FORBIDDEN')]) {
    test('güncel simülasyon HTTP $status oturumunu temizler', () async {
      final storage = MemoryTokenStorage();
      final current = session(storage, (_) async => error(status, code));
      addTearDown(current.dispose);
      await current.signIn(admin.email, 'fixture-password');
      await expectLater(
        current.simulate!(scenario, fixture),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'REQUEST_CANCELLED',
          ),
        ),
      );
      expect(current.user, isNull);
      expect(await storage.readToken(), isNull);
      expect(
        current.message,
        contains(status == 401 ? 'sona erdi' : 'yetkisi bulunmuyor'),
      );
    });

    test(
      'eski simülasyon HTTP $status yeni oturum tokenını temizlemez',
      () async {
        final storage = MemoryTokenStorage();
        final pending = Completer<http.Response>();
        final sent = Completer<void>();
        final current = session(storage, (_) {
          sent.complete();
          return pending.future;
        });
        addTearDown(current.dispose);
        await current.signIn(admin.email, 'fixture-password');
        final stale = expectLater(
          current.simulate!(scenario, fixture),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              'REQUEST_CANCELLED',
            ),
          ),
        );
        await sent.future;
        await current.signOut();
        await current.signIn(admin.email, 'fixture-password');
        pending.complete(error(status, code));
        await stale;
        expect(current.user?.role, 'admin');
        expect(await storage.readToken(), 'fixture-token-2');
      },
    );
  }

  testWidgets(
    'çıkış ve yeniden girişten sonra eski başarı yeni panele geçmez',
    (tester) async {
      final pending = Completer<http.Response>();
      final storage = MemoryTokenStorage();
      final current = session(storage, (_) => pending.future);
      await mountSession(tester, current);
      await startRun(tester);
      await tester.tap(find.text('Çıkış'));
      await tester.pump();
      expect(
        find.textContaining('işlem sunucuda devam edebilir'),
        findsOneWidget,
      );
      expect(await storage.readToken(), isNotNull);
      await choose(tester, 'Çıkışı onayla');
      await current.signIn(admin.email, 'fixture-password');
      await tester.pump();
      pending.complete(reply(payload()));
      await tester.pumpAndSettle();
      expect(find.text('Henüz gerçek sonuç yok.'), findsOneWidget);
      expect(find.text('Tamamlandı'), findsNothing);
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(await storage.readToken(), 'fixture-token-2');
    },
  );

  testWidgets('yeni çalışma ve çıkış önceki sonuç ve filtreyi temizler', (
    tester,
  ) async {
    final next = Completer<http.Response>();
    var requests = 0;
    final storage = MemoryTokenStorage();
    final current = session(storage, (_) async {
      if (++requests == 1) return reply(payload());
      return next.future;
    });
    await mountSession(tester, current);
    await startRun(tester);
    await tester.pumpAndSettle();
    await choose(tester, 'Engellenen (1)');
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(1));

    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    expect(find.text('Tamamlandı'), findsNothing);
    expect(find.byType(DataTable), findsNothing);
    next.complete(
      reply(payload()..['run_id'] = '12345678-1234-4234-8234-123456789abd'),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<DataTable>(find.byType(DataTable)).rows, hasLength(3));

    final logout = find.text('Çıkış');
    await tester.ensureVisible(logout);
    await tester.tap(logout);
    await tester.pumpAndSettle();
    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Tamamlandı'), findsNothing);
    expect(find.byType(DataTable), findsNothing);
    expect(await storage.readToken(), isNull);
  });

  testWidgets('süre dolumu bekleyen simülasyonu panelden ayırır', (
    tester,
  ) async {
    final pending = Completer<http.Response>();
    final storage = MemoryTokenStorage();
    final current = session(storage, (_) => pending.future, expiresIn: 2);
    await mountSession(tester, current);
    await startRun(tester);
    await tester.pump(const Duration(seconds: 2));
    pending.complete(reply(payload()));
    await tester.pumpAndSettle();
    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Tamamlandı'), findsNothing);
    expect(await storage.readToken(), isNull);
  });

  testWidgets(
    'dispose sonrası gelen sonuç render edilmez veya state güncellemez',
    (tester) async {
      final pending = Completer<SimulationResult>();
      await preparePage(tester, (_, _) => pending.future);
      await startRun(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      pending.complete(parse(payload()));
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('kalan süre deadline ile güncellenir ve erken gönderim olmaz', (
    tester,
  ) async {
    var requests = 0;
    final now = tester.binding.clock.now;
    await preparePage(tester, (_, _) async {
      requests++;
      throw const ApiException(
        code: 'RATE_LIMITED',
        message: 'private test marker',
        statusCode: 429,
        retryAfterSeconds: 5,
      );
    }, now: now);
    await startRun(tester);
    expect(find.text('Kalan bekleme: 5 saniye'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('Kalan bekleme: 2 saniye'), findsOneWidget);
    await choose(tester, 'Normal');
    expect(find.text('Kalan bekleme: 2 saniye'), findsOneWidget);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(find.textContaining('Kalan bekleme'), findsNothing);
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(requests, 1);
  });

  testWidgets(
    'çıkış eski rate-limit timerını ve açık onayı yeni oturuma taşımaz',
    (tester) async {
      var requests = 0;
      final current = session(MemoryTokenStorage(), (_) async {
        return ++requests == 1
            ? error(429, 'RATE_LIMITED', retryAfter: '5')
            : error(503, 'SIMULATION_FAILED');
      });
      await mountSession(tester, current);
      await startRun(tester);
      expect(find.textContaining('Kalan bekleme'), findsOneWidget);
      await choose(tester, 'Çıkış');
      await current.signIn(admin.email, 'fixture-password');
      await tester.pump();
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Henüz gerçek sonuç yok.'), findsOneWidget);
      expect(find.textContaining('Bekleme süresi sona erdi'), findsNothing);
      expect(requests, 1);

      await startRun(tester);
      await choose(tester, 'Simülasyonu başlat');
      expect(find.text('Onayla ve başlat'), findsOneWidget);
      await choose(tester, 'Çıkış');
      await current.signIn(admin.email, 'fixture-password');
      await tester.pump();
      expect(find.text('Onayla ve başlat'), findsNothing);
      expect(find.textContaining('Son belirsiz çalışma'), findsNothing);
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(requests, 2);
    },
  );

  testWidgets('geç pano yanıtı önceki sonucun geri bildirimini taşımaz', (
    tester,
  ) async {
    final pending = Completer<void>();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var clipboardCalls = 0;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardCalls++;
        await pending.future;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    final current = session(
      MemoryTokenStorage(),
      (_) async => reply(payload()),
    );
    await mountSession(tester, current);
    await startRun(tester);
    await choose(tester, 'Run ID kopyala');
    expect(clipboardCalls, 1);
    await choose(tester, 'Çıkış');
    await current.signIn(admin.email, 'fixture-password');
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('Run ID kopyalandı'), findsNothing);
    expect(find.textContaining('Run ID kopyalanamadı'), findsNothing);
    expect(find.text('Henüz gerçek sonuç yok.'), findsOneWidget);
  });

  test('güvenli hata metinleri ham backend içeriğini kullanmadan ayrışır', () {
    final cases = [
      (401, 'TOKEN_EXPIRED', 'Oturumunuz sona erdi.'),
      (403, 'FORBIDDEN', 'Yönetici yetkisi reddedildi.'),
      (422, 'VALIDATION_ERROR', 'Simülasyon isteği geçersiz.'),
      (
        429,
        'RATE_LIMITED',
        'İstek sınırına ulaşıldı. Bir süre sonra tekrar deneyin.',
      ),
      (
        503,
        'SIMULATION_WORKER_UNAVAILABLE',
        'Simülasyon hizmeti şu anda kullanılamıyor.',
      ),
      (
        503,
        'RATE_LIMIT_UNAVAILABLE',
        'İstek sınırı hizmeti şu anda kullanılamıyor.',
      ),
      (
        503,
        'SIMULATION_ISOLATION_FAILED',
        'Simülasyon izolasyonu doğrulanamadı.',
      ),
      (
        503,
        'SIMULATION_FAILED',
        'Sunucu tamamlanmış bir simülasyon sonucu doğrulayamadı.',
      ),
      (500, 'private-test-code', 'Sunucudan beklenmeyen bir yanıt alındı.'),
      (null, 'NETWORK_ERROR', 'Simülasyon bağlantısı kesildi.'),
      (null, 'REQUEST_TIMEOUT', 'Simülasyon isteği zaman aşımına uğradı.'),
      (null, 'INVALID_RESPONSE', 'Sunucu yanıtı geçerli bir sonuç içermiyor.'),
    ];
    for (final (status, code, expected) in cases) {
      final state = simulationError(
        ApiException(
          statusCode: status,
          code: code,
          message: 'private test message',
        ),
      );
      expect(switch (state) {
        SimulationFailure(:final message) => message,
        SimulationUnknown(:final reason) => reason,
        _ => fail('Expected an error state'),
      }, expected);
    }
  });

  testWidgets('loading, hata, bekleme ve onay dört genişlikte okunur', (
    tester,
  ) async {
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final (width, scale) in [
      (1440.0, 1.0),
      (1024.0, 1.0),
      (768.0, 1.0),
      (390.0, 1.0),
      (390.0, 1.5),
      (390.0, 2.0),
    ]) {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      final pending = Completer<SimulationResult>();
      var count = 0;
      await preparePage(
        tester,
        (_, _) async {
          count++;
          if (count == 1) return pending.future;
          if (count == 2) {
            throw const ApiException(
              code: 'RATE_LIMITED',
              message: 'private marker',
              statusCode: 429,
              retryAfterSeconds: 2,
            );
          }
          throw const FormatException('private transport marker');
        },
        width: width,
        key: ValueKey((width, scale)),
      );
      await startRun(tester);
      final loading = find.text('Simülasyon gerçekleştiriliyor');
      await tester.ensureVisible(loading);
      await tester.pump();
      expect(loading.hitTestable(), findsOneWidget);
      await choose(tester, 'Çıkış');
      final exitNotice = find.textContaining('işlem sunucuda devam edebilir');
      await tester.ensureVisible(exitNotice);
      await tester.pump();
      expect(exitNotice.hitTestable(), findsOneWidget);
      await choose(tester, 'Vazgeç');
      expect(loading, findsOneWidget);
      pending.completeError(
        const ApiException(
          code: 'VALIDATION_ERROR',
          message: 'private marker',
          statusCode: 422,
        ),
      );
      await tester.pump();
      expect(find.text('İstek reddedildi'), findsOneWidget);
      expect(find.textContaining('private marker'), findsNothing);
      await choose(tester, 'Simülasyonu başlat');
      final rate = find.text('Kalan bekleme: 2 saniye');
      await tester.ensureVisible(rate);
      await tester.pump();
      expect(rate.hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await choose(tester, 'Simülasyonu başlat');
      expect(find.text('Sonuç belirsiz'), findsOneWidget);
      expect(find.textContaining('private transport marker'), findsNothing);
      await choose(tester, 'Simülasyonu başlat');
      final confirm = find.text('Onayla ve başlat');
      await tester.ensureVisible(confirm);
      await tester.pump();
      final bounds = tester.getRect(confirm);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(width));
      expect(tester.takeException(), isNull);
      expect(count, 3);
    }
  });

  testWidgets(
    'resize bekleyen istek, doğrulanmış sonuç ve olay filtresini korur',
    (tester) async {
      final pending = Completer<SimulationResult>();
      final calls = <(SimulationScenario, SimulationFixture)>[];
      await preparePage(tester, (scenario, profile) {
        calls.add((scenario, profile));
        return pending.future;
      });
      await startRun(tester);
      await tester.binding.setSurfaceSize(const Size(390, 650));
      await tester.pump();
      expect(find.text('Simülasyon gerçekleştiriliyor'), findsOneWidget);
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(
        tester
            .widget<RadioGroup<SimulationScenario>>(
              find.byType(RadioGroup<SimulationScenario>),
            )
            .groupValue,
        SimulationScenario.busier,
      );
      expect(
        tester
            .widget<RadioGroup<SimulationFixture>>(
              find.byType(RadioGroup<SimulationFixture>),
            )
            .groupValue,
        SimulationFixture.pdf,
      );
      expect(calls, [(SimulationScenario.busier, SimulationFixture.pdf)]);

      pending.complete(parse(payload()));
      await tester.pumpAndSettle();
      expect(find.text('Tamamlandı'), findsOneWidget);
      await choose(tester, 'Engellenen (1)');
      expect(
        tester.widget<DataTable>(find.byType(DataTable)).rows,
        hasLength(1),
      );
      for (final width in [1024.0, 768.0, 1440.0, 390.0]) {
        await tester.binding.setSurfaceSize(Size(width, 650));
        await tester.pumpAndSettle();
        expect(find.text('Busier · PDF · 2 etkin katılımcı'), findsOneWidget);
        expect(
          tester
              .widget<ChoiceChip>(
                find.widgetWithText(ChoiceChip, 'Engellenen (1)'),
              )
              .selected,
          isTrue,
        );
        expect(
          tester.widget<DataTable>(find.byType(DataTable)).rows,
          hasLength(1),
        );
        expect(tester.takeException(), isNull);
      }
      expect(calls, hasLength(1));
    },
  );

  testWidgets('resize rate-limit deadline ve açık onayın güvenliğini korur', (
    tester,
  ) async {
    final calls = <(SimulationScenario, SimulationFixture)>[];
    await preparePage(tester, (scenario, profile) async {
      calls.add((scenario, profile));
      if (calls.length == 1) {
        throw const ApiException(
          code: 'RATE_LIMITED',
          message: 'fixture',
          statusCode: 429,
          retryAfterSeconds: 4,
        );
      }
      if (calls.length == 2) {
        throw const ApiException(code: 'REQUEST_TIMEOUT', message: 'fixture');
      }
      return parse(payload());
    }, now: tester.binding.clock.now);
    await startRun(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.binding.setSurfaceSize(const Size(390, 650));
    await tester.pump();
    expect(find.text('Kalan bekleme: 3 saniye'), findsOneWidget);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    await choose(tester, 'Markdown');
    await tester.binding.setSurfaceSize(const Size(1024, 650));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Kalan bekleme: 1 saniye'), findsOneWidget);
    expect(tester.widget<FilledButton>(start).onPressed, isNull);
    expect(calls, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(calls, hasLength(1));

    await choose(tester, 'Simülasyonu başlat');
    expect(
      find.textContaining('Son belirsiz çalışma: Busier · Markdown'),
      findsOneWidget,
    );
    await choose(tester, 'PDF');
    await choose(tester, 'Simülasyonu başlat');
    final approve = find.text('Onayla ve başlat');
    await tester.binding.setSurfaceSize(const Size(390, 650));
    await tester.pumpAndSettle();
    expect(approve, findsOneWidget);
    expect(
      find.textContaining('Son belirsiz çalışma: Busier · Markdown'),
      findsOneWidget,
    );
    expect(calls, hasLength(2));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(approve, findsNothing);
    expect(calls, hasLength(2));
    await choose(tester, 'Simülasyonu başlat');
    await tester.binding.setSurfaceSize(const Size(1440, 900));
    await tester.pumpAndSettle();
    await choose(tester, 'Onayla ve başlat');
    expect(calls, [
      (SimulationScenario.busier, SimulationFixture.pdf),
      (SimulationScenario.busier, SimulationFixture.markdown),
      (SimulationScenario.busier, SimulationFixture.pdf),
    ]);
    expect(find.text('Tamamlandı'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
