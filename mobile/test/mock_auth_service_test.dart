import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';

void main() {
  late MockAuthService service;

  setUp(() {
    service = MockAuthService();
  });

  test('Logs in with valid demo credentials', () async {
    final response = await service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    expect(response.user.id, 1);
    expect(response.user.role, 'user');
    expect(response.accessToken, 'mock-access-token');
    expect(response.tokenType, 'bearer');
    expect(response.expiresIn, 3600);
  });

  test('Rejects invalid credentials', () async {
    await expectLater(
      service.login(
        email: MockAuthService.demoEmail,
        password: 'wrong-password',
      ),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'INVALID_CREDENTIALS',
        ),
      ),
    );
  });

  test('Returns current authenticated user', () async {
    await service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    final user = await service.getCurrentUser();

    expect(user.id, 1);
    expect(user.displayName, 'Demo User');
  });

  test('Rejects requests without an active session', () async {
    await expectLater(
      service.getCurrentUser(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'TOKEN_MISSING',
        ),
      ),
    );
  });

  test('Clears the session on logout', () async {
    await service.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    await service.logout();

    await expectLater(
      service.getCurrentUser(),
      throwsA(
        isA<ApiException>().having(
          (error) => error.code,
          'code',
          'TOKEN_MISSING',
        ),
      ),
    );
  });
}
