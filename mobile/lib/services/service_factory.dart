import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/storage/token_storage.dart';

import 'app_services.dart';
import 'mock_service_factory.dart';
import 'real_service_factory.dart';

class ServiceFactory {
  ServiceFactory._();

  static AppServices create({
    bool useMock = ApiConfig.useMock,
    ApiClient? apiClient,
    TokenStorage? tokenStorage,
  }) {
    if (useMock) {
      return MockServiceFactory.create();
    }

    return RealServiceFactory.create(
      apiClient: apiClient,
      tokenStorage: tokenStorage,
    );
  }
}
