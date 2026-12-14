import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../models/simulation_result.dart';

class SimulationOverview extends StatelessWidget {
  final SimulationResult? result;

  const SimulationOverview({super.key, this.result});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const gap = 16.0;
    final completed = result;
    final metrics = [
      (
        'Pilot hat',
        completed == null || completed.lineId == 1
            ? '19K Kampüs / Merkez'
            : 'Hat ${completed.lineId}',
        completed == null
            ? 'Tanımlı test hattı · Hat 1 · Durak 101'
            : 'API sonucu · Hat ${completed.lineId} · Durak ${completed.stopId}',
      ),
      (
        'Sentetik kullanıcı havuzu',
        completed?.syntheticUserPoolSize.toString() ?? '20',
        completed == null ? 'Tanımlı test havuzu' : 'API sonucu',
      ),
      (
        'Etkin katılımcı',
        completed?.activeParticipantCount.toString() ?? '—',
        completed == null ? 'Gerçek sonuç geldiğinde gösterilir' : 'API sonucu',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = switch (constraints.maxWidth) {
          >= 880 => 3,
          >= 540 => 2,
          _ => 1,
        };
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final (title, value, detail) in metrics)
              SizedBox(
                width: width,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: text.titleMedium),
                        const SizedBox(height: 8),
                        Text(
                          value,
                          style: text.titleLarge?.copyWith(
                            color: AppColors.secondary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(detail, style: text.bodyMedium),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
