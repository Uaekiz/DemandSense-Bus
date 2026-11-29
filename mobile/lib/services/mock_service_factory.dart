import 'app_services.dart';
import 'mock_auth_service.dart';
import 'mock_transit_service.dart';
import 'mock_demand_service.dart';
import 'mock_demand_store.dart';
import 'mock_event_service.dart';

class MockServiceFactory {
  MockServiceFactory._();

  static AppServices create({
    int initialScore = 7,
    double? baselineScore = 10.0,
    DateTime Function()? clock,
  }) {
    final authService = MockAuthService(clock: clock);

    final demandStore = MockDemandStore(
      clock: clock,
      initialScore: initialScore,
      baselineScore: baselineScore,
    );

    return AppServices(
      auth: authService,
      transit: MockTransitService(authService: authService),
      demand: MockDemandService(authService: authService, store: demandStore),
      events: MockEventService(authService: authService, store: demandStore),
    );
  }
}
