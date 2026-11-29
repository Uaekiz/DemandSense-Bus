import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';

import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/app_services.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_service_factory.dart';

void main() {
  Future<void> login(AppServices services) async {
    await services.auth.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );
  }

  Matcher throwsApiError(String code) {
    return throwsA(
      isA<ApiException>().having((error) => error.code, 'code', code),
    );
  }

  test('Factory creates all required services', () {
    final services = MockServiceFactory.create();

    expect(services.auth, isNotNull);
    expect(services.transit, isNotNull);
    expect(services.demand, isNotNull);
    expect(services.events, isNotNull);
  });

  test('All services share the authenticated session', () async {
    final services = MockServiceFactory.create();

    await login(services);

    final user = await services.auth.getCurrentUser();

    final lines = await services.transit.getLines();

    final demand = await services.demand.getDemand(1);

    final response = await services.events.submitEvent(
      InteractionEvent.lineTracking(lineId: 1),
    );

    expect(user.id, 1);
    expect(lines.single.id, 1);
    expect(demand.lineId, 1);
    expect(response.status, EventStatus.accepted);
  });

  test('Event and demand services share the same store', () async {
    final services = MockServiceFactory.create();

    await login(services);

    final before = await services.demand.getDemand(1);

    expect(before.currentScore, 7);

    expect(before.category, DemandCategory.quieter);

    await services.events.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    final after = await services.demand.getDemand(1);

    expect(after.currentScore, 10);

    expect(after.category, DemandCategory.normal);
  });

  test('Factory supports custom demand configuration', () async {
    final services = MockServiceFactory.create(
      initialScore: 20,
      baselineScore: 20,
    );

    await login(services);

    final result = await services.demand.getDemand(1);

    expect(result.currentScore, 20);
    expect(result.baselineScore, 20);
    expect(result.ratio, 1.0);
    expect(result.category, DemandCategory.normal);
  });

  test('Factory supports missing reference data', () async {
    final services = MockServiceFactory.create(baselineScore: null);

    await login(services);

    final result = await services.demand.getDemand(1);

    expect(result.category, DemandCategory.insufficientData);

    expect(result.ratio, isNull);
  });

  test('Logout invalidates all protected services', () async {
    final services = MockServiceFactory.create();

    await login(services);
    await services.auth.logout();

    await expectLater(
      services.transit.getLines(),
      throwsApiError('TOKEN_MISSING'),
    );

    await expectLater(
      services.demand.getDemand(1),
      throwsApiError('TOKEN_MISSING'),
    );

    await expectLater(
      services.events.submitEvent(InteractionEvent.lineTracking(lineId: 1)),
      throwsApiError('TOKEN_MISSING'),
    );
  });

  test('Separate factory instances have independent state', () async {
    final first = MockServiceFactory.create();

    final second = MockServiceFactory.create();

    await login(first);

    await expectLater(
      second.auth.getCurrentUser(),
      throwsApiError('TOKEN_MISSING'),
    );

    await login(second);

    await first.events.submitEvent(InteractionEvent.lineTracking(lineId: 1));

    final firstDemand = await first.demand.getDemand(1);

    final secondDemand = await second.demand.getDemand(1);

    expect(firstDemand.currentScore, 10);
    expect(secondDemand.currentScore, 7);
  });

  test('Factory shares the configured clock', () async {
    var now = DateTime.utc(2026, 11, 29, 12);

    final services = MockServiceFactory.create(clock: () => now);

    await login(services);

    now = now.add(const Duration(minutes: 15));

    final result = await services.demand.getDemand(1);

    expect(result.currentScore, 0);

    now = now.add(const Duration(minutes: 45));

    await expectLater(
      services.auth.getCurrentUser(),
      throwsApiError('TOKEN_EXPIRED'),
    );
  });
}
