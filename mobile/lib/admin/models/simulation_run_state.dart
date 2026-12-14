import '../../core/network/api_exception.dart';
import 'simulation_result.dart';
import 'simulation_selection.dart';

typedef RunSimulation = Future<SimulationResult> Function(
  SimulationScenario scenario,
  SimulationFixture fixture,
);

sealed class SimulationRunState {
  const SimulationRunState();
}

class SimulationIdle extends SimulationRunState {
  const SimulationIdle();
}

class SimulationRunning extends SimulationRunState {
  final SimulationScenario scenario;
  final SimulationFixture fixture;

  const SimulationRunning(this.scenario, this.fixture);
}

class SimulationSuccess extends SimulationRunState {
  final SimulationResult result;

  const SimulationSuccess(this.result);
}

class SimulationFailure extends SimulationRunState {
  final String message;
  final String title;
  final String? nextStep;
  final Duration? retryDelay;

  const SimulationFailure(
    this.message, {
    this.title = 'Simülasyon başlatılamadı',
    this.nextStep,
    this.retryDelay,
  });

  factory SimulationFailure.rateLimited(int? seconds) {
    // The server sends its rate-limit window in seconds. Keep the browser timer in range.
    final delay = seconds != null && seconds > 0 && seconds <= 2147483
        ? Duration(seconds: seconds)
        : null;
    return SimulationFailure(
      delay == null
          ? 'İstek sınırına ulaşıldı. Bir süre sonra tekrar deneyin.'
          : 'Sunucunun belirttiği bekleme süresi tamamlanınca yeniden gönderebilirsiniz.',
      title: 'İstek sınırına ulaşıldı',
      retryDelay: delay,
    );
  }
}

class SimulationUnknown extends SimulationRunState {
  final String reason;

  const SimulationUnknown(this.reason);

  static const message =
      'Simülasyon sonucu doğrulanamadı. İşlem sunucuda devam ediyor veya tamamlanmış olabilir.';
  static const retryNotice =
      'Önceki çalışma sunucuda sürüyorsa bu onay ayrı bir simülasyon başlatır.';
}

SimulationRunState simulationError(ApiException error) {
  switch (error.statusCode) {
    case 401:
      return const SimulationFailure(
        'Oturumunuz sona erdi.',
        title: 'Oturum geçersiz',
        nextStep: 'Yeniden giriş yapın.',
      );
    case 403:
      return const SimulationFailure(
        'Yönetici yetkisi reddedildi.',
        title: 'Erişim reddedildi',
        nextStep: 'Yönetici yetkisine sahip bir hesapla giriş yapın.',
      );
    case 422:
      return const SimulationFailure(
        'Simülasyon isteği geçersiz.',
        title: 'İstek reddedildi',
        nextStep: 'Senaryo ve test profili seçimlerini kontrol edin.',
      );
    case 429:
      return SimulationFailure.rateLimited(error.retryAfterSeconds);
  }
  if (error.statusCode == 503) {
    switch (error.code) {
      case 'SIMULATION_WORKER_UNAVAILABLE':
        return const SimulationFailure(
          'Simülasyon hizmeti şu anda kullanılamıyor.',
          title: 'Simülasyon hizmeti kullanılamıyor',
          nextStep: 'Hizmet hazır olduğunda tekrar deneyin.',
        );
      case 'RATE_LIMIT_UNAVAILABLE':
        return const SimulationFailure(
          'İstek sınırı hizmeti şu anda kullanılamıyor.',
          title: 'İstek sınırı denetlenemedi',
          nextStep: 'Bir süre sonra tekrar deneyin.',
        );
      case 'SIMULATION_ISOLATION_FAILED':
        return const SimulationUnknown('Simülasyon izolasyonu doğrulanamadı.');
      case 'SIMULATION_FAILED':
        return const SimulationUnknown(
          'Sunucu tamamlanmış bir simülasyon sonucu doğrulayamadı.',
        );
    }
  }
  return SimulationUnknown(switch (error.code) {
    'REQUEST_TIMEOUT' => 'Simülasyon isteği zaman aşımına uğradı.',
    'NETWORK_ERROR' => 'Simülasyon bağlantısı kesildi.',
    'INVALID_RESPONSE' => 'Sunucu yanıtı geçerli bir sonuç içermiyor.',
    _ => 'Sunucudan beklenmeyen bir yanıt alındı.',
  });
}
