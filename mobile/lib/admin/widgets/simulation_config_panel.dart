import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../models/simulation_selection.dart';

class SimulationConfigPanel extends StatefulWidget {
  final void Function(SimulationScenario, SimulationFixture)? onRun;
  final VoidCallback? onSelectionChanged;
  final bool locked;
  final bool blocked;
  final String? runNotice;
  final Widget? confirmation;

  const SimulationConfigPanel({
    super.key,
    this.onRun,
    this.onSelectionChanged,
    this.locked = false,
    this.blocked = false,
    this.runNotice,
    this.confirmation,
  });

  @override
  State<SimulationConfigPanel> createState() => _SimulationConfigPanelState();
}

class _SimulationConfigPanelState extends State<SimulationConfigPanel> {
  SimulationScenario? _scenario;
  SimulationFixture? _fixture;

  bool get _isComplete => _scenario != null && _fixture != null;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final onRun = widget.onRun;
    final scenario = _scenario;
    final notice = widget.runNotice;
    final confirmation = widget.confirmation;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Senaryo yapılandırması', style: text.titleLarge),
            const SizedBox(height: 16),
            Text('Senaryo', style: text.titleMedium),
            RadioGroup<SimulationScenario>(
              groupValue: scenario,
              onChanged: (value) {
                if (widget.locked || value == _scenario) return;
                setState(() => _scenario = value);
                widget.onSelectionChanged?.call();
              },
              child: Column(
                children: [
                  for (final option in SimulationScenario.values)
                    RadioListTile<SimulationScenario>(
                      value: option,
                      enabled: !widget.locked,
                      activeColor: AppColors.primary,
                      selectedTileColor: AppColors.primaryLight,
                      selected: option == scenario,
                      contentPadding: EdgeInsets.zero,
                      title: Text(option.label),
                      subtitle: Text(
                        '${option.participantCount} beklenen katılımcı',
                      ),
                    ),
                ],
              ),
            ),
            const Divider(),
            const SizedBox(height: 8),
            Text('Test profili', style: text.titleMedium),
            RadioGroup<SimulationFixture>(
              groupValue: _fixture,
              onChanged: (value) {
                if (widget.locked || value == _fixture) return;
                setState(() => _fixture = value);
                widget.onSelectionChanged?.call();
              },
              child: Column(
                children: [
                  for (final option in SimulationFixture.values)
                    RadioListTile<SimulationFixture>(
                      value: option,
                      enabled: !widget.locked,
                      activeColor: AppColors.primary,
                      selectedTileColor: AppColors.primaryLight,
                      selected: option == _fixture,
                      contentPadding: EdgeInsets.zero,
                      title: Text(option.label),
                    ),
                ],
              ),
            ),
            if (scenario != null) ...[
              const SizedBox(height: 8),
              Text('Beklenen katılımcı: ${scenario.participantCount}'),
            ],
            const SizedBox(height: 16),
            if (notice != null) ...[
              Text(notice, style: text.bodyMedium),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed:
                  _isComplete &&
                      onRun != null &&
                      !widget.locked &&
                      !widget.blocked
                  ? () => onRun(_scenario!, _fixture!)
                  : null,
              child: const Text('Simülasyonu başlat'),
            ),
            if (confirmation != null) ...[
              const SizedBox(height: 12),
              confirmation,
            ],
            if (onRun == null) ...[
              const SizedBox(height: 8),
              Text(
                'Simülasyon API bağlantısı tamamlandığında çalıştırma açılacak.',
                style: text.bodyMedium,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
