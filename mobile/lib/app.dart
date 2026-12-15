import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'core/config/app_constants.dart';
import 'core/network/api_exception.dart';
import 'core/theme/app_theme.dart';
import 'core/dwell_timer.dart';
import 'core/tracking_cooldown.dart';
import 'core/storage/tracking_cooldown_storage.dart';

import 'models/bus_line.dart';
import 'models/bus_stop.dart';
import 'models/user.dart';
import 'models/interaction_event.dart';
import 'models/event_response.dart';

import 'screens/login/login_screen.dart';
import 'screens/lines/lines_screen.dart';
import 'screens/line_detail/line_detail_screen.dart';
import 'screens/stop_detail/stop_detail_screen.dart';
import 'screens/session/session_startup_screen.dart';
import 'screens/session/session_logout_screen.dart';

import 'services/app_services.dart';
import 'services/session_invalidation_source.dart';

class DemandSenseApp extends StatefulWidget {
  final AppServices services;

  final bool isMockMode;

  final DwellTimer Function()? dwellTimerFactory;
  final TrackingCooldownStorage? trackingCooldownStorage;

  const DemandSenseApp({
    super.key,
    required this.services,
    this.isMockMode = false,
    this.dwellTimerFactory,
    this.trackingCooldownStorage,
  });

  @override
  State<DemandSenseApp> createState() => _DemandSenseAppState();
}

class _DemandSenseAppState extends State<DemandSenseApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late final TrackingCooldownStorage _trackingCooldownStorage;

  final Map<String, DateTime> _trackingDeadlines = {};

  User? _currentUser;

  int _sessionVersion = 0;

  bool _isLoggingOut = false;

  String? _logoutError;

  bool _isRestoringSession = false;

  String? _sessionRestoreError;

  StreamSubscription<ApiException>? _sessionSubscription;

  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    _trackingCooldownStorage =
        widget.trackingCooldownStorage ?? MemoryTrackingCooldownStorage();

    final authService = widget.services.auth;

    if (authService is SessionInvalidationSource) {
      _sessionSubscription = (authService as SessionInvalidationSource)
          .sessionInvalidations
          .listen(_onSessionInvalidated);
    }

    if (!widget.isMockMode) {
      _restoreSession();
    }
  }

  void _onSessionInvalidated(ApiException error) {
    if (!mounted || _isLoggingOut) return;

    final storageFailed = error.code == 'TOKEN_STORAGE_ERROR';

    if (_currentUser == null && !(_isRestoringSession && storageFailed)) {
      return;
    }

    _sessionVersion++;

    setState(() {
      _currentUser = null;
      _isRestoringSession = false;
      _sessionRestoreError = null;
      _logoutError = storageFailed ? error.userMessage : null;
    });

    _navigatorKey.currentState?.popUntil((route) => route.isFirst);

    final messenger = _messengerKey.currentState;

    messenger?.clearSnackBars();

    if (!storageFailed) {
      messenger?.showSnackBar(SnackBar(content: Text(error.userMessage)));
    }
  }

  Future<void> _restoreSession() async {
    if (_isRestoringSession || _isLoggingOut || _logoutError != null) {
      return;
    }

    final version = ++_sessionVersion;

    setState(() {
      _isRestoringSession = true;
      _sessionRestoreError = null;
    });

    try {
      final user = await widget.services.auth.getCurrentUser();

      if (!mounted || version != _sessionVersion) return;

      setState(() {
        _currentUser = user;
      });
    } on ApiException catch (error) {
      if (!mounted || version != _sessionVersion) return;

      setState(() {
        _currentUser = null;

        if (error.code == 'TOKEN_STORAGE_ERROR') {
          _logoutError = error.userMessage;
          _sessionRestoreError = null;
        } else {
          _sessionRestoreError = error.isAuthenticationError
              ? null
              : error.userMessage;
        }
      });
    } catch (_) {
      if (!mounted || version != _sessionVersion) return;

      setState(() {
        _currentUser = null;

        _sessionRestoreError =
            'Oturumunuz kontrol edilemedi. '
            'Lütfen tekrar deneyin.';
      });
    } finally {
      if (mounted && version == _sessionVersion) {
        setState(() {
          _isRestoringSession = false;
        });
      }
    }
  }

  void _returnToLogin() {
    if (_isRestoringSession || _isLoggingOut) return;

    _sessionVersion++;

    setState(() {
      _currentUser = null;
      _sessionRestoreError = null;
    });
  }

  @override
  void dispose() {
    unawaited(_sessionSubscription?.cancel());

    widget.services.dispose();

    super.dispose();
  }

  bool _isSessionActive(int version) {
    return mounted &&
        !_isLoggingOut &&
        _currentUser != null &&
        version == _sessionVersion;
  }

  void _onLoginSuccess(User user) {
    if (!mounted || _isLoggingOut || _logoutError != null) {
      return;
    }

    setState(() {
      _sessionVersion++;
      _currentUser = user;
      _isRestoringSession = false;
      _sessionRestoreError = null;
    });
  }

  Future<void> _logout() async {
    if (!mounted || _isLoggingOut) return;

    _sessionVersion++;

    setState(() {
      _isLoggingOut = true;
      _currentUser = null;
      _isRestoringSession = false;
      _sessionRestoreError = null;
      _logoutError = null;
    });

    _navigatorKey.currentState?.popUntil((route) => route.isFirst);

    _messengerKey.currentState?.clearSnackBars();

    try {
      await widget.services.auth.logout();
    } on ApiException catch (error) {
      if (!mounted) return;

      setState(() {
        _logoutError = error.userMessage;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _logoutError =
            'Oturum bilgileri güvenli şekilde silinemedi. '
            'Lütfen tekrar deneyin.';
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoggingOut = false;
        });
      }
    }
  }

  void _showMessage(BuildContext context, String message) {
    if (!context.mounted) return;

    final route = ModalRoute.of(context);

    if (route?.isCurrent != true) return;

    final messenger = ScaffoldMessenger.of(context);

    messenger.hideCurrentSnackBar();

    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openStopDetail(
    BuildContext context,
    BusLine line,
    BusStop stop,
  ) async {
    final sessionVersion = _sessionVersion;

    if (!_isSessionActive(sessionVersion)) return;

    InteractionEvent? completedEvent;

    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => StopDetailScreen(
          line: line,
          stop: stop,
          demandService: widget.services.demand,
          dwellTimer: widget.dwellTimerFactory?.call(),
          onViewCompleted: (event) {
            completedEvent ??= event;
          },
          onSessionExpired: _logout,
          isMockMode: widget.isMockMode,
        ),
      ),
    );

    if (!_isSessionActive(sessionVersion)) return;

    final event = completedEvent;

    if (event == null) return;

    try {
      final response = await widget.services.events.submitEvent(event);

      if (!_isSessionActive(sessionVersion)) return;

      if (response.status == EventStatus.unknown) {
        if (!context.mounted) return;

        _showMessage(context, 'Etkileşim sonucu doğrulanamadı.');
      }
    } on ApiException catch (error) {
      if (!_isSessionActive(sessionVersion)) return;

      if (error.isAuthenticationError) {
        await _logout();
        return;
      }

      if (!context.mounted) return;

      _showMessage(context, error.userMessage);
    } catch (_) {
      if (!_isSessionActive(sessionVersion)) return;

      if (!context.mounted) return;

      _showMessage(context, 'Durak etkileşimi kaydedilemedi.');
    }
  }

  Future<DateTime?> _readTrackingCooldown(int userId, int lineId) async {
    final key = '$userId:$lineId';
    final cached = _trackingDeadlines[key];

    if (cached != null) {
      return cached;
    }

    try {
      return await _trackingCooldownStorage.read(
        userId: userId,
        lineId: lineId,
      );
    } catch (_) {
      return null;
    }
  }

  Future<DateTime?> _openTracking(BuildContext context, BusLine line) async {
    final sessionVersion = _sessionVersion;
    final user = _currentUser;

    if (!_isSessionActive(sessionVersion) || user == null) {
      return null;
    }

    final event = InteractionEvent.lineTracking(lineId: line.id);

    try {
      final response = await widget.services.events.submitEvent(event);

      if (!_isSessionActive(sessionVersion)) return null;

      final until = TrackingCooldown.resolveUntil(response);

      if (until != null) {
        final key = '${user.id}:${line.id}';

        _trackingDeadlines[key] = until;

        try {
          await _trackingCooldownStorage.save(
            userId: user.id,
            lineId: line.id,
            until: until,
          );
        } catch (_) {
          // Keep the in-memory deadline if persistent storage fails.
        }
      }

      if (!_isSessionActive(sessionVersion)) return null;

      final String message;

      switch (response.status) {
        case EventStatus.accepted:
          message = 'Hat takip isteğiniz kaydedildi.';

        case EventStatus.suppressedCooldown:
          message =
              'Bu hat için yakın zamanda takip '
              'isteği gönderdiniz.';

        case EventStatus.notEligible:
          message = 'Hat takip isteğiniz değerlendirmeye alınmadı.';

        case EventStatus.unknown:
          message = 'Etkileşim sonucu doğrulanamadı.';
      }

      if (context.mounted) {
        _showMessage(context, message);
      }

      return until;
    } on ApiException catch (error) {
      if (!_isSessionActive(sessionVersion)) return null;

      if (error.isAuthenticationError) {
        await _logout();
        return null;
      }

      if (context.mounted) {
        _showMessage(context, error.userMessage);
      }

      return null;
    } catch (_) {
      if (!_isSessionActive(sessionVersion)) return null;

      if (context.mounted) {
        _showMessage(context, 'Hat takip isteği gerçekleştirilemedi.');
      }

      return null;
    }
  }

  void _openLineDetail(BuildContext context, BusLine line) {
    final user = _currentUser;

    if (user == null) return;

    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => LineDetailScreen(
          line: line,
          transitService: widget.services.transit,
          demandService: widget.services.demand,
          onStopSelected: _openStopDetail,
          onTrackLine: _openTracking,
          onSessionExpired: _logout,
          isMockMode: widget.isMockMode,
          loadTrackingCooldown: () => _readTrackingCooldown(user.id, line.id),
        ),
      ),
    );
  }

  Widget _buildHome() {
    if (_isLoggingOut || _logoutError != null) {
      return SessionLogoutScreen(errorMessage: _logoutError, onRetry: _logout);
    }
    if (_isRestoringSession || _sessionRestoreError != null) {
      return SessionStartupScreen(
        errorMessage: _sessionRestoreError,
        onRetry: _restoreSession,
        onReturnToLogin: _returnToLogin,
      );
    }

    final user = _currentUser;

    if (user == null) {
      return LoginScreen(
        authService: widget.services.auth,
        onLoginSuccess: _onLoginSuccess,
        isMockMode: widget.isMockMode,
      );
    }

    return LinesScreen(
      user: user,
      transitService: widget.services.transit,
      onLogout: _logout,
      onLineSelected: _openLineDetail,
      isMockMode: widget.isMockMode,
    );
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: _navigatorKey,
      scaffoldMessengerKey: _messengerKey,
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: _buildHome(),
    );
  }
}
