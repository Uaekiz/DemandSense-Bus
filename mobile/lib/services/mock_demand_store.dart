import '../models/interaction_event.dart';

class MockDemandStore {
  static const Duration demandWindow = Duration(minutes: 15);

  static const Duration cooldownDuration = Duration(seconds: 900);

  final double? baselineScore;

  final DateTime Function() _clock;

  final List<_ScoredEvent> _events = [];

  final Map<String, DateTime> _cooldowns = {};

  int _nextEventId = 1;

  MockDemandStore({
    DateTime Function()? clock,
    int initialScore = 13,
    this.baselineScore = 10.0,
  }) : _clock = clock ?? DateTime.now {
    if (initialScore < 0) {
      throw ArgumentError.value(initialScore, 'initialScore');
    }

    final baseline = baselineScore;

    if (baseline != null && (!baseline.isFinite || baseline < 0)) {
      throw ArgumentError.value(baseline, 'baselineScore');
    }

    if (initialScore > 0) {
      _events.add(
        _ScoredEvent(lineId: 1, points: initialScore, timestamp: now),
      );
    }
  }

  DateTime get now => _clock().toUtc();

  int nextEventId() {
    return _nextEventId++;
  }

  String _cooldownKey({required int userId, required InteractionEvent event}) {
    return [
      userId,
      event.eventType.apiValue,
      event.lineId,
      event.stopId ?? '-',
    ].join(':');
  }

  DateTime? getCooldownUntil({
    required int userId,
    required InteractionEvent event,
    required DateTime timestamp,
  }) {
    final key = _cooldownKey(userId: userId, event: event);

    final cooldownUntil = _cooldowns[key];

    if (cooldownUntil == null) {
      return null;
    }

    if (!timestamp.isBefore(cooldownUntil)) {
      _cooldowns.remove(key);
      return null;
    }

    return cooldownUntil;
  }

  DateTime acceptEvent({
    required int userId,
    required InteractionEvent event,
    required int points,
    required DateTime timestamp,
  }) {
    final cooldownUntil = timestamp.add(cooldownDuration);

    final key = _cooldownKey(userId: userId, event: event);

    _cooldowns.removeWhere((_, until) => !timestamp.isBefore(until));

    _cooldowns[key] = cooldownUntil;

    _events.add(
      _ScoredEvent(lineId: event.lineId, points: points, timestamp: timestamp),
    );

    return cooldownUntil;
  }

  int getCurrentScore(int lineId, {DateTime? at}) {
    final timestamp = at ?? now;

    final windowStart = timestamp.subtract(demandWindow);

    _events.removeWhere((event) => !event.timestamp.isAfter(windowStart));

    var score = 0;

    for (final event in _events) {
      if (event.lineId == lineId &&
          event.timestamp.isAfter(windowStart) &&
          !event.timestamp.isAfter(timestamp)) {
        score += event.points;
      }
    }

    return score;
  }
}

class _ScoredEvent {
  final int lineId;
  final int points;
  final DateTime timestamp;

  const _ScoredEvent({
    required this.lineId,
    required this.points,
    required this.timestamp,
  });
}
