import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../models/user.dart';
import '../models/simulation_run_state.dart';
import '../models/simulation_selection.dart';
import '../widgets/simulation_config_panel.dart';
import '../widgets/simulation_empty_state.dart';
import '../widgets/simulation_event_table.dart';
import '../widgets/simulation_overview.dart';

class AdminDashboardScreen extends StatefulWidget {
  final User user;
  final VoidCallback onSignOut;
  final RunSimulation? onRun;
  final DateTime Function() now;

  const AdminDashboardScreen({
    super.key,
    required this.user,
    required this.onSignOut,
    this.onRun,
    this.now = DateTime.now,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  SimulationRunState _state = const SimulationIdle();
  Timer? _rateLimit;
  Timer? _rateLimitTick;
  int? _retrySeconds;
  SimulationRunning? _lastUnknown;
  SimulationRunning? _confirmation;
  bool _signOutPending = false;

  bool get _running => _state is SimulationRunning;

  bool get _canRun =>
      mounted &&
      !_running &&
      !_signOutPending &&
      _rateLimit == null &&
      widget.onRun != null;

  void _requestRun(SimulationScenario scenario, SimulationFixture fixture) {
    if (!_canRun || _confirmation != null) return;
    final request = SimulationRunning(scenario, fixture);
    if (_lastUnknown != null) {
      setState(() => _confirmation = request);
    } else {
      unawaited(_run(request));
    }
  }

  void _confirmRun(SimulationRunning request) {
    if (_canRun && identical(_confirmation, request)) unawaited(_run(request));
  }

  Future<void> _run(SimulationRunning request) async {
    setState(() {
      _confirmation = null;
      _state = request;
    });
    try {
      final result = await widget.onRun!(request.scenario, request.fixture);
      if (mounted) setState(() => _state = SimulationSuccess(result));
    } on ApiException catch (error) {
      if (!mounted || error.code == 'REQUEST_CANCELLED') return;
      _showError(request, simulationError(error));
    } on Exception {
      if (mounted) {
        _showError(
          request,
          const SimulationUnknown('Sunucu iletişimi doğrulanamadı.'),
        );
      }
    }
  }

  void _showError(SimulationRunning request, SimulationRunState error) {
    setState(() {
      _state = error;
      if (error is SimulationUnknown) _lastUnknown = request;
    });
    if (error case SimulationFailure(retryDelay: final delay?)) {
      _beginRateLimit(delay);
    }
  }

  void _beginRateLimit(Duration delay) {
    final deadline = widget.now().add(delay);
    _retrySeconds = delay.inSeconds;
    // The deadline drives the display. This one-shot timer alone releases the guard.
    _rateLimit = Timer(delay, () {
      _rateLimitTick?.cancel();
      if (!mounted) return;
      setState(() {
        _rateLimit = null;
        _retrySeconds = null;
        _state = const SimulationFailure(
          'Bekleme süresi sona erdi. Tekrar deneyebilirsiniz.',
          title: 'Yeniden gönderim mümkün',
        );
      });
    });
    _rateLimitTick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final remaining = deadline.difference(widget.now()).inMilliseconds;
      final seconds = (remaining / 1000).ceil().clamp(1, delay.inSeconds);
      if (seconds != _retrySeconds) setState(() => _retrySeconds = seconds);
    });
  }

  void _signOut() {
    if (!_running) {
      widget.onSignOut();
    } else {
      setState(() => _signOutPending = true);
    }
  }

  void _selectionChanged() {
    if (_state is SimulationSuccess || _confirmation != null) {
      setState(() {
        _confirmation = null;
        if (_state is SimulationSuccess) _state = const SimulationIdle();
      });
    }
  }

  @override
  void dispose() {
    _rateLimit?.cancel();
    _rateLimitTick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final state = _state;
    final unknown = _lastUnknown;
    final confirmation = _confirmation;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, viewport) {
            final padding = switch (viewport.maxWidth) {
              >= 1200 => 32.0,
              >= 768 => 24.0,
              _ => 16.0,
            };
            return SingleChildScrollView(
              padding: EdgeInsets.all(padding),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: LayoutBuilder(
                    builder: (context, content) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 24,
                          runSpacing: 16,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'DemandSense Bus',
                                  style: text.titleMedium?.copyWith(
                                    color: AppColors.secondary,
                                  ),
                                ),
                                Text(
                                  'Admin ve Test Paneli',
                                  style: text.headlineMedium,
                                ),
                              ],
                            ),
                            Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 16,
                              runSpacing: 8,
                              children: [
                                Text(
                                  widget.user.displayName,
                                  style: text.titleMedium,
                                ),
                                OutlinedButton(
                                  onPressed: _signOutPending ? null : _signOut,
                                  child: const Text('Çıkış'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (_signOutPending) ...[
                          const SizedBox(height: 12),
                          _Confirmation(
                            title: 'Simülasyon sürerken çıkış',
                            detail: 'Çıkış yaparsanız işlem sunucuda devam edebilir. Çıkış işlemi simülasyonu iptal etmez.',
                            action: 'Çıkışı onayla',
                            onConfirm: widget.onSignOut,
                            onCancel: () =>
                                setState(() => _signOutPending = false),
                          ),
                        ],
                        const SizedBox(height: 24),
                        const Divider(),
                        const SizedBox(height: 24),
                        Text('Simülasyon paneli', style: text.headlineLarge),
                        const SizedBox(height: 8),
                        const Text(
                          'Sentetik kullanıcı senaryolarıyla pilot hattaki talep değişimini inceleyin.',
                        ),
                        const SizedBox(height: 24),
                        SimulationOverview(
                          result: state is SimulationSuccess
                              ? state.result
                              : null,
                        ),
                        const SizedBox(height: 24),
                        _SimulationWorkspace(
                          width: content.maxWidth,
                          config: SimulationConfigPanel(
                            onRun: widget.onRun == null ? null : _requestRun,
                            onSelectionChanged: _selectionChanged,
                            locked: _running,
                            blocked:
                                _rateLimit != null ||
                                confirmation != null ||
                                _signOutPending,
                            runNotice: unknown != null
                                ? 'Son belirsiz çalışma: ${unknown.scenario.label} · ${unknown.fixture.label}. Yeni bir çalıştırma için onay gerekir.'
                                : null,
                            confirmation: confirmation == null
                                ? null
                                : _Confirmation(
                                    title: 'Yeni simülasyonu onayla',
                                    detail:
                                        '${confirmation.scenario.label} · ${confirmation.fixture.label}. ${SimulationUnknown.retryNotice}',
                                    action: 'Onayla ve başlat',
                                    onConfirm: () => _confirmRun(confirmation),
                                    onCancel: () =>
                                        setState(() => _confirmation = null),
                                  ),
                          ),
                          result: SimulationResultPanel(
                            state: state,
                            retrySeconds: _retrySeconds,
                          ),
                        ),
                        if (state case SimulationSuccess(:final result)) ...[
                          const SizedBox(height: 24),
                          SimulationEventTable(
                            key: ValueKey(result.runId),
                            result: result,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Confirmation extends StatelessWidget {
  final String title;
  final String detail;
  final String action;
  final VoidCallback onConfirm;
  final VoidCallback onCancel;

  const _Confirmation({
    required this.title,
    required this.detail,
    required this.action,
    required this.onConfirm,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): onCancel},
      child: Semantics(
        container: true,
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: AppColors.background,
            border: Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: text.titleMedium),
                const SizedBox(height: 4),
                Text(detail, style: text.bodyMedium),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      autofocus: true,
                      onPressed: onCancel,
                      child: const Text('Vazgeç'),
                    ),
                    FilledButton(onPressed: onConfirm, child: Text(action)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SimulationWorkspace extends StatelessWidget {
  final double width;
  final Widget config;
  final Widget result;

  const _SimulationWorkspace({
    required this.width,
    required this.config,
    required this.result,
  });

  @override
  Widget build(BuildContext context) {
    const gap = 24.0;
    final twoColumns = width >= 900;
    final available = width - gap;
    final configWidth = twoColumns
        ? (available * 5 / 12).floorToDouble()
        : width;
    return Wrap(
      spacing: gap,
      runSpacing: gap,
      children: [
        SizedBox(width: configWidth, child: config),
        SizedBox(
          width: twoColumns ? available - configWidth : width,
          child: result,
        ),
      ],
    );
  }
}
