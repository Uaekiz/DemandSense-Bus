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

  test('Contribution state starts at zero', () {
    expect(store.getActivePoints(userId: 1, lineId: 1, timestamp: now), 0);
  });

  test('First eligible stop view creates one active point', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    expect(store.getActivePoints(userId: 1, lineId: 1, timestamp: now), 1);
  });

  test('Tracking upgrades contribution from one to three', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    final tracking = InteractionEvent.lineTracking(lineId: 1);

    expect(
      store.getAwardablePoints(userId: 1, event: tracking, timestamp: now),
      2,
    );

    store.acceptEvent(userId: 1, event: tracking, points: 2, timestamp: now);

    expect(store.getActivePoints(userId: 1, lineId: 1, timestamp: now), 3);

    expect(store.getCurrentScore(1), 10);
  });

  test('Rejects points exceeding the allowed contribution', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    expect(
      () => store.acceptEvent(
        userId: 1,
        event: InteractionEvent.lineTracking(lineId: 1),
        points: 3,
        timestamp: now,
      ),
      throwsArgumentError,
    );

    expect(store.getCurrentScore(1), 8);

    expect(store.getActivePoints(userId: 1, lineId: 1, timestamp: now), 1);
  });

  test('Maintains independent contribution caps for different users', () {
    final tracking = InteractionEvent.lineTracking(lineId: 1);

    for (final userId in [1, 2]) {
      store.acceptEvent(
        userId: userId,
        event: tracking,
        points: 3,
        timestamp: now,
      );
    }

    expect(store.getCurrentScore(1), 13);

    for (final userId in [1, 2]) {
      expect(
        store.getActivePoints(userId: userId, lineId: 1, timestamp: now),
        3,
      );
    }
  });

  test('Maintains independent contribution caps for different lines', () {
    store.acceptEvent(
      userId: 1,
      event: InteractionEvent.lineTracking(lineId: 1),
      points: 3,
      timestamp: now,
    );

    final otherLine = InteractionEvent.lineTracking(lineId: 2);

    expect(
      store.getAwardablePoints(userId: 1, event: otherLine, timestamp: now),
      3,
    );

    store.acceptEvent(userId: 1, event: otherLine, points: 3, timestamp: now);

    expect(store.getCurrentScore(1), 10);
    expect(store.getCurrentScore(2), 3);
  });

  test('Rolling score expires independently from contribution state', () {
    store.acceptEvent(userId: 1, event: event, points: 1, timestamp: now);

    now = now.add(const Duration(seconds: 600));

    store.acceptEvent(
      userId: 1,
      event: InteractionEvent.lineTracking(lineId: 1),
      points: 2,
      timestamp: now,
    );

    now = now.add(const Duration(seconds: 300));

    expect(store.getCurrentScore(1), 2);

    expect(store.getActivePoints(userId: 1, lineId: 1, timestamp: now), 3);
  });
}
