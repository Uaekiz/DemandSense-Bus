import 'package:material_ui/material_ui.dart';

import '../core/theme/app_colors.dart';
import '../models/demand_result.dart';

class DemandIndicator extends StatelessWidget {
  final DemandCategory category;

  const DemandIndicator({super.key, required this.category});

  Color get _foregroundColor {
    switch (category) {
      case DemandCategory.quieter:
        return AppColors.quieter;
      case DemandCategory.normal:
        return AppColors.normal;
      case DemandCategory.busier:
        return AppColors.busier;
      case DemandCategory.insufficientData:
      case DemandCategory.unknown:
        return AppColors.insufficientData;
    }
  }

  Color get _backgroundColor {
    switch (category) {
      case DemandCategory.quieter:
        return AppColors.quieterBackground;
      case DemandCategory.normal:
        return AppColors.normalBackground;
      case DemandCategory.busier:
        return AppColors.busierBackground;
      case DemandCategory.insufficientData:
      case DemandCategory.unknown:
        return AppColors.insufficientDataBackground;
    }
  }

  IconData get _icon {
    switch (category) {
      case DemandCategory.quieter:
        return Icons.trending_down_rounded;
      case DemandCategory.normal:
        return Icons.trending_flat_rounded;
      case DemandCategory.busier:
        return Icons.trending_up_rounded;
      case DemandCategory.insufficientData:
      case DemandCategory.unknown:
        return Icons.info_outline_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Talep durumu: ${category.displayText}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _backgroundColor,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_icon, color: _foregroundColor, size: 21),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                category.displayText,
                style: TextStyle(
                  color: _foregroundColor,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
