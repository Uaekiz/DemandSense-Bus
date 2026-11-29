class ApiConfig {
  ApiConfig._();

  // Mock mode is enabled until the backend is ready.
  static const bool useMock = bool.fromEnvironment(
    'USE_MOCK',
    defaultValue: true,
  );

  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:8000/api/v1',
  );

  static const Duration requestTimeout = Duration(seconds: 15);

  // Authentication endpoints
  static const String login = '/auth/login';
  static const String me = '/auth/me';

  // Transit endpoints
  static const String lines = '/lines';

  static String lineDetail(int lineId) {
    return '/lines/$lineId';
  }

  // Interaction endpoint
  static const String events = '/events';

  // Demand endpoint
  static String demand(int lineId) {
    return '/lines/$lineId/demand';
  }
}
