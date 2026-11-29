import '../core/network/api_exception.dart';

import '../models/event_response.dart';
import '../models/interaction_event.dart';

import 'auth_service.dart';
import 'event_service.dart';
import 'mock_demand_store.dart';

class MockEventService implements EventService {
  final AuthService authService;
  final MockDemandStore store;

  MockEventService({required this.authService, required this.store});

  @override
  Future<EventResponse> submitEvent(InteractionEvent event) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));

    final user = await authService.getCurrentUser();

    _validateEvent(event);

    final now = store.now;

    if (event.eventType == EventType.stopView && event.dwellSeconds! < 3.0) {
      return EventResponse(
        eventId: null,
        status: EventStatus.notEligible,
        points: 0,
        serverTimestamp: now,
      );
    }

    final existingCooldown = store.getCooldownUntil(
      userId: user.id,
      event: event,
      timestamp: now,
    );

    if (existingCooldown != null) {
      final remaining = existingCooldown.difference(now);

      final retryAfterSeconds =
          (remaining.inMicroseconds / Duration.microsecondsPerSecond).ceil();

      return EventResponse(
        eventId: null,
        status: EventStatus.suppressedCooldown,
        points: 0,
        serverTimestamp: now,
        cooldownUntil: existingCooldown,
        retryAfterSeconds: retryAfterSeconds,
      );
    }

    final points = event.eventType == EventType.stopView ? 1 : 3;

    final cooldownUntil = store.acceptEvent(
      userId: user.id,
      event: event,
      points: points,
      timestamp: now,
    );

    return EventResponse(
      eventId: store.nextEventId(),
      status: EventStatus.accepted,
      points: points,
      serverTimestamp: now,
      cooldownUntil: cooldownUntil,
      retryAfterSeconds: 900,
    );
  }

  void _validateEvent(InteractionEvent event) {
    if (event.lineId != 1) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Bus line not found.',
        statusCode: 404,
      );
    }

    if (event.eventType == EventType.stopView) {
      const validStopIds = [100, 101, 102];

      if (!validStopIds.contains(event.stopId)) {
        throw const ApiException(
          code: 'NOT_FOUND',
          message: 'Bus stop not found.',
          statusCode: 404,
        );
      }

      final dwellSeconds = event.dwellSeconds;

      if (dwellSeconds == null || !dwellSeconds.isFinite || dwellSeconds < 0) {
        throw const ApiException(
          code: 'INVALID_EVENT',
          message: 'Invalid viewing duration.',
          statusCode: 400,
        );
      }
    }
  }
}
