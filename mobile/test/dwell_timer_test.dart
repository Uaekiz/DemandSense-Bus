import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/dwell_timer.dart';

void main() {
  late Duration currentTime;
  late DwellTimer timer;

  setUp(() {
    currentTime = Duration.zero;

    timer = DwellTimer(now: () => currentTime);
  });

  void advance(Duration duration) {
    currentTime += duration;
  }

  test('Starts with zero elapsed time', () {
    expect(timer.elapsed, Duration.zero);
    expect(timer.elapsedSeconds, 0);
    expect(timer.isRunning, isFalse);
  });

  test('Measures elapsed viewing duration', () {
    timer.start();

    advance(const Duration(milliseconds: 4200));

    expect(timer.elapsedSeconds, 4.2);
    expect(timer.isRunning, isTrue);
  });

  test('Excludes time spent while paused', () {
    timer.start();

    advance(const Duration(seconds: 4));

    timer.pause();

    advance(const Duration(seconds: 10));

    expect(timer.elapsedSeconds, 4);
    expect(timer.isRunning, isFalse);

    timer.start();

    advance(const Duration(seconds: 3));

    timer.pause();

    expect(timer.elapsedSeconds, 7);
  });

  test('Repeated start does not reset elapsed time', () {
    timer.start();

    advance(const Duration(seconds: 2));

    timer.start();

    advance(const Duration(seconds: 2));

    expect(timer.elapsedSeconds, 4);
  });

  test('Repeated pause does not increase elapsed time', () {
    timer.start();

    advance(const Duration(seconds: 3));

    timer.pause();

    advance(const Duration(seconds: 10));

    timer.pause();

    expect(timer.elapsedSeconds, 3);
  });

  test('Preserves duration below three seconds', () {
    timer.start();

    advance(const Duration(milliseconds: 2900));

    timer.pause();

    expect(timer.elapsedSeconds, 2.9);
  });

  test('Preserves exact three second boundary', () {
    timer.start();

    advance(const Duration(milliseconds: 3000));

    timer.pause();

    expect(timer.elapsedSeconds, 3.0);
  });

  test('Reset clears elapsed time', () {
    timer.start();

    advance(const Duration(seconds: 5));

    timer.reset();

    expect(timer.elapsedSeconds, 0);
    expect(timer.isRunning, isFalse);
  });
}
