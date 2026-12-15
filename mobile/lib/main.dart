import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/api_config.dart';
import 'core/storage/tracking_cooldown_storage.dart';
import 'services/service_factory.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final services = ServiceFactory.create(useMock: ApiConfig.useMock);

  final TrackingCooldownStorage trackingCooldownStorage = ApiConfig.useMock
      ? MemoryTrackingCooldownStorage()
      : SecureTrackingCooldownStorage(namespace: ApiConfig.baseUrl);

  runApp(
    DemandSenseApp(
      services: services,
      isMockMode: ApiConfig.useMock,
      trackingCooldownStorage: trackingCooldownStorage,
    ),
  );
}
