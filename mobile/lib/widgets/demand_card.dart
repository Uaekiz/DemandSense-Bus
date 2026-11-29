import 'package:material_ui/material_ui.dart';

import '../core/config/app_constants.dart';
import '../core/theme/app_colors.dart';
import '../models/demand_result.dart';
import 'demand_indicator.dart';

class DemandCard extends StatelessWidget {
  final DemandResult result;

  const DemandCard({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Güncel talep durumu', style: textTheme.titleMedium),
            const SizedBox(height: 16),
            DemandIndicator(category: result.category),
            const SizedBox(height: 12),
            const Text(
              'Son 15 dakikadaki uygulama içi ilgiye göre.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 12),
            const Divider(),
            const SizedBox(height: 8),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: AppColors.textSecondary,
                  size: 18,
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    AppConstants.demandDisclaimer,
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 12,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
