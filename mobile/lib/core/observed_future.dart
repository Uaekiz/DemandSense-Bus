import 'dart:async';

Future<T> observedFuture<T>(Future<T> future) {
  unawaited(
    future.then<void>(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {},
    ),
  );

  return future;
}
