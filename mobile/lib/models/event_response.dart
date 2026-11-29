enum EventStatus {
  accepted,
  notEligible,
  suppressedCooldown,
  unknown;

  static EventStatus fromApi(String value) {
    switch (value) {
      case 'ACCEPTED':
        return EventStatus.accepted;
      case 'NOT_ELIGIBLE':
        return EventStatus.notEligible;
      case 'SUPPRESSED_COOLDOWN':
        return EventStatus.suppressedCooldown;
      default:
        return EventStatus.unknown;
    }
  }
}

class EventResponse {
  final int? eventId;
  final EventStatus status;
  final int points;
  final DateTime serverTimestamp;
  final DateTime? cooldownUntil;
  final int? retryAfterSeconds;

  const EventResponse({
    required this.eventId,
    required this.status,
    required this.points,
    required this.serverTimestamp,
    this.cooldownUntil,
    this.retryAfterSeconds,
  });

  factory EventResponse.fromJson(Map<String, dynamic> json) {
    return EventResponse(
      eventId: json['event_id'] as int?,
      status: EventStatus.fromApi(json['status'] as String),
      points: json['points'] as int,
      serverTimestamp: DateTime.parse(json['server_timestamp'] as String),
      cooldownUntil: json['cooldown_until'] == null
          ? null
          : DateTime.parse(json['cooldown_until'] as String),
      retryAfterSeconds: json['retry_after_seconds'] as int?,
    );
  }

  bool get isAccepted => status == EventStatus.accepted;

  bool get isSuppressed => status == EventStatus.suppressedCooldown;
}
