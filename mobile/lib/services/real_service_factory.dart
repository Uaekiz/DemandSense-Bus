import '../core/network/api_client.dart';
import '../core/storage/secure_token_storage.dart';
import '../core/storage/token_storage.dart';

import 'app_services.dart';
import 'real_auth_service.dart';
import 'real_transit_service.dart';
import 'real_event_service.dart';
import 'real_demand_service.dart';

class RealServiceFactory {
  RealServiceFactory._();

  static AppServices create({
    ApiClient? apiClient,
    TokenStorage? tokenStorage,
  }) {
    final client = apiClient ?? ApiClient();

    final storage = tokenStorage ?? SecureTokenStorage();

    final authService = RealAuthService(
      apiClient: client,
      tokenStorage: storage,
    );

    return AppServices(
      auth: authService,
      transit: RealTransitService(apiClient: client, authService: authService),
      events: RealEventService(apiClient: client, authService: authService),
      demand: RealDemandService(apiClient: client, authService: authService),
      onDispose: () {
        authService.dispose();
        client.close();
      },
    );
  }
}
