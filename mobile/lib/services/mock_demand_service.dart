import '../core/network/api_exception.dart';
import '../models/demand_result.dart';

import 'auth_service.dart';
import 'demand_service.dart';
import 'mock_demand_store.dart';

class MockDemandService implements DemandService {
  final AuthService authService;
  final MockDemandStore store;

  MockDemandService({required this.authService, MockDemandStore? store})
    : store = store ?? MockDemandStore();

  @override
  Future<DemandResult> getDemand(int lineId) async {
    await Future<void>.delayed(const Duration(milliseconds: 350));

    await authService.getCurrentUser();

    if (lineId != 1) {
      throw const ApiException(
        code: 'NOT_FOUND',
        message: 'Bus line not found.',
        statusCode: 404,
      );
    }

    final now = store.now;

    final currentScore = store.getCurrentScore(lineId, at: now);

    final baselineScore = store.baselineScore;

    final double? ratio;
    final String category;
    final String label;

    if (baselineScore == null || baselineScore <= 0) {
      ratio = null;
      category = 'INSUFFICIENT_DATA';
      label = 'Insufficient reference data';
    } else {
      ratio = currentScore / baselineScore;

      if (ratio < 0.8) {
        category = 'QUIETER';
        label = 'Quieter than usual';
      } else if (ratio <= 1.2) {
        category = 'NORMAL';
        label = 'Normal';
      } else {
        category = 'BUSIER';
        label = 'Busier than usual';
      }
    }

    return DemandResult.fromJson({
      'line_id': lineId,
      'category': category,
      'label': label,
      'current_score': currentScore,
      'baseline_score': baselineScore,
      'ratio': ratio,
      'window': {
        'start': now.subtract(MockDemandStore.demandWindow).toIso8601String(),
        'end': now.toIso8601String(),
      },
      'calculated_at': now.toIso8601String(),
      'disclaimer':
          'Estimated from in-app interest. '
          'Not a passenger count or vehicle occupancy.',
    });
  }
}
