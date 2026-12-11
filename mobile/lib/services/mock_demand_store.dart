import '../models/interaction_event.dart';

class MockDemandStore {
  static const Duration demandWindow = Duration(minutes: 15);

  static const Duration cooldownDuration = Duration(seconds: 900);

  final double? baselineScore;

  final DateTime Function() _clock;

  final List<_ScoredEvent> _events = [];

  final Map<String, _LineContribution> _contributions = {};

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

  String _cooldownKey({required int userId, required int lineId}) {
    return 'cooldown:$userId:LINE:$lineId';
  }

  _LineContribution? _getActiveContribution({
    required int userId,
    required int lineId,
    required DateTime timestamp,
  }) {
    final key = _cooldownKey(userId: userId, lineId: lineId);

    final contribution = _contributions[key];

    if (contribution == null) {
      return null;
    }

    if (!timestamp.isBefore(contribution.cooldownUntil)) {
      _contributions.remove(key);

      return null;
    }

    return contribution;
  }

  int getActivePoints({
    required int userId,
    required int lineId,
    required DateTime timestamp,
  }) {
    return _getActiveContribution(
          userId: userId,
          lineId: lineId,
          timestamp: timestamp,
        )?.points ??
        0;
  }

  DateTime? getCooldownUntil({
    required int userId,
    required InteractionEvent event,
    required DateTime timestamp,
  }) {
    return _getActiveContribution(
      userId: userId,
      lineId: event.lineId,
      timestamp: timestamp,
    )?.cooldownUntil;
  }

  int getAwardablePoints({
    required int userId,
    required InteractionEvent event,
    required DateTime timestamp,
  }) {
    final activePoints = getActivePoints(
      userId: userId,
      lineId: event.lineId,
      timestamp: timestamp,
    );

    switch (event.eventType) {
      case EventType.stopView:
        if (event.dwellSeconds! < 3.0) {
          return 0;
        }

        return activePoints == 0 ? 1 : 0;

      case EventType.lineTracking:
        return 3 - activePoints;
    }
  }

  DateTime acceptEvent({
    required int userId,
    required InteractionEvent event,
    required int points,
    required DateTime timestamp,
  }) {
    final expectedPoints = getAwardablePoints(
      userId: userId,
      event: event,
      timestamp: timestamp,
    );

    if (points <= 0 || points != expectedPoints) {
      throw ArgumentError.value(
        points,
        'points',
        'Invalid contribution for the active line state.',
      );
    }

    final activePoints = getActivePoints(
      userId: userId,
      lineId: event.lineId,
      timestamp: timestamp,
    );

    final cooldownUntil = timestamp.add(cooldownDuration);

    final key = _cooldownKey(userId: userId, lineId: event.lineId);

    _contributions.removeWhere(
      (_, contribution) => !timestamp.isBefore(contribution.cooldownUntil),
    );

    _contributions[key] = _LineContribution(
      points: activePoints + points,
      cooldownUntil: cooldownUntil,
    );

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

class _LineContribution {
  final int points;
  final DateTime cooldownUntil;

  const _LineContribution({required this.points, required this.cooldownUntil});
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
