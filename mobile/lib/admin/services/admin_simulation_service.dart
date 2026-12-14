import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../models/simulation_result.dart';
import '../models/simulation_selection.dart';

class AdminSimulationService {
  static const requestTimeout = Duration(seconds: 270);

  final ApiClient _client;

  const AdminSimulationService(this._client);

  Future<SimulationResult> run(
    SimulationScenario scenario,
    SimulationFixture fixture, {
    required String accessToken,
  }) async {
    final name = scenario.wireValue;
    final json = await _client.post(
      '/admin/scenarios/$name/run',
      body: {'scenario': name, 'fixture': fixture.wireValue},
      accessToken: accessToken,
    );
    try {
      return SimulationResult.fromJson(
        json,
        scenario: scenario,
        fixture: fixture,
      );
    } on FormatException {
      throw const ApiException(
        code: 'INVALID_RESPONSE',
        message: 'The simulation response could not be validated.',
      );
    }
  }

  void close() => _client.close();
}
