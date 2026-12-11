import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/api_config.dart';
import 'services/service_factory.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  final services = ServiceFactory.create(useMock: ApiConfig.useMock);

  runApp(DemandSenseApp(services: services, isMockMode: ApiConfig.useMock));
}
