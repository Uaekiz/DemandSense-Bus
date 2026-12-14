import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../models/simulation_run_state.dart';
import 'simulation_result_view.dart';

class SimulationResultPanel extends StatelessWidget {
  final SimulationRunState state;
  final int? retrySeconds;

  const SimulationResultPanel({
    super.key,
    required this.state,
    this.retrySeconds,
  });

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      SimulationIdle() => _status(
        context,
        'Henüz gerçek sonuç yok.',
        'Tamamlanan simülasyonun sonucu burada görüntülenir.',
        Icons.bar_chart_outlined,
      ),
      SimulationRunning(:final scenario, :final fixture) => _status(
        context,
        'Simülasyon gerçekleştiriliyor',
        '${scenario.label} · ${fixture.label}',
        null,
        nextStep: 'İşlem sunucuda yürütülüyor. Sonuç doğrulandığında burada gösterilecek.',
      ),
      SimulationSuccess(:final result) => SimulationResultView(
        key: ValueKey(result.runId),
        result: result,
      ),
      SimulationFailure(:final title, :final message, :final nextStep) =>
        _status(
          context,
          title,
          message,
          Icons.info_outline,
          nextStep: nextStep,
        ),
      SimulationUnknown(:final reason) => _status(
        context,
        'Sonuç belirsiz',
        '$reason ${SimulationUnknown.message}',
        Icons.warning_amber_rounded,
        nextStep: 'Yeni bir çalışma başlatmak için gönderimi ayrıca onaylayın.',
      ),
    };
  }

  Widget _status(
    BuildContext context,
    String title,
    String detail,
    IconData? icon, {
    String? nextStep,
  }) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Simülasyon sonucu', style: text.titleLarge),
            const SizedBox(height: 24),
            if (icon == null)
              const LinearProgressIndicator(
                semanticsLabel: 'Simülasyon gerçekleştiriliyor',
              )
            else
              Align(
                alignment: Alignment.centerLeft,
                child: Icon(icon, size: 32, color: AppColors.secondary),
              ),
            const SizedBox(height: 12),
            Semantics(
              container: true,
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: text.titleMedium),
                  const SizedBox(height: 4),
                  Text(detail, style: text.bodyMedium),
                  if (nextStep != null) ...[
                    const SizedBox(height: 8),
                    Text(nextStep, style: text.bodyMedium),
                  ],
                ],
              ),
            ),
            if (retrySeconds case final seconds?) ...[
              const SizedBox(height: 8),
              Text('Kalan bekleme: $seconds saniye', style: text.bodyMedium),
            ],
          ],
        ),
      ),
    );
  }
}
