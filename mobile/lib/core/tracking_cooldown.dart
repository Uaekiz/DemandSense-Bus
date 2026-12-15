import '../models/event_response.dart';

class TrackingCooldown {
  TrackingCooldown._();

  static DateTime? resolveUntil(EventResponse response) {
    if (response.isAccepted) {
      return response.cooldownUntil?.toUtc();
    }

    if (response.isSuppressed) {
      final retryAfter = response.retryAfterSeconds;

      if (retryAfter != null && retryAfter > 0) {
        return response.serverTimestamp.toUtc().add(
          Duration(seconds: retryAfter),
        );
      }
    }

    return null;
  }

  static bool isActive({required DateTime? until, required DateTime now}) {
    return until != null && until.isAfter(now);
  }

  static Duration remaining({required DateTime? until, required DateTime now}) {
    if (until == null) {
      return Duration.zero;
    }

    final difference = until.difference(now);

    return difference.isNegative ? Duration.zero : difference;
  }
}
