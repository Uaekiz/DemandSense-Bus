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

  test('Returns pilot line detail with five stops', () async {
    await login();

    final line = await transitService.getLineDetail(1);

    expect(line.id, 1);
    expect(line.code, '19K');
    expect(line.name, 'Kampüs / Merkez');
    expect(line.stops.length, 5);

    final pilotStop = line.stops.firstWhere((stop) => stop.id == 101);

    expect(pilotStop.name, 'Mühendislik Fakültesi Durağı');

    expect(pilotStop.sequence, 2);
  });

  test('Matches approved API v0.2 pilot stop IDs', () async {
    await login();

    final line = await transitService.getLineDetail(1);

    expect(line.stops.map((stop) => stop.id).toList(), [
      100,
      101,
      102,
      103,
      104,
    ]);
  });

  test('Matches approved API v0.2 pilot stop names', () async {
    await login();

    final line = await transitService.getLineDetail(1);

    expect(line.stops.map((stop) => stop.name).toList(), [
      'Esentepe Kampüs Son Durak',
      'Mühendislik Fakültesi Durağı',
      'Serdivan Belediyesi',
      'Kent Meydanı',
      'Sakarya Park',
    ]);
  });

  test('Preserves approved stop sequence', () async {
    await login();

    final line = await transitService.getLineDetail(1);

    expect(line.stops.map((stop) => stop.sequence).toList(), [1, 2, 3, 4, 5]);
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
