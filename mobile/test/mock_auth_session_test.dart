import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';

void main() {
  late DateTime now;

  late MockAuthService authService;

  setUp(() {
    now = DateTime.utc(2026, 11, 29, 12);

    authService = MockAuthService(clock: () => now, loginDelay: () async {});
  });

  Future<void> login() async {
    await authService.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  }

  Matcher throwsApiError(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  test('Session remains valid just before expiration', () async {
    await login();

    now = now.add(const Duration(minutes: 59, seconds: 59, milliseconds: 999));

    final user = await authService.getCurrentUser();

    expect(user.id, 1);
    expect(user.role, 'user');
  });

  test('Session expires at exactly one hour', () async {
    await login();

    now = now.add(const Duration(hours: 1));

    await expectLater(
      authService.getCurrentUser(),
      throwsApiError('TOKEN_EXPIRED'),
    );
  });

  test('Expired session is cleared', () async {
    await login();

    now = now.add(const Duration(hours: 1));

    await expectLater(
      authService.getCurrentUser(),
      throwsApiError('TOKEN_EXPIRED'),
    );

    await expectLater(
      authService.getCurrentUser(),
      throwsApiError('TOKEN_MISSING'),
    );
  });

  test('User can log in again after expiration', () async {
    await login();

    now = now.add(const Duration(hours: 1));

    await expectLater(
      authService.getCurrentUser(),
      throwsApiError('TOKEN_EXPIRED'),
    );

    await login();

    final user = await authService.getCurrentUser();

    expect(user.id, 1);
  });

  test('Failed new login does not preserve previous session', () async {
    await login();

    await expectLater(
      authService.login(
        email: MockAuthService.demoEmail,
        password: 'wrong-password',
      ),
      throwsApiError('INVALID_CREDENTIALS'),
    );

    await expectLater(
      authService.getCurrentUser(),
      throwsApiError('TOKEN_MISSING'),
    );
  });

  test('Logout invalidates a pending login request', () async {
    final gate = Completer<void>();

    final service = MockAuthService(
      clock: () => now,
      loginDelay: () => gate.future,
    );

    final pendingLogin = service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    final cancelledExpectation = expectLater(
      pendingLogin,
      throwsApiError('REQUEST_CANCELLED'),
    );

    await service.logout();

    gate.complete();

    await cancelledExpectation;

    await expectLater(
      service.getCurrentUser(),
      throwsApiError('TOKEN_MISSING'),
    );
  });

  test('Only latest concurrent login remains valid', () async {
    final gates = <Completer<void>>[];

    final service = MockAuthService(
      clock: () => now,
      loginDelay: () {
        final gate = Completer<void>();

        gates.add(gate);

        return gate.future;
      },
    );

    final firstLogin = service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    final firstExpectation = expectLater(
      firstLogin,
      throwsApiError('REQUEST_CANCELLED'),
    );

    final secondLogin = service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    expect(gates.length, 2);

    gates[1].complete();

    final response = await secondLogin;

    expect(response.user.id, 1);

    gates[0].complete();

    await firstExpectation;

    final user = await service.getCurrentUser();

    expect(user.id, 1);
  });

  test('Stale login cannot override latest failed login', () async {
    final gates = <Completer<void>>[];

    final service = MockAuthService(
      clock: () => now,
      loginDelay: () {
        final gate = Completer<void>();

        gates.add(gate);

        return gate.future;
      },
    );

    final firstLogin = service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    final firstExpectation = expectLater(
      firstLogin,
      throwsApiError('REQUEST_CANCELLED'),
    );

    final secondLogin = service.login(
      email: MockAuthService.demoEmail,
      password: 'wrong-password',
    );

    final secondExpectation = expectLater(
      secondLogin,
      throwsApiError('INVALID_CREDENTIALS'),
    );

    expect(gates.length, 2);

    gates[1].complete();

    await secondExpectation;

    gates[0].complete();

    await firstExpectation;

    await expectLater(
      service.getCurrentUser(),
      throwsApiError('TOKEN_MISSING'),
    );
  });

  test('Logout can be called repeatedly', () async {
    await login();

    await authService.logout();
    await authService.logout();

    await expectLater(
      authService.getCurrentUser(),
      throwsApiError('TOKEN_MISSING'),
    );
  });

  test('Cancelled request has a readable user message', () {
    const error = ApiException(
      code: 'REQUEST_CANCELLED',
      message: 'Request cancelled.',
    );

    expect(error.userMessage, 'İşlem iptal edildi.');

    expect(error.isAuthenticationError, isFalse);
  });
}
