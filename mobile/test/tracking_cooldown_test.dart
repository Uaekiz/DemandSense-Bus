import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/tracking_cooldown.dart';
import 'package:demandsense_bus/models/event_response.dart';

void main() {
  final now = DateTime.utc(2026, 12, 15, 9);

  group('TrackingCooldown', () {
    test('accepted tracking uses server cooldown deadline', () {
      final until = now.add(const Duration(minutes: 15));

      final response = EventResponse(
        eventId: 1,
        status: EventStatus.accepted,
        points: 3,
        serverTimestamp: now,
        cooldownUntil: until,
      );

      expect(TrackingCooldown.resolveUntil(response), until);
    });

    test('accepted upgrade uses the refreshed deadline', () {
      final until = now.add(const Duration(minutes: 15));

      final response = EventResponse(
        eventId: 2,
        status: EventStatus.accepted,
        points: 2,
        serverTimestamp: now,
        cooldownUntil: until,
      );

      expect(TrackingCooldown.resolveUntil(response), until);
    });

    test('suppressed tracking uses server retry duration', () {
      final response = EventResponse(
        eventId: null,
        status: EventStatus.suppressedCooldown,
        points: 0,
        serverTimestamp: now,
        retryAfterSeconds: 120,
      );

      expect(
        TrackingCooldown.resolveUntil(response),
        now.add(const Duration(seconds: 120)),
      );
    });

    test('suppressed tracking without retry duration is ignored', () {
      final response = EventResponse(
        eventId: null,
        status: EventStatus.suppressedCooldown,
        points: 0,
        serverTimestamp: now,
      );

      expect(TrackingCooldown.resolveUntil(response), isNull);
    });

    test('not eligible response does not activate cooldown', () {
      final response = EventResponse(
        eventId: 3,
        status: EventStatus.notEligible,
        points: 0,
        serverTimestamp: now,
      );

      expect(TrackingCooldown.resolveUntil(response), isNull);
    });

    test('unknown response does not activate cooldown', () {
      final response = EventResponse(
        eventId: null,
        status: EventStatus.unknown,
        points: 0,
        serverTimestamp: now,
      );

      expect(TrackingCooldown.resolveUntil(response), isNull);
    });

    test('cooldown is active before its deadline', () {
      expect(
        TrackingCooldown.isActive(
          until: now.add(const Duration(seconds: 1)),
          now: now,
        ),
        isTrue,
      );
    });

    test('cooldown expires exactly at its deadline', () {
      expect(TrackingCooldown.isActive(until: now, now: now), isFalse);
    });

    test('expired cooldown is inactive', () {
      expect(
        TrackingCooldown.isActive(
          until: now.subtract(const Duration(seconds: 1)),
          now: now,
        ),
        isFalse,
      );
    });

    test('missing cooldown is inactive', () {
      expect(TrackingCooldown.isActive(until: null, now: now), isFalse);
    });

    test('remaining returns the correct duration', () {
      expect(
        TrackingCooldown.remaining(
          until: now.add(const Duration(minutes: 5)),
          now: now,
        ),
        const Duration(minutes: 5),
      );
    });

    test('expired cooldown has zero remaining duration', () {
      expect(
        TrackingCooldown.remaining(
          until: now.subtract(const Duration(minutes: 1)),
          now: now,
        ),
        Duration.zero,
      );
    });

    test('missing cooldown has zero remaining duration', () {
      expect(TrackingCooldown.remaining(until: null, now: now), Duration.zero);
    });
  });
}
