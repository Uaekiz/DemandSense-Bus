class DwellTimer {
  final Duration Function() _now;

  Duration _accumulated = Duration.zero;
  Duration? _startedAt;

  DwellTimer({Duration Function()? now})
    : _now = now ?? _createMonotonicClock();

  static Duration Function() _createMonotonicClock() {
    final stopwatch = Stopwatch()..start();

    return () => stopwatch.elapsed;
  }

  bool get isRunning => _startedAt != null;

  Duration get elapsed {
    final startedAt = _startedAt;

    if (startedAt == null) {
      return _accumulated;
    }

    return _accumulated + (_now() - startedAt);
  }

  double get elapsedSeconds {
    return elapsed.inMicroseconds / Duration.microsecondsPerSecond;
  }

  void start() {
    if (isRunning) return;

    _startedAt = _now();
  }

  void pause() {
    final startedAt = _startedAt;

    if (startedAt == null) return;

    _accumulated += _now() - startedAt;
    _startedAt = null;
  }

  void reset() {
    _accumulated = Duration.zero;
    _startedAt = null;
  }
}
