import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';

import '../models/demand_result.dart';

import 'demand_service.dart';
import 'real_auth_service.dart';

class RealDemandService implements DemandService {
  final ApiClient _apiClient;
  final RealAuthService _authService;

  RealDemandService({required this._apiClient, required this._authService});

  ApiException _invalidResponse() {
    return const ApiException(
      code: 'INVALID_RESPONSE',
      message: 'Invalid demand response.',
    );
  }

  @override
  Future<DemandResult> getDemand(int lineId) {
    return _authService.withAccessToken((token) async {
      final json = await _apiClient.get(
        ApiConfig.demand(lineId),
        accessToken: token,
      );

      if (!json.containsKey('baseline_score') || !json.containsKey('ratio')) {
        throw _invalidResponse();
      }

      final DemandResult result;

      try {
        result = DemandResult.fromJson(json);
      } on TypeError {
        throw _invalidResponse();
      } on FormatException {
        throw _invalidResponse();
      }

      _validateResponse(lineId, result);

      return result;
    });
  }

  void _validateResponse(int requestedLineId, DemandResult result) {
    if (result.lineId != requestedLineId ||
        result.category == DemandCategory.unknown ||
        result.currentScore < 0 ||
        result.label.trim().isEmpty ||
        result.disclaimer.trim().isEmpty ||
        !result.window.end.isAfter(result.window.start)) {
      throw _invalidResponse();
    }

    final baseline = result.baselineScore;
    final ratio = result.ratio;

    if (baseline != null && (!baseline.isFinite || baseline < 0)) {
      throw _invalidResponse();
    }

    if (ratio != null && (!ratio.isFinite || ratio < 0)) {
      throw _invalidResponse();
    }

    if (result.category == DemandCategory.insufficientData) {
      if ((baseline != null && baseline > 0) || ratio != null) {
        throw _invalidResponse();
      }

      return;
    }

    if (baseline == null || baseline <= 0 || ratio == null) {
      throw _invalidResponse();
    }
  }
}
