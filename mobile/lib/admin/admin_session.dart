import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/network/api_client.dart';
import '../core/network/api_exception.dart';
import '../core/storage/memory_token_storage.dart';
import '../models/user.dart';
import '../services/real_auth_service.dart';
import 'models/simulation_result.dart';
import 'models/simulation_run_state.dart';
import 'models/simulation_selection.dart';
import 'services/admin_simulation_service.dart';

class AdminSession extends ChangeNotifier {
  static const _expired = 'Oturumunuz sona erdi. Lütfen tekrar giriş yapın.';
  static const _forbidden = 'Bu hesabın yönetici yetkisi bulunmuyor.';

  final ApiClient _client;
  final MemoryTokenStorage _storage;
  final RealAuthService _auth;
  final AdminSimulationService? _simulation;
  late final StreamSubscription<ApiException> _invalidations;
  Timer? _expiry;
  int _revision = 0;
  bool _disposed = false;
  bool _busy = false;
  User? _user;
  String? _message;

  AdminSession({
    required ApiClient client,
    required MemoryTokenStorage storage,
    this._simulation,
  }) : _client = client,
       _storage = storage,
       _auth = RealAuthService(apiClient: client, tokenStorage: storage) {
    _invalidations = _auth.sessionInvalidations.listen((_) {
      if (_user != null) unawaited(_endSession(_expired));
    });
  }

  User? get user => _user;
  bool get busy => _busy;
  String? get message => _message;
  int get revision => _revision;
  RunSimulation? get simulate => _simulation == null ? null : _runSimulation;

  bool _isCurrent(int revision) => !_disposed && revision == _revision;

  Future<void> signIn(String email, String password) async {
    if (_disposed || _busy || _user != null) return;
    final revision = ++_revision;
    _busy = true;
    _message = null;
    notifyListeners();

    var checkingRole = false;
    try {
      final validity = Stopwatch()..start();
      final expiresIn = (await _auth.login(
        email: email,
        password: password,
      )).expiresIn;
      if (!_isCurrent(revision)) return;
      validity.reset();
      checkingRole = true;
      final user = await _auth.getCurrentUser();
      if (!_isCurrent(revision)) return;
      if (user.role != 'admin') {
        await _endSession(_forbidden);
        return;
      }
      final remaining = Duration(seconds: expiresIn) - validity.elapsed;
      if (remaining <= Duration.zero) {
        await _endSession(_expired);
        return;
      }
      _expiry = Timer(remaining, () {
        if (_isCurrent(revision)) unawaited(_endSession(_expired));
      });
      _user = user;
      _busy = false;
      notifyListeners();
    } on ApiException catch (error) {
      if (_isCurrent(revision)) {
        await _endSession(_loginMessage(error, checkingRole: checkingRole));
      }
    }
  }

  String _loginMessage(ApiException error, {required bool checkingRole}) {
    if (error.statusCode == 403) return _forbidden;
    if (!checkingRole &&
        (error.isInvalidCredentials || error.statusCode == 401)) {
      return 'E-posta veya parola hatalı.';
    }
    if (error.statusCode == 401 || error.isAuthenticationError) return _expired;
    return switch (error.code) {
      'NETWORK_ERROR' => 'Sunucuya bağlanılamadı. Bağlantınızı kontrol edin.',
      'REQUEST_TIMEOUT' => 'İstek zaman aşımına uğradı. Tekrar giriş yapın.',
      _ =>
        checkingRole
            ? 'Yönetici yetkisi doğrulanamadı. Tekrar giriş yapın.'
            : 'Giriş tamamlanamadı. Tekrar deneyin.',
    };
  }

  Future<void> signOut() => _endSession();

  Future<SimulationResult> _runSimulation(
    SimulationScenario scenario,
    SimulationFixture fixture,
  ) async {
    final revision = _revision;
    if (_user == null || !_isCurrent(revision)) throw _cancelled;
    try {
      final result = await _auth.withAccessToken(
        (token) => _simulation!.run(scenario, fixture, accessToken: token),
      );
      if (!_isCurrent(revision)) throw _cancelled;
      return result;
    } on ApiException catch (error) {
      if (!_isCurrent(revision)) throw _cancelled;
      if (error.statusCode == 401 || error.isAuthenticationError) {
        await _endSession(_expired);
        throw _cancelled;
      }
      if (error.statusCode == 403) {
        await _endSession(_forbidden);
        throw _cancelled;
      }
      rethrow;
    }
  }

  static const _cancelled = ApiException(
    code: 'REQUEST_CANCELLED',
    message: 'The session has changed.',
  );

  Future<void> _endSession([String? message]) async {
    if (_disposed) return;
    final revision = ++_revision;
    _expiry?.cancel();
    _user = null;
    _busy = true;
    _message = message;
    notifyListeners();
    await _auth.logout();
    if (!_isCurrent(revision)) return;
    _busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    unawaited(_invalidations.cancel());
    _auth.dispose();
    unawaited(_storage.clearToken());
    _client.close();
    _simulation?.close();
    super.dispose();
  }
}
