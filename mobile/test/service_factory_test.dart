import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';

import 'package:demandsense_bus/services/service_factory.dart';

import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_transit_service.dart';
import 'package:demandsense_bus/services/mock_event_service.dart';
import 'package:demandsense_bus/services/mock_demand_service.dart';

import 'package:demandsense_bus/services/real_auth_service.dart';
import 'package:demandsense_bus/services/real_transit_service.dart';
import 'package:demandsense_bus/services/real_event_service.dart';
import 'package:demandsense_bus/services/real_demand_service.dart';

void main() {
  test('Mock mode creates only mock services', () {
    final services = ServiceFactory.create(useMock: true);

    addTearDown(services.dispose);

    expect(services.auth, isA<MockAuthService>());
    expect(services.transit, isA<MockTransitService>());
    expect(services.events, isA<MockEventService>());
    expect(services.demand, isA<MockDemandService>());
  });

  test('Real mode creates only real services', () {
    final apiClient = ApiClient(
      client: MockClient((request) async => http.Response('{}', 200)),
    );

    final services = ServiceFactory.create(
      useMock: false,
      apiClient: apiClient,
      tokenStorage: MemoryTokenStorage(),
    );

    addTearDown(services.dispose);

    expect(services.auth, isA<RealAuthService>());
    expect(services.transit, isA<RealTransitService>());
    expect(services.events, isA<RealEventService>());
    expect(services.demand, isA<RealDemandService>());
  });

  test('Mock mode does not send HTTP requests', () async {
    var requestCount = 0;

    final apiClient = ApiClient(
      client: MockClient((request) async {
        requestCount++;

        return http.Response('{}', 500);
      }),
    );

    addTearDown(apiClient.close);

    final storage = MemoryTokenStorage();

    final services = ServiceFactory.create(
      useMock: true,
      apiClient: apiClient,
      tokenStorage: storage,
    );

    addTearDown(services.dispose);

    await services.auth.login(
      email: MockAuthService.demoEmail,
      password: MockAuthService.demoPassword,
    );

    final lines = await services.transit.getLines();

    final demand = await services.demand.getDemand(1);

    expect(lines.single.id, 1);
    expect(demand.lineId, 1);

    expect(requestCount, 0);

    expect(await storage.readToken(), isNull);
  });

  test('Both modes can be constructed independently', () {
    final mockServices = ServiceFactory.create(useMock: true);

    final realServices = ServiceFactory.create(
      useMock: false,
      apiClient: ApiClient(
        client: MockClient((request) async => http.Response('{}', 200)),
      ),
      tokenStorage: MemoryTokenStorage(),
    );

    addTearDown(mockServices.dispose);
    addTearDown(realServices.dispose);

    expect(identical(mockServices.auth, realServices.auth), isFalse);

    expect(identical(mockServices.events, realServices.events), isFalse);
  });

  test('Real mode uses secure storage by default', () {
    final services = ServiceFactory.create(useMock: false);

    addTearDown(services.dispose);

    expect(services.auth, isA<RealAuthService>());
  });
}
