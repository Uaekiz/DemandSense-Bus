import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_demand_store.dart';
import 'package:demandsense_bus/services/mock_demand_service.dart';
import 'package:demandsense_bus/services/mock_event_service.dart';

void main() {
  late DateTime now;
  late MockAuthService authService;

  setUp(() {
    now = DateTime.utc(2026, 11, 29, 12);

    authService = MockAuthService();
  });

  Future<void> login() async {
    await authService.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  }

  MockDemandStore createStore({
    int initialScore = 7,
    double? baselineScore = 10.0,
  }) {
    return MockDemandStore(
      clock: () => now,
      initialScore: initialScore,
      baselineScore: baselineScore,
    );
  }

  test('Includes points just before window expiration', () {
    final store = createStore();

    now = now.add(const Duration(seconds: 899, milliseconds: 999));

    expect(store.getCurrentScore(1), 7);
  });

  test('Excludes points at exactly 900 seconds', () {
    final store = createStore();

    now = now.add(const Duration(seconds: 900));

    expect(store.getCurrentScore(1), 0);
  });

  test('Rejects negative initial score', () {
    expect(() => createStore(initialScore: -1), throwsArgumentError);
  });

  test('Rejects negative baseline score', () {
    expect(() => createStore(baselineScore: -1), throwsArgumentError);
  });

  test('Rejects non-finite baseline scores', () {
    expect(
      () => createStore(baselineScore: double.infinity),
      throwsArgumentError,
    );

    expect(() => createStore(baselineScore: double.nan), throwsArgumentError);
  });

  test('Returns insufficient data for missing baseline', () async {
    await login();

    final service = MockDemandService(
      authService: authService,
      store: createStore(baselineScore: null),
    );

    final result = await service.getDemand(1);

    expect(result.category, DemandCategory.insufficientData);

    expect(result.currentScore, 7);
    expect(result.baselineScore, isNull);
    expect(result.ratio, isNull);
  });

  test('Returns insufficient data for zero baseline', () async {
    await login();

    final service = MockDemandService(
      authService: authService,
      store: createStore(baselineScore: 0),
    );

    final result = await service.getDemand(1);

    expect(result.category, DemandCategory.insufficientData);

    expect(result.baselineScore, 0);
    expect(result.ratio, isNull);
  });

  test('Uses configurable baseline score', () async {
    await login();

    final service = MockDemandService(
      authService: authService,
      store: createStore(initialScore: 20, baselineScore: 20),
    );

    final result = await service.getDemand(1);

    expect(result.ratio, 1.0);

    expect(result.category, DemandCategory.normal);
  });

  test('Cooldown and demand expiration remain consistent', () async {
    await login();

    final store = createStore(initialScore: 0);

    final service = MockEventService(authService: authService, store: store);

    final event = InteractionEvent.stopView(
      lineId: 1,
      stopId: 101,
      dwellSeconds: 4.2,
    );

    final first = await service.submitEvent(event);

    expect(first.status, EventStatus.accepted);
    expect(store.getCurrentScore(1), 1);

    now = now.add(const Duration(seconds: 899));

    final suppressed = await service.submitEvent(event);

    expect(suppressed.status, EventStatus.suppressedCooldown);

    expect(suppressed.retryAfterSeconds, 1);

    expect(store.getCurrentScore(1), 1);

    now = now.add(const Duration(seconds: 1));

    expect(store.getCurrentScore(1), 0);

    final second = await service.submitEvent(event);

    expect(second.status, EventStatus.accepted);

    expect(store.getCurrentScore(1), 1);
  });

  test('Concurrent tracking requests only score once', () async {
    await login();

    final store = createStore();

    final service = MockEventService(authService: authService, store: store);

    final event = InteractionEvent.lineTracking(lineId: 1);

    final responses = await Future.wait([
      service.submitEvent(event),
      service.submitEvent(event),
    ]);

    expect(
      responses
          .where((response) => response.status == EventStatus.accepted)
          .length,
      1,
    );

    expect(
      responses
          .where(
            (response) => response.status == EventStatus.suppressedCooldown,
          )
          .length,
      1,
    );

    expect(store.getCurrentScore(1), 10);
  });
}
