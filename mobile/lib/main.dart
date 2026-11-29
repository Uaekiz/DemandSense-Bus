import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/api_config.dart';
import 'services/mock_service_factory.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  if (!ApiConfig.useMock) {
    throw UnsupportedError('Real API services are not implemented yet.');
  }

  final services = MockServiceFactory.create();

  runApp(DemandSenseApp(services: services, isMockMode: true));
}
