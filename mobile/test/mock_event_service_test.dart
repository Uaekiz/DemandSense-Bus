import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';

import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_event_service.dart';
import 'package:demandsense_bus/services/mock_demand_store.dart';

void main() {
  late DateTime now;
  late MockAuthService authService;
  late MockDemandStore store;
  late MockEventService eventService;

  setUp(() {
    now = DateTime.utc(2026, 11, 29, 12);

    authService = MockAuthService();

    store = MockDemandStore(clock: () => now, initialScore: 7);

    eventService = MockEventService(authService: authService, store: store);
  });

  Future<void> login() async {
    await authService.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  }

  InteractionEvent stopView(double seconds, {int stopId = 101}) {
    return InteractionEvent.stopView(
      lineId: 1,
      stopId: stopId,
      dwellSeconds: seconds,
    );
  }

  test('Accepts stop view at exactly three seconds', () async {
    await login();

    final result = await eventService.submitEvent(stopView(3.0));

    expect(result.status, EventStatus.accepted);
    expect(result.points, 1);
    expect(result.eventId, isNotNull);
    expect(store.getCurrentScore(1), 8);
  });

  test('Does not score short stop views', () async {
    await login();

    final result = await eventService.submitEvent(stopView(2.9));

    expect(result.status, EventStatus.notEligible);
    expect(result.points, 0);
    expect(store.getCurrentScore(1), 7);
  });

  test('Short stop views do not start cooldown', () async {
    await login();

    await eventService.submitEvent(stopView(2.9));

    final result = await eventService.submitEvent(stopView(3.0));

    expect(result.status, EventStatus.accepted);
    expect(result.points, 1);
  });

  test('Awards three points for line tracking', () async {
    await login();

    final result = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(result.status, EventStatus.accepted);
    expect(result.points, 3);
    expect(store.getCurrentScore(1), 10);
  });

  test('Suppresses repeated stop views during cooldown', () async {
    await login();

    await eventService.submitEvent(stopView(4.2));

    final result = await eventService.submitEvent(stopView(5.0));

    expect(result.status, EventStatus.suppressedCooldown);

    expect(result.points, 0);
    expect(result.retryAfterSeconds, 900);
    expect(store.getCurrentScore(1), 8);
  });

  test('Suppresses repeated line tracking', () async {
    await login();

    final event = InteractionEvent.lineTracking(lineId: 1);

    await eventService.submitEvent(event);

    final result = await eventService.submitEvent(event);

    expect(result.status, EventStatus.suppressedCooldown);

    expect(result.points, 0);
    expect(store.getCurrentScore(1), 10);
  });

  test('Returns remaining cooldown seconds', () async {
    await login();

    await eventService.submitEvent(stopView(4.2));

    now = now.add(const Duration(seconds: 300));

    final result = await eventService.submitEvent(stopView(4.2));

    expect(result.status, EventStatus.suppressedCooldown);

    expect(result.retryAfterSeconds, 600);
  });

  test('Accepts event after cooldown expires', () async {
    await login();

    await eventService.submitEvent(stopView(4.2));

    now = now.add(const Duration(seconds: 900));

    final result = await eventService.submitEvent(stopView(4.2));

    expect(result.status, EventStatus.accepted);
    expect(result.points, 1);
  });

  test('Separates cooldowns by stop', () async {
    await login();

    await eventService.submitEvent(stopView(4.2, stopId: 101));

    final result = await eventService.submitEvent(stopView(4.2, stopId: 102));

    expect(result.status, EventStatus.accepted);
    expect(result.points, 1);
    expect(store.getCurrentScore(1), 9);
  });

  test('Separates cooldowns by event type', () async {
    await login();

    await eventService.submitEvent(stopView(4.2));

    final result = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(result.status, EventStatus.accepted);
    expect(result.points, 3);
    expect(store.getCurrentScore(1), 11);
  });

  test('Rejects unknown line ID', () async {
    await login();

    await expectLater(
      eventService.submitEvent(InteractionEvent.lineTracking(lineId: 999)),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'NOT_FOUND'),
      ),
    );
  });

  test('Rejects unknown stop ID', () async {
    await login();

    await expectLater(
      eventService.submitEvent(stopView(4.2, stopId: 999)),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'NOT_FOUND'),
      ),
    );
  });

  test('Rejects unauthenticated event requests', () async {
    await expectLater(
      eventService.submitEvent(stopView(4.2)),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'TOKEN_MISSING',
        ),
      ),
    );
  });
}
