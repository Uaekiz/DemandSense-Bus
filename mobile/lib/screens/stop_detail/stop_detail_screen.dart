import 'package:material_ui/material_ui.dart';

import '../../core/dwell_timer.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../core/observed_future.dart';

import '../../models/bus_line.dart';
import '../../models/bus_stop.dart';
import '../../models/demand_result.dart';
import '../../models/interaction_event.dart';

import '../../services/demand_service.dart';

import '../../widgets/demand_card.dart';
import '../../widgets/error_view.dart';
import '../../widgets/empty_view.dart';
import '../../widgets/line_badge.dart';
import '../../widgets/loading_view.dart';

class StopDetailScreen extends StatefulWidget {
  final BusLine line;
  final BusStop stop;
  final DemandService demandService;
  final DwellTimer? dwellTimer;

  final ValueChanged<InteractionEvent> onViewCompleted;
  final VoidCallback onSessionExpired;

  final bool isMockMode;

  const StopDetailScreen({
    super.key,
    required this.line,
    required this.stop,
    required this.demandService,
    this.dwellTimer,
    required this.onViewCompleted,
    required this.onSessionExpired,
    this.isMockMode = false,
  });

  @override
  State<StopDetailScreen> createState() => _StopDetailScreenState();
}

class _StopDetailScreenState extends State<StopDetailScreen>
    with WidgetsBindingObserver {
  late final DwellTimer _dwellTimer;

  late Future<DemandResult> _demandFuture;

  bool _viewCompleted = false;

  @override
  void initState() {
    super.initState();
    _dwellTimer = widget.dwellTimer ?? DwellTimer();

    WidgetsBinding.instance.addObserver(this);

    final lifecycleState = WidgetsBinding.instance.lifecycleState;

    if (lifecycleState == null || lifecycleState == AppLifecycleState.resumed) {
      _dwellTimer.start();
    }

    _demandFuture = observedFuture(
      widget.demandService.getDemand(widget.line.id),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_viewCompleted) return;

    if (state == AppLifecycleState.resumed) {
      _dwellTimer.start();
    } else {
      _dwellTimer.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);

    _dwellTimer.pause();

    super.dispose();
  }

  void _completeView() {
    if (_viewCompleted) return;

    _viewCompleted = true;

    _dwellTimer.pause();

    final event = InteractionEvent.stopView(
      lineId: widget.line.id,
      stopId: widget.stop.id,
      dwellSeconds: _dwellTimer.elapsedSeconds,
    );

    widget.onViewCompleted(event);
  }

  void _refreshDemand() {
    setState(() {
      _demandFuture = observedFuture(
        widget.demandService.getDemand(widget.line.id),
      );
    });
  }

  Widget _buildStopHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, AppColors.secondary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: const Color(0x22FFFFFF),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.location_on_outlined,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Text(
                  'Durak bilgisi',
                  style: TextStyle(color: Color(0xFFD6EDE4), fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            widget.stop.name,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w700,
              height: 1.3,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Hat üzerindeki ${widget.stop.sequence}. durak',
            style: const TextStyle(color: Color(0xFFD6EDE4), fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildLineCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Bağlı olduğu hat',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                LineBadge(code: widget.line.code),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    widget.line.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDemandContent(AsyncSnapshot<DemandResult> snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: LoadingView(message: 'Talep durumu yükleniyor...'),
        ),
      );
    }

    if (snapshot.hasError) {
      final error = snapshot.error;

      final message = error is ApiException
          ? error.userMessage
          : 'Talep durumu alınamadı.';

      final isSessionError =
          error is ApiException && error.isAuthenticationError;

      return Card(
        child: ErrorView(
          title: 'Talep durumu alınamadı',
          message: message,
          onRetry: isSessionError ? widget.onSessionExpired : _refreshDemand,
        ),
      );
    }

    final result = snapshot.data;

    if (result == null) {
      return Card(
        child: EmptyView(
          title: 'Talep bilgisi bulunamadı',
          message: 'Şu anda gösterilecek talep bilgisi yok.',
          onRetry: _refreshDemand,
        ),
      );
    }

    return DemandCard(result: result);
  }

  Widget _buildInformationCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, color: AppColors.primary, size: 22),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Talep tahmini nasıl çalışır?',
                  style: TextStyle(
                    color: AppColors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Durak görüntüleme ve hat takip '
                  'etkileşimleri, göreceli talep '
                  'tahminine katkı sağlar.',
                  style: TextStyle(
                    color: AppColors.secondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _completeView();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Durak detayı'),
          actions: [
            IconButton(
              tooltip: 'Talep durumunu yenile',
              onPressed: _refreshDemand,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  _buildStopHeader(),

                  const SizedBox(height: 20),

                  _buildLineCard(),

                  const SizedBox(height: 20),

                  FutureBuilder<DemandResult>(
                    future: _demandFuture,
                    builder: (context, snapshot) {
                      return _buildDemandContent(snapshot);
                    },
                  ),

                  const SizedBox(height: 20),

                  _buildInformationCard(),

                  if (widget.isMockMode) ...[
                    const SizedBox(height: 24),
                    const Text(
                      'Demo modu · Örnek veriler',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
