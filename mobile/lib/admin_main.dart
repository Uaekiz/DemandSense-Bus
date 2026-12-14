import 'package:material_ui/material_ui.dart';

import 'admin/admin_app.dart';
import 'admin/admin_session.dart';
import 'admin/services/admin_simulation_service.dart';
import 'core/network/api_client.dart';
import 'core/storage/memory_token_storage.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  const configuredBase = String.fromEnvironment('API_BASE_URL');
  final base = configuredBase.isEmpty ? Uri.base : Uri.parse(configuredBase);
  final apiBase =
      configuredBase.isEmpty || base.path.isEmpty || base.path == '/'
      ? base.resolve('/api/v1')
      : base;

  runApp(
    AdminApp(
      session: AdminSession(
        client: ApiClient(baseUrl: apiBase.toString()),
        storage: MemoryTokenStorage(),
        simulation: AdminSimulationService(
          ApiClient(
            baseUrl: apiBase.toString(),
            timeout: AdminSimulationService.requestTimeout,
          ),
        ),
      ),
    ),
  );
}
