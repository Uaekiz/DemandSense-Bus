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
    expect(result.cooldownUntil, now.add(const Duration(seconds: 900)));
    expect(result.retryAfterSeconds, isNull);
    expect(store.getCurrentScore(1), 8);
  });

  test('Does not score short stop views', () async {
    await login();

    final result = await eventService.submitEvent(stopView(2.9));

    expect(result.status, EventStatus.notEligible);
    expect(result.points, 0);
    expect(result.eventId, isNotNull);
    expect(result.cooldownUntil, isNull);
    expect(result.retryAfterSeconds, isNull);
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
    expect(result.eventId, isNull);
    expect(result.points, 0);
    expect(result.cooldownUntil, isNull);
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

  test('Shares cooldown across different stops on the same line', () async {
    await login();

    final first = await eventService.submitEvent(stopView(4.2, stopId: 101));

    final second = await eventService.submitEvent(stopView(4.2, stopId: 102));

    expect(first.status, EventStatus.accepted);
    expect(first.points, 1);

    expect(second.status, EventStatus.suppressedCooldown);
    expect(second.points, 0);
    expect(second.eventId, isNull);
    expect(second.cooldownUntil, isNull);
    expect(second.retryAfterSeconds, 900);

    expect(store.getCurrentScore(1), 8);
  });

  test(
    'Upgrades stop contribution to three points with line tracking',
    () async {
      await login();

      final first = await eventService.submitEvent(stopView(4.2));

      final second = await eventService.submitEvent(
        InteractionEvent.lineTracking(lineId: 1),
      );

      expect(first.status, EventStatus.accepted);
      expect(first.points, 1);

      expect(second.status, EventStatus.accepted);
      expect(second.points, 2);
      expect(second.eventId, isNotNull);
      expect(second.eventId, isNot(first.eventId));
      expect(second.retryAfterSeconds, isNull);

      expect(store.getCurrentScore(1), 10);
    },
  );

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

  test('Validates all five pilot stops without inflating demand', () async {
    await login();

    for (final stopId in [100, 101, 102, 103, 104]) {
      final result = await eventService.submitEvent(
        stopView(3.0, stopId: stopId),
      );

      if (stopId == 100) {
        expect(result.status, EventStatus.accepted);
        expect(result.eventId, isNotNull);
        expect(result.points, 1);
      } else {
        expect(result.status, EventStatus.suppressedCooldown);
        expect(result.eventId, isNull);
        expect(result.points, 0);
        expect(result.retryAfterSeconds, 900);
      }
    }

    expect(store.getCurrentScore(1), 8);
  });

  test('Returns unique event IDs for short stop views', () async {
    await login();

    final first = await eventService.submitEvent(stopView(2.9));

    final second = await eventService.submitEvent(stopView(1.0));

    expect(first.status, EventStatus.notEligible);
    expect(second.status, EventStatus.notEligible);
    expect(first.eventId, isNotNull);
    expect(second.eventId, isNotNull);
    expect(first.eventId, isNot(second.eventId));

    expect(first.points, 0);
    expect(second.points, 0);
    expect(store.getCurrentScore(1), 7);
  });

  test('Accepted and non-eligible events have distinct IDs', () async {
    await login();

    final shortView = await eventService.submitEvent(stopView(2.9));

    final acceptedView = await eventService.submitEvent(stopView(3.0));

    final suppressedView = await eventService.submitEvent(stopView(4.0));

    expect(shortView.status, EventStatus.notEligible);
    expect(acceptedView.status, EventStatus.accepted);
    expect(suppressedView.status, EventStatus.suppressedCooldown);

    expect(shortView.eventId, isNotNull);
    expect(acceptedView.eventId, isNotNull);
    expect(shortView.eventId, isNot(acceptedView.eventId));
    expect(suppressedView.eventId, isNull);

    expect(store.getCurrentScore(1), 8);
  });

  test('Short views remain non-eligible during active cooldown', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    final shortView = await eventService.submitEvent(stopView(2.9));

    expect(shortView.status, EventStatus.notEligible);
    expect(shortView.eventId, isNotNull);
    expect(shortView.points, 0);
    expect(shortView.cooldownUntil, isNull);

    final repeatedView = await eventService.submitEvent(stopView(4.0));

    expect(repeatedView.status, EventStatus.suppressedCooldown);
    expect(repeatedView.retryAfterSeconds, 900);
    expect(store.getCurrentScore(1), 8);
  });

  test('Direct tracking suppresses subsequent stop views', () async {
    await login();

    final tracking = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    final view = await eventService.submitEvent(stopView(5.0));

    expect(tracking.status, EventStatus.accepted);
    expect(tracking.points, 3);

    expect(view.status, EventStatus.suppressedCooldown);
    expect(view.points, 0);
    expect(view.eventId, isNull);

    expect(store.getCurrentScore(1), 10);
  });

  test('Suppresses all eligible interactions after reaching cap', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    await eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    final stopResult = await eventService.submitEvent(
      stopView(5.0, stopId: 104),
    );

    final trackingResult = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(stopResult.status, EventStatus.suppressedCooldown);
    expect(stopResult.points, 0);

    expect(trackingResult.status, EventStatus.suppressedCooldown);
    expect(trackingResult.points, 0);

    expect(store.getCurrentScore(1), 10);
  });

  test('Tracking upgrade refreshes the cooldown to 900 seconds', () async {
    await login();

    final first = await eventService.submitEvent(stopView(4.0));

    now = now.add(const Duration(seconds: 600));

    final upgrade = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(upgrade.status, EventStatus.accepted);
    expect(upgrade.points, 2);

    expect(upgrade.cooldownUntil, now.add(const Duration(seconds: 900)));

    expect(
      upgrade.cooldownUntil!.difference(first.cooldownUntil!),
      const Duration(seconds: 600),
    );
  });

  test('Suppressed events do not extend cooldown duration', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    now = now.add(const Duration(seconds: 300));

    final firstRepeat = await eventService.submitEvent(
      stopView(4.0, stopId: 102),
    );

    expect(firstRepeat.retryAfterSeconds, 600);

    now = now.add(const Duration(seconds: 300));

    final secondRepeat = await eventService.submitEvent(
      stopView(4.0, stopId: 103),
    );

    expect(secondRepeat.retryAfterSeconds, 300);
    expect(store.getCurrentScore(1), 8);
  });

  test('Short stop views do not extend active cooldown', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    now = now.add(const Duration(seconds: 400));

    final shortView = await eventService.submitEvent(stopView(2.9));

    expect(shortView.status, EventStatus.notEligible);
    expect(shortView.points, 0);
    expect(shortView.eventId, isNotNull);
    expect(shortView.cooldownUntil, isNull);

    final repeatedView = await eventService.submitEvent(stopView(4.0));

    expect(repeatedView.status, EventStatus.suppressedCooldown);
    expect(repeatedView.retryAfterSeconds, 500);
  });

  test('Suppresses eligible stop views at 899 seconds', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    now = now.add(const Duration(seconds: 899));

    final result = await eventService.submitEvent(stopView(4.0, stopId: 102));

    expect(result.status, EventStatus.suppressedCooldown);
    expect(result.points, 0);
    expect(result.retryAfterSeconds, 1);
  });

  test('Accepts a fresh contribution at exactly 900 seconds', () async {
    await login();

    await eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    now = now.add(const Duration(seconds: 900));

    final result = await eventService.submitEvent(stopView(3.0, stopId: 103));

    expect(result.status, EventStatus.accepted);
    expect(result.points, 1);

    expect(result.cooldownUntil, now.add(const Duration(seconds: 900)));

    expect(store.getCurrentScore(1), 1);
  });

  test('Late upgrade prevents a new contribution at original expiry', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    now = now.add(const Duration(seconds: 899));

    final upgrade = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(upgrade.points, 2);

    now = now.add(const Duration(seconds: 1));

    final repeated = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(repeated.status, EventStatus.suppressedCooldown);
    expect(repeated.points, 0);
    expect(repeated.retryAfterSeconds, 899);

    expect(store.getCurrentScore(1), 2);

    now = now.add(const Duration(seconds: 899));

    final fresh = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(fresh.status, EventStatus.accepted);
    expect(fresh.points, 3);
    expect(store.getCurrentScore(1), 3);
  });

  test('Concurrent stop views award at most one point', () async {
    await login();

    final results = await Future.wait(
      [100, 101, 102, 103, 104].map(
        (stopId) => eventService.submitEvent(stopView(4.0, stopId: stopId)),
      ),
    );

    final totalPoints = results.fold<int>(
      0,
      (total, result) => total + result.points,
    );

    expect(totalPoints, 1);

    expect(
      results.where((result) => result.status == EventStatus.accepted),
      hasLength(1),
    );

    expect(store.getCurrentScore(1), 8);
  });

  test('Concurrent mixed interactions never exceed three points', () async {
    await login();

    final results = await Future.wait([
      for (final stopId in [100, 101, 102, 103, 104])
        eventService.submitEvent(stopView(4.0, stopId: stopId)),
      for (var i = 0; i < 10; i++)
        eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1)),
    ]);

    final totalPoints = results.fold<int>(
      0,
      (total, result) => total + result.points,
    );

    expect(totalPoints, 3);

    expect(store.getCurrentScore(1), 10);
  });

  test('Concurrent upgrades award only two additional points', () async {
    await login();

    await eventService.submitEvent(stopView(4.0));

    final results = await Future.wait(
      List.generate(
        10,
        (_) =>
            eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1)),
      ),
    );

    final totalPoints = results.fold<int>(
      0,
      (total, result) => total + result.points,
    );

    expect(totalPoints, 2);

    expect(
      results.where((result) => result.status == EventStatus.accepted),
      hasLength(1),
    );

    expect(store.getCurrentScore(1), 10);
  });
}
