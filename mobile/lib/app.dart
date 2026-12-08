import 'package:material_ui/material_ui.dart';

import 'core/config/app_constants.dart';
import 'core/network/api_exception.dart';
import 'core/theme/app_theme.dart';
import 'core/dwell_timer.dart';

import 'models/bus_line.dart';
import 'models/bus_stop.dart';
import 'models/user.dart';
import 'models/interaction_event.dart';
import 'models/event_response.dart';

import 'screens/login/login_screen.dart';
import 'screens/lines/lines_screen.dart';
import 'screens/line_detail/line_detail_screen.dart';
import 'screens/stop_detail/stop_detail_screen.dart';

import 'services/app_services.dart';

class DemandSenseApp extends StatefulWidget {
  final AppServices services;

  final bool isMockMode;

  final DwellTimer Function()? dwellTimerFactory;

  const DemandSenseApp({
    super.key,
    required this.services,
    this.isMockMode = false,
    this.dwellTimerFactory,
  });

  @override
  State<DemandSenseApp> createState() => _DemandSenseAppState();
}

class _DemandSenseAppState extends State<DemandSenseApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  User? _currentUser;

  int _sessionVersion = 0;

  bool _isLoggingOut = false;

  @override
  void dispose() {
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
    setState(() {
      _sessionVersion++;
      _currentUser = user;
    });
  }

  Future<void> _logout() async {
    if (_isLoggingOut) return;

    _isLoggingOut = true;
    _sessionVersion++;

    try {
      await widget.services.auth.logout();
    } catch (_) {
      // The local application session must still be closed.
    } finally {
      if (mounted) {
        _navigatorKey.currentState?.popUntil((route) => route.isFirst);

        setState(() {
          _currentUser = null;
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

  Future<void> _openTracking(BuildContext context, BusLine line) async {
    final sessionVersion = _sessionVersion;

    if (!_isSessionActive(sessionVersion)) return;

    final event = InteractionEvent.lineTracking(lineId: line.id);

    try {
      final response = await widget.services.events.submitEvent(event);

      if (!_isSessionActive(sessionVersion)) return;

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

      if (!context.mounted) return;

      _showMessage(context, message);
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

      _showMessage(context, 'Hat takip isteği gerçekleştirilemedi.');
    }
  }

  void _openLineDetail(BuildContext context, BusLine line) {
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
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser;

    return MaterialApp(
      navigatorKey: _navigatorKey,
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: user == null
          ? LoginScreen(
              authService: widget.services.auth,
              onLoginSuccess: _onLoginSuccess,
              isMockMode: widget.isMockMode,
            )
          : LinesScreen(
              user: user,
              transitService: widget.services.transit,
              onLogout: _logout,
              onLineSelected: _openLineDetail,
              isMockMode: widget.isMockMode,
            ),
    );
  }
}
