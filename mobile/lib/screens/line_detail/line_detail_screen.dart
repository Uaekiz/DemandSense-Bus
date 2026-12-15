import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/network/api_exception.dart';
import '../../core/tracking_cooldown.dart';
import '../../core/theme/app_colors.dart';
import '../../core/observed_future.dart';
import '../../models/bus_line.dart';
import '../../models/bus_stop.dart';
import '../../models/demand_result.dart';
import '../../services/demand_service.dart';
import '../../services/transit_service.dart';
import '../../widgets/demand_card.dart';
import '../../widgets/empty_view.dart';
import '../../widgets/error_view.dart';
import '../../widgets/line_badge.dart';
import '../../widgets/loading_view.dart';
import '../../widgets/stop_list_tile.dart';

class LineDetailScreen extends StatefulWidget {
  final BusLine line;
  final TransitService transitService;
  final DemandService demandService;

  final Future<void> Function(BuildContext context, BusLine line, BusStop stop)
  onStopSelected;

  final Future<DateTime?> Function(BuildContext context, BusLine line)
  onTrackLine;

  final Future<DateTime?> Function()? loadTrackingCooldown;
  final DateTime Function()? now;

  final VoidCallback onSessionExpired;
  final bool isMockMode;

  const LineDetailScreen({
    super.key,
    required this.line,
    required this.transitService,
    required this.demandService,
    required this.onStopSelected,
    required this.onTrackLine,
    this.loadTrackingCooldown,
    this.now,
    required this.onSessionExpired,
    this.isMockMode = false,
  });

  @override
  State<LineDetailScreen> createState() => _LineDetailScreenState();
}

class _LineDetailScreenState extends State<LineDetailScreen> {
  late Future<BusLine> _lineFuture;
  late Future<DemandResult> _demandFuture;

  bool _isTracking = false;

  bool _isOpeningStop = false;
  DateTime? _trackingCooldownUntil;

  Timer? _trackingCooldownTimer;

  bool _isLoadingTrackingCooldown = false;

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  bool get _hasTrackingCooldown {
    return TrackingCooldown.isActive(
      until: _trackingCooldownUntil,
      now: _now(),
    );
  }

  bool get _isInteractionBusy => _isTracking || _isOpeningStop;

  @override
  void initState() {
    super.initState();

    _lineFuture = observedFuture(
      widget.transitService.getLineDetail(widget.line.id),
    );

    _demandFuture = observedFuture(
      widget.demandService.getDemand(widget.line.id),
    );
    unawaited(_loadTrackingCooldown());
  }

  Future<void> _loadTrackingCooldown() async {
    final loader = widget.loadTrackingCooldown;

    if (loader == null) return;

    setState(() {
      _isLoadingTrackingCooldown = true;
    });

    try {
      final until = await loader();

      if (!mounted) return;

      _applyTrackingCooldown(until);
    } catch (_) {
      // A storage failure must not prevent normal interaction.
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingTrackingCooldown = false;
        });
      }
    }
  }

  void _applyTrackingCooldown(DateTime? until) {
    _trackingCooldownTimer?.cancel();

    if (!mounted) return;

    final remaining = TrackingCooldown.remaining(until: until, now: _now());

    setState(() {
      _trackingCooldownUntil = remaining > Duration.zero ? until : null;
    });

    if (remaining <= Duration.zero) return;

    _trackingCooldownTimer = Timer(remaining, () {
      if (!mounted) return;

      _applyTrackingCooldown(_trackingCooldownUntil);
    });
  }

  @override
  void dispose() {
    _trackingCooldownTimer?.cancel();
    super.dispose();
  }

  void _refreshAll() {
    setState(() {
      _lineFuture = observedFuture(
        widget.transitService.getLineDetail(widget.line.id),
      );

      _demandFuture = observedFuture(
        widget.demandService.getDemand(widget.line.id),
      );
    });
  }

  void _refreshDemand() {
    setState(() {
      _demandFuture = observedFuture(
        widget.demandService.getDemand(widget.line.id),
      );
    });
  }

  Widget _buildHeader(BusLine line) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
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
              LineBadge(code: line.code),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pilot otobüs hattı',
                      style: TextStyle(color: Color(0xFFD6EDE4), fontSize: 12),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      line.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: Colors.white,
                size: 19,
              ),
              const SizedBox(width: 8),
              Text(
                '${line.stops.length} durak',
                style: const TextStyle(color: Color(0xFFD6EDE4), fontSize: 13),
              ),
            ],
          ),
        ],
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

  Future<void> _trackLine(BusLine line) async {
    if (_isInteractionBusy ||
        _isLoadingTrackingCooldown ||
        _hasTrackingCooldown) {
      return;
    }

    setState(() {
      _isTracking = true;
    });

    try {
      final until = await widget.onTrackLine(context, line);

      if (mounted && until != null) {
        _applyTrackingCooldown(until);
      }

      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      _refreshDemand();
    } on ApiException catch (error) {
      if (!mounted) return;

      if (error.isAuthenticationError) {
        widget.onSessionExpired();
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.userMessage)));
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('İşlem gerçekleştirilemedi.')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isTracking = false;
        });
      }
    }
  }

  Future<void> _openStop(BusLine line, BusStop stop) async {
    if (_isInteractionBusy) return;

    setState(() {
      _isOpeningStop = true;
    });

    try {
      await widget.onStopSelected(context, line, stop);

      if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
        return;
      }

      _refreshDemand();
    } on ApiException catch (error) {
      if (!mounted) return;

      if (error.isAuthenticationError) {
        widget.onSessionExpired();
        return;
      }

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.userMessage)));
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Durak işlemi gerçekleştirilemedi.')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isOpeningStop = false;
        });
      }
    }
  }

  Widget _buildStops(BusLine line) {
    final stops = [...line.stops]
      ..sort((a, b) => a.sequence.compareTo(b.sequence));

    if (stops.isEmpty) {
      return const Card(
        child: EmptyView(
          title: 'Durak bulunamadı',
          message: 'Bu hatta ait durak bilgisi bulunmuyor.',
          icon: Icons.location_off_outlined,
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Column(
          children: [
            for (var index = 0; index < stops.length; index++)
              StopListTile(
                stop: stops[index],
                isFirst: index == 0,
                isLast: index == stops.length - 1,
                onTap: _isInteractionBusy
                    ? null
                    : () => _openStop(line, stops[index]),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildLineContent(
    AsyncSnapshot<BusLine> snapshot,
    Widget demandContent,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const LoadingView(message: 'Hat detayları yükleniyor...');
    }

    if (snapshot.hasError) {
      final error = snapshot.error;

      final message = error is ApiException
          ? error.userMessage
          : 'Hat detayları alınamadı.';

      final isSessionError =
          error is ApiException && error.isAuthenticationError;

      return ErrorView(
        message: message,
        onRetry: isSessionError ? widget.onSessionExpired : _refreshAll,
      );
    }

    final line = snapshot.data;

    if (line == null) {
      return EmptyView(
        title: 'Hat bulunamadı',
        message: 'Hat detayları mevcut değil.',
        onRetry: _refreshAll,
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        _buildHeader(line),
        const SizedBox(height: 20),

        demandContent,

        const SizedBox(height: 16),
        FilledButton.icon(
          key: const Key('track_line_button'),
          onPressed:
              _isInteractionBusy ||
                  _isLoadingTrackingCooldown ||
                  _hasTrackingCooldown
              ? null
              : () => _trackLine(line),
          icon: _isTracking
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : Icon(
                  _hasTrackingCooldown
                      ? Icons.check_circle_outline
                      : Icons.navigation_outlined,
                ),
          label: Text(
            _isTracking
                ? 'İşleniyor...'
                : _hasTrackingCooldown
                ? 'Takip isteği kaydedildi'
                : 'Hattı takip et',
          ),
        ),

        const SizedBox(height: 28),

        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text('Duraklar', style: Theme.of(context).textTheme.titleLarge),
              Text(
                '${line.stops.length} durak',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 14),
        _buildStops(line),

        if (widget.isMockMode) ...[
          const SizedBox(height: 24),
          const Text(
            'Demo modu · Örnek veriler',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hat detayı'),
        actions: [
          IconButton(
            tooltip: 'Hat detayını yenile',
            onPressed: _isInteractionBusy ? null : _refreshAll,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: FutureBuilder<DemandResult>(
              future: _demandFuture,
              builder: (context, demandSnapshot) {
                return FutureBuilder<BusLine>(
                  future: _lineFuture,
                  builder: (context, lineSnapshot) {
                    return _buildLineContent(
                      lineSnapshot,
                      _buildDemandContent(demandSnapshot),
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
