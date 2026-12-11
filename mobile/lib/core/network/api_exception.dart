class ApiException implements Exception {
  final String code;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.retryAfterSeconds,
  });

  factory ApiException.fromJson(
    Map<String, dynamic> json, {
    int? statusCode,
    int? retryAfterSeconds,
  }) {
    final error = json['error'];

    return ApiException(
      code: error is Map && error['code'] is String
          ? error['code'] as String
          : 'UNKNOWN_ERROR',
      message: error is Map && error['message'] is String
          ? error['message'] as String
          : 'An unexpected error occurred.',
      statusCode: statusCode,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  bool get isAuthenticationError =>
      code == 'TOKEN_MISSING' ||
      code == 'TOKEN_INVALID' ||
      code == 'TOKEN_EXPIRED';

  bool get isInvalidCredentials => code == 'INVALID_CREDENTIALS';

  bool get isRateLimited => code == 'RATE_LIMITED' || statusCode == 429;

  String get userMessage {
    switch (code) {
      case 'INVALID_CREDENTIALS':
        return 'E-posta veya parola hatalı.';

      case 'TOKEN_MISSING':
      case 'TOKEN_INVALID':
      case 'TOKEN_EXPIRED':
        return 'Oturumunuz sona erdi. Lütfen tekrar giriş yapın.';

      case 'FORBIDDEN':
        return 'Bu işlemi gerçekleştirme yetkiniz yok.';

      case 'NOT_FOUND':
        return 'İstenen bilgi bulunamadı.';

      case 'INVALID_EVENT':
      case 'VALIDATION_ERROR':
        return 'Gönderilen bilgiler geçersiz.';

      case 'RATE_LIMITED':
        return 'Çok fazla istek gönderildi. Lütfen biraz bekleyin.';

      case 'EVENT_NOT_SAVED':
        return 'Etkileşiminiz kaydedilemedi. '
            'Lütfen tekrar deneyin.';

      case 'COOLDOWN_UNAVAILABLE':
        return 'İşlem şu anda gerçekleştirilemiyor. '
            'Lütfen daha sonra tekrar deneyin.';

      case 'NETWORK_ERROR':
        return 'Bağlantı kurulamadı. İnternet bağlantınızı kontrol edin.';

      case 'INVALID_RESPONSE':
        return 'Sunucudan geçersiz bir yanıt alındı.';

      case 'REQUEST_TIMEOUT':
        return 'İstek zaman aşımına uğradı. Lütfen tekrar deneyin.';

      case 'TOKEN_STORAGE_ERROR':
        return 'Güvenli oturum depolamasında bir sorun oluştu. '
            'Lütfen tekrar deneyin.';

      case 'REQUEST_CANCELLED':
        return 'İşlem iptal edildi.';

      default:
        return 'Beklenmeyen bir hata oluştu. Lütfen tekrar deneyin.';
    }
  }

  @override
  String toString() {
    return 'ApiException(code: $code, statusCode: $statusCode)';
  }
}
