import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_transit_service.dart';

void main() {
  late MockAuthService authService;
  late MockTransitService transitService;

  setUp(() {
    authService = MockAuthService();

    transitService = MockTransitService(authService: authService);
  });

  Future<void> login() async {
    await authService.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  }

  test('Returns pilot bus lines', () async {
    await login();

    final lines = await transitService.getLines();

    expect(lines.length, 1);
    expect(lines.first.id, 1);
    expect(lines.first.code, '19K');
    expect(lines.first.name, 'Kampüs / Merkez');
    expect(lines.first.stops, isEmpty);
  });

  test('Returns pilot line detail with stops', () async {
    await login();

    final line = await transitService.getLineDetail(1);

    expect(line.id, 1);
    expect(line.stops.length, 3);

    final pilotStop = line.stops.firstWhere((stop) => stop.id == 101);

    expect(pilotStop.name, 'Mühendislik Fakültesi Durağı');

    expect(pilotStop.sequence, 2);
  });

  test('Rejects unknown line ID', () async {
    await login();

    await expectLater(
      transitService.getLineDetail(999),
      throwsA(
        isA<ApiException>().having((error) => error.code, 'code', 'NOT_FOUND'),
      ),
    );
  });

  test('Rejects unauthenticated transit requests', () async {
    final matcher = throwsA(
      isA<ApiException>().having(
        (error) => error.code,
        'code',
        'TOKEN_MISSING',
      ),
    );

    await expectLater(transitService.getLines(), matcher);

    await expectLater(transitService.getLineDetail(1), matcher);
  });
}
