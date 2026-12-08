import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';

import '../models/event_response.dart';
import '../models/interaction_event.dart';

import 'event_service.dart';
import 'real_auth_service.dart';

class RealEventService implements EventService {
  final ApiClient _apiClient;
  final RealAuthService _authService;

  RealEventService({required this._apiClient, required this._authService});

  ApiException _invalidResponse() {
    return const ApiException(
      code: 'INVALID_RESPONSE',
      message: 'Invalid interaction event response.',
    );
  }

  @override
  Future<EventResponse> submitEvent(InteractionEvent event) {
    return _authService.withAccessToken((token) async {
      final json = await _apiClient.post(
        ApiConfig.events,
        body: event.toJson(),
        accessToken: token,
      );

      final EventResponse response;

      try {
        response = EventResponse.fromJson(json);
      } on TypeError {
        throw _invalidResponse();
      } on FormatException {
        throw _invalidResponse();
      }

      _validateResponse(event, response);

      return response;
    });
  }

  void _validateResponse(InteractionEvent event, EventResponse response) {
    switch (response.status) {
      case EventStatus.accepted:
        final validPoints = event.eventType == EventType.stopView
            ? response.points == 1
            : response.points == 2 || response.points == 3;

        if (response.eventId == null ||
            response.eventId! <= 0 ||
            !validPoints ||
            response.cooldownUntil == null ||
            !response.cooldownUntil!.isAfter(response.serverTimestamp) ||
            response.retryAfterSeconds != null) {
          throw _invalidResponse();
        }

      case EventStatus.notEligible:
        if (event.eventType != EventType.stopView ||
            response.eventId == null ||
            response.eventId! <= 0 ||
            response.points != 0 ||
            response.cooldownUntil != null ||
            response.retryAfterSeconds != null) {
          throw _invalidResponse();
        }

      case EventStatus.suppressedCooldown:
        if (response.eventId != null ||
            response.points != 0 ||
            response.cooldownUntil != null ||
            response.retryAfterSeconds == null ||
            response.retryAfterSeconds! <= 0) {
          throw _invalidResponse();
        }

      case EventStatus.unknown:
        throw _invalidResponse();
    }
  }
}
