import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/observed_future.dart';

void main() {
  test('Preserves successful future result', () async {
    final future = Future<int>.value(42);

    final observed = observedFuture(future);

    expect(identical(observed, future), isTrue);
    expect(await observed, 42);
  });

  test('Preserves original exception', () async {
    const error = ApiException(
      code: 'NOT_FOUND',
      message: 'Resource not found.',
      statusCode: 404,
    );

    final future = observedFuture(Future<int>.error(error));

    await expectLater(future, throwsA(same(error)));
  });

  test('Handles failure before consumer subscribes', () async {
    final completer = Completer<int>();

    final future = observedFuture(completer.future);

    final error = StateError('Request failed.');

    completer.completeError(error);

    await Future<void>.delayed(Duration.zero);

    await expectLater(future, throwsA(same(error)));
  });

  test('Handles failure even without a consumer', () async {
    final completer = Completer<int>();

    observedFuture(completer.future);

    completer.completeError(StateError('Screen already closed.'));

    await Future<void>.delayed(Duration.zero);
  });

  test('Preserves original stack trace', () async {
    final completer = Completer<int>();

    final error = StateError('Request failed.');

    final stackTrace = StackTrace.current;

    final future = observedFuture(completer.future);

    completer.completeError(error, stackTrace);

    try {
      await future;

      fail('Expected the original exception.');
    } catch (caughtError, caughtStackTrace) {
      expect(caughtError, same(error));

      expect(caughtStackTrace.toString(), stackTrace.toString());
    }
  });
}
