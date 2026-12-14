import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../models/simulation_result.dart';
import 'simulation_score_comparison.dart';

class SimulationResultView extends StatefulWidget {
  final SimulationResult result;

  const SimulationResultView({super.key, required this.result});

  @override
  State<SimulationResultView> createState() => _SimulationResultViewState();
}

class _SimulationResultViewState extends State<SimulationResultView> {
  Timer? _feedbackTimer;
  String? _feedback;
  int _copyRevision = 0;

  Future<void> _copyRunId() async {
    final revision = ++_copyRevision;
    _feedbackTimer?.cancel();
    if (_feedback != null) setState(() => _feedback = null);
    String message;
    try {
      await Clipboard.setData(ClipboardData(text: widget.result.runId));
      message = 'Run ID kopyalandı.';
    } on Exception {
      message = 'Run ID kopyalanamadı.';
    }
    if (!mounted || revision != _copyRevision) return;
    setState(() => _feedback = message);
    _feedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  @override
  void didUpdateWidget(covariant SimulationResultView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != widget.result) {
      _copyRevision++;
      _feedbackTimer?.cancel();
      _feedback = null;
    }
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final result = widget.result;
    final feedback = _feedback;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('Simülasyon sonucu', style: text.titleLarge),
                Semantics(
                  liveRegion: true,
                  child: const Chip(
                    avatar: Icon(
                      Icons.check_circle_outline,
                      size: 16,
                      color: AppColors.success,
                    ),
                    label: Text('Tamamlandı'),
                    backgroundColor: AppColors.quieterBackground,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              '${result.scenario.label} · ${result.fixture.label} · ${result.activeParticipantCount} etkin katılımcı',
              style: text.titleMedium,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                Text('Hat ID: ${result.lineId}'),
                Text('Durak ID: ${result.stopId}'),
                Text(
                  'Sentetik kullanıcı havuzu: ${result.syntheticUserPoolSize}',
                ),
                Text('Referans skor: ${result.baselineScore}'),
                Text('Referans dilim (slot): ${result.baselineSlot}'),
              ],
            ),
            const SizedBox(height: 12),
            Text('Run ID', style: text.titleMedium),
            Text(result.runId),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _copyRunId,
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('Run ID kopyala'),
              ),
            ),
            if (feedback != null)
              Semantics(liveRegion: true, child: Text(feedback)),
            const SizedBox(height: 12),
            SimulationScoreComparison(result: result),
          ],
        ),
      ),
    );
  }
}
