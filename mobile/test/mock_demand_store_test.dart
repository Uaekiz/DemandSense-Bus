import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/models/interaction_event.dart';
import 'package:demandsense_bus/services/mock_demand_store.dart';

void main() {
  late DateTime now;
  late MockDemandStore store;

  setUp(() {
    now = DateTime.utc(2026, 11, 29, 12);

    store = MockDemandStore(clock: () => now, initialScore: 7);
  });

  final event = InteractionEvent.stopView(
    lineId: 1,
    stopId: 101,
    dwellSeconds: 4.2,
  );

  test('Returns initial demand score', () {
    expect(store.getCurrentScore(1), 7);
  });

  test('Adds accepted event points', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    expect(store.getCurrentScore(1), 8);
  });

  test('Creates sequential event IDs', () {
    expect(store.nextEventId(), 1);
    expect(store.nextEventId(), 2);
    expect(store.nextEventId(), 3);
  });

  test('Creates a fifteen minute cooldown', () {
    final until = store.acceptEvent(
      userId: 1,
      event: event,
      points: 1,
      timestamp: now,
    );

    expect(until.difference(now), const Duration(minutes: 15));

    expect(
      store.getCooldownUntil(userId: 1, event: event, timestamp: now),
      until,
    );
  });

  test('Expires cooldown at exactly 900 seconds', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    now = now.add(const Duration(seconds: 900));

    expect(
      store.getCooldownUntil(userId: 1, event: event, timestamp: now),
      isNull,
    );
  });

  test('Separates cooldowns by user', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    expect(
      store.getCooldownUntil(userId: 2, event: event, timestamp: now),
      isNull,
    );
  });

  test('Excludes points older than demand window', () {
    now = now.add(const Duration(minutes: 15, seconds: 1));

    expect(store.getCurrentScore(1), 0);
  });

  test('Separates demand scores by line', () {
    expect(store.getCurrentScore(999), 0);
  });
}
