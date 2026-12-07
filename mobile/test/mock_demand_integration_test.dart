import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_demand_service.dart';
import 'package:demandsense_bus/services/mock_event_service.dart';
import 'package:demandsense_bus/services/mock_demand_store.dart';

void main() {
  late DateTime now;
  late MockAuthService authService;

  setUp(() async {
    now = DateTime.utc(2026, 11, 29, 12);

    authService = MockAuthService();

    await authService.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  });

  MockDemandStore createStore(int score) {
    return MockDemandStore(clock: () => now, initialScore: score);
  }

  MockDemandService createDemandService(MockDemandStore store) {
    return MockDemandService(authService: authService, store: store);
  }

  MockEventService createEventService(MockDemandStore store) {
    return MockEventService(authService: authService, store: store);
  }

  test('Categorizes ratio below 0.8 as quieter', () async {
    final service = createDemandService(createStore(7));

    final result = await service.getDemand(1);

    expect(result.ratio, 0.7);
    expect(result.category, DemandCategory.quieter);
  });

  test('Categorizes ratio 0.8 as normal', () async {
    final service = createDemandService(createStore(8));

    final result = await service.getDemand(1);

    expect(result.ratio, 0.8);
    expect(result.category, DemandCategory.normal);
  });

  test('Categorizes ratio 1.2 as normal', () async {
    final service = createDemandService(createStore(12));

    final result = await service.getDemand(1);

    expect(result.ratio, 1.2);
    expect(result.category, DemandCategory.normal);
  });

  test('Categorizes ratio above 1.2 as busier', () async {
    final service = createDemandService(createStore(13));

    final result = await service.getDemand(1);

    expect(result.ratio, 1.3);
    expect(result.category, DemandCategory.busier);
  });

  test('Accepted stop view updates demand category', () async {
    final store = createStore(7);

    final demandService = createDemandService(store);

    final eventService = createEventService(store);

    final before = await demandService.getDemand(1);

    expect(before.category, DemandCategory.quieter);

    await eventService.submitEvent(
      InteractionEvent.stopView(lineId: 1, stopId: 101, dwellSeconds: 4.2),
    );

    final after = await demandService.getDemand(1);

    expect(after.currentScore, 8);
    expect(after.ratio, 0.8);
    expect(after.category, DemandCategory.normal);
  });

  test('Line tracking updates demand to busier', () async {
    final store = createStore(10);

    final demandService = createDemandService(store);

    final eventService = createEventService(store);

    await eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    final result = await demandService.getDemand(1);

    expect(result.currentScore, 13);
    expect(result.ratio, 1.3);
    expect(result.category, DemandCategory.busier);
  });

  test('Suppressed events do not increase demand', () async {
    final store = createStore(7);

    final demandService = createDemandService(store);

    final eventService = createEventService(store);

    final event = InteractionEvent.lineTracking(lineId: 1);

    await eventService.submitEvent(event);
    await eventService.submitEvent(event);

    final result = await demandService.getDemand(1);

    expect(result.currentScore, 10);
    expect(result.category, DemandCategory.normal);
  });

  test('Ineligible events do not increase demand', () async {
    final store = createStore(7);

    final demandService = createDemandService(store);

    final eventService = createEventService(store);

    await eventService.submitEvent(
      InteractionEvent.stopView(lineId: 1, stopId: 101, dwellSeconds: 2.9),
    );

    final result = await demandService.getDemand(1);

    expect(result.currentScore, 7);
    expect(result.category, DemandCategory.quieter);
  });

  test('Demand decreases after window expires', () async {
    final store = createStore(13);

    final demandService = createDemandService(store);

    final before = await demandService.getDemand(1);

    expect(before.category, DemandCategory.busier);

    now = now.add(const Duration(minutes: 15, seconds: 1));

    final after = await demandService.getDemand(1);

    expect(after.currentScore, 0);
    expect(after.ratio, 0.0);
    expect(after.category, DemandCategory.quieter);
  });

  test('Browsing all pilot stops adds only one demand point', () async {
    final store = createStore(7);

    final demandService = createDemandService(store);
    final eventService = createEventService(store);

    for (final stopId in [100, 101, 102, 103, 104]) {
      await eventService.submitEvent(
        InteractionEvent.stopView(lineId: 1, stopId: stopId, dwellSeconds: 4.0),
      );
    }

    final result = await demandService.getDemand(1);

    expect(result.currentScore, 8);
    expect(result.ratio, 0.8);
    expect(result.category, DemandCategory.normal);
  });

  test('Tracking adds only the remaining contribution delta', () async {
    final store = createStore(10);

    final demandService = createDemandService(store);
    final eventService = createEventService(store);

    await eventService.submitEvent(
      InteractionEvent.stopView(lineId: 1, stopId: 101, dwellSeconds: 4.0),
    );

    final afterStop = await demandService.getDemand(1);

    expect(afterStop.currentScore, 11);
    expect(afterStop.category, DemandCategory.normal);

    final tracking = await eventService.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    final afterTracking = await demandService.getDemand(1);

    expect(tracking.points, 2);
    expect(afterTracking.currentScore, 13);
    expect(afterTracking.ratio, 1.3);
    expect(afterTracking.category, DemandCategory.busier);
  });

  test('Repeated mixed interactions cannot inflate demand after cap', () async {
    final store = createStore(7);

    final demandService = createDemandService(store);
    final eventService = createEventService(store);

    await eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    for (final stopId in [100, 101, 102, 103, 104]) {
      await eventService.submitEvent(
        InteractionEvent.stopView(lineId: 1, stopId: stopId, dwellSeconds: 5.0),
      );
    }

    await eventService.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    final result = await demandService.getDemand(1);

    expect(result.currentScore, 10);
    expect(result.ratio, 1.0);
    expect(result.category, DemandCategory.normal);
  });
}
