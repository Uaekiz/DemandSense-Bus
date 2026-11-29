enum EventType {
  stopView('STOP_VIEW'),
  lineTracking('LINE_TRACKING');

  final String apiValue;

  const EventType(this.apiValue);
}

class InteractionEvent {
  final EventType eventType;
  final int lineId;
  final int? stopId;
  final double? dwellSeconds;

  const InteractionEvent._({
    required this.eventType,
    required this.lineId,
    this.stopId,
    this.dwellSeconds,
  });

  factory InteractionEvent.stopView({
    required int lineId,
    required int stopId,
    required double dwellSeconds,
  }) {
    if (!dwellSeconds.isFinite || dwellSeconds < 0) {
      throw ArgumentError.value(
        dwellSeconds,
        'dwellSeconds',
        'Must be finite and non-negative.',
      );
    }

    return InteractionEvent._(
      eventType: EventType.stopView,
      lineId: lineId,
      stopId: stopId,
      dwellSeconds: dwellSeconds,
    );
  }

  factory InteractionEvent.lineTracking({required int lineId}) {
    return InteractionEvent._(
      eventType: EventType.lineTracking,
      lineId: lineId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'event_type': eventType.apiValue,
      'line_id': lineId,
      if (stopId != null) 'stop_id': stopId,
      if (dwellSeconds != null) 'dwell_seconds': dwellSeconds,
    };
  }
}
