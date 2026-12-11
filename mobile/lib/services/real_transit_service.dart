import '../core/config/api_config.dart';
import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';

import '../models/bus_line.dart';

import 'real_auth_service.dart';
import 'transit_service.dart';

class RealTransitService implements TransitService {
  final ApiClient _apiClient;
  final RealAuthService _authService;

  RealTransitService({required this._apiClient, required this._authService});

  ApiException _invalidResponse() {
    return const ApiException(
      code: 'INVALID_RESPONSE',
      message: 'Invalid transit response.',
    );
  }

  @override
  Future<List<BusLine>> getLines() {
    return _authService.withAccessToken((token) async {
      final json = await _apiClient.get(ApiConfig.lines, accessToken: token);

      try {
        final items = json['items'] as List<dynamic>;

        return items
            .map((item) => BusLine.fromJson(item as Map<String, dynamic>))
            .toList();
      } on TypeError {
        throw _invalidResponse();
      } on FormatException {
        throw _invalidResponse();
      }
    });
  }

  @override
  Future<BusLine> getLineDetail(int lineId) {
    return _authService.withAccessToken((token) async {
      final json = await _apiClient.get(
        ApiConfig.lineDetail(lineId),
        accessToken: token,
      );

      if (json['stops'] is! List<dynamic>) {
        throw _invalidResponse();
      }

      final BusLine line;

      try {
        line = BusLine.fromJson(json);
      } on TypeError {
        throw _invalidResponse();
      } on FormatException {
        throw _invalidResponse();
      }

      if (line.id != lineId) {
        throw _invalidResponse();
      }

      return line;
    });
  }
}
