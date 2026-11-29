import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_demand_service.dart';

void main() {
  late MockAuthService authService;
  late MockDemandService demandService;

  setUp(() {
    authService = MockAuthService();

    demandService = MockDemandService(authService: authService);
  });

  Future<void> login() async {
    await authService.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  }

  test('Returns pilot line demand result', () async {
    await login();

    final result = await demandService.getDemand(1);

    expect(result.lineId, 1);
    expect(result.category, DemandCategory.busier);
    expect(result.currentScore, 13);
    expect(result.baselineScore, 10.0);
    expect(result.ratio, 1.3);
    expect(result.disclaimer, isNotEmpty);
  });

  test('Returns a fifteen minute demand window', () async {
    await login();

    final result = await demandService.getDemand(1);

    expect(
      result.window.end.difference(result.window.start),
      const Duration(minutes: 15),
    );

    expect(result.calculatedAt.isUtc, isTrue);
  });

  test('Rejects unknown line ID', () async {
    await login();

    await expectLater(
      demandService.getDemand(999),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'NOT_FOUND'),
      ),
    );
  });

  test('Rejects unauthenticated demand requests', () async {
    await expectLater(
      demandService.getDemand(1),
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
