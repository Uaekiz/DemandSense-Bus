import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../models/simulation_result.dart';
import 'simulation_result_format.dart';

class SimulationScoreComparison extends StatelessWidget {
  final SimulationResult result;

  const SimulationScoreComparison({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final width = constraints.maxWidth >= 470
                ? (constraints.maxWidth - gap) / 2
                : constraints.maxWidth;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                SizedBox(
                  width: width,
                  child: _SnapshotCard(
                    title: 'Simülasyon öncesi',
                    snapshot: result.before,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _SnapshotCard(
                    title: 'Simülasyon sonrası',
                    snapshot: result.after,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        _ScoreChart(
          before: result.before.currentScore,
          after: result.after.currentScore,
          baseline: result.baselineScore,
        ),
      ],
    );
  }
}

class _SnapshotCard extends StatelessWidget {
  final String title;
  final SimulationDemandSnapshot snapshot;

  const _SnapshotCard({required this.title, required this.snapshot});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (label, background) = switch (snapshot.category) {
      SimulationDemandCategory.quieter => (
        'QUIETER · Daha sakin',
        AppColors.quieterBackground,
      ),
      SimulationDemandCategory.normal => (
        'NORMAL · Normal',
        AppColors.normalBackground,
      ),
      SimulationDemandCategory.busier => (
        'BUSIER · Daha yoğun',
        AppColors.busierBackground,
      ),
      SimulationDemandCategory.insufficientData => (
        'INSUFFICIENT_DATA · Yetersiz veri',
        AppColors.insufficientDataBackground,
      ),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: text.titleMedium),
            const SizedBox(height: 8),
            Text('Skor: ${snapshot.currentScore}', style: text.titleLarge),
            Text('Oran: ${snapshot.ratio}'),
            const SizedBox(height: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Text(label, style: text.bodyMedium),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Hesaplanma zamanı: ${simulationTimestamp(snapshot.calculatedAt)}',
            ),
          ],
        ),
      ),
    );
  }
}

class _ScoreChart extends StatelessWidget {
  final int before;
  final int after;
  final double baseline;

  const _ScoreChart({
    required this.before,
    required this.after,
    required this.baseline,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final maximum = math.max(baseline, math.max(before, after).toDouble());
    final scale = maximum > 0 ? maximum : 1.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Skor karşılaştırması', style: text.titleMedium),
        const SizedBox(height: 8),
        Semantics(
          label:
              'Skor karşılaştırması. Sıfırdan $maximum değerine ortak ölçek. Önce: $before. Sonra: $after. Referans skor: $baseline.',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 4,
                children: [Text('Önce: $before'), Text('Sonra: $after')],
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, constraints) {
                  final extent = math.max(0.0, constraints.maxWidth - 2);
                  return SizedBox(
                    height: 40,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: [
                              SizedBox(
                                width: extent,
                                child: _ScoreBar(
                                  fraction: before / scale,
                                  color: AppColors.secondary,
                                  barKey: const ValueKey('before-score-bar'),
                                ),
                              ),
                              SizedBox(
                                width: extent,
                                child: _ScoreBar(
                                  fraction: after / scale,
                                  color: AppColors.primary,
                                  barKey: const ValueKey('after-score-bar'),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Positioned(
                          left: 0,
                          top: 0,
                          bottom: 0,
                          child: SizedBox(
                            width: 1,
                            child: ColoredBox(color: AppColors.textSecondary),
                          ),
                        ),
                        Positioned(
                          left: extent * (baseline / scale),
                          top: 0,
                          bottom: 0,
                          child: const SizedBox(
                            key: ValueKey('baseline-reference'),
                            width: 2,
                            child: ColoredBox(color: AppColors.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('0'),
                  Flexible(child: Text('$maximum', textAlign: TextAlign.end)),
                ],
              ),
              const SizedBox(height: 4),
              Text('Referans çizgisi: $baseline', style: text.bodyMedium),
            ],
          ),
        ),
      ],
    );
  }
}

class _ScoreBar extends StatelessWidget {
  final double fraction;
  final Color color;
  final Key barKey;

  const _ScoreBar({
    required this.fraction,
    required this.color,
    required this.barKey,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 12,
      child: ColoredBox(
        color: AppColors.primaryLight,
        child: FractionallySizedBox(
          widthFactor: fraction,
          alignment: Alignment.centerLeft,
          child: ColoredBox(key: barKey, color: color),
        ),
      ),
    );
  }
}
