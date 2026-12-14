import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_colors.dart';
import '../models/simulation_result.dart';
import 'simulation_result_format.dart';

enum _EventFilter {
  all('Tümü'),
  accepted('Kabul edilen'),
  suppressed('Engellenen');

  const _EventFilter(this.label);
  final String label;
}

class SimulationEventTable extends StatefulWidget {
  final SimulationResult result;

  const SimulationEventTable({super.key, required this.result});

  @override
  State<SimulationEventTable> createState() => _SimulationEventTableState();
}

class _SimulationEventTableState extends State<SimulationEventTable> {
  final _scroll = ScrollController();
  _EventFilter _filter = _EventFilter.all;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant SimulationEventTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.result != widget.result) _filter = _EventFilter.all;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  KeyEventResult _scrollWithKeyboard(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || !_scroll.hasClients) {
      return KeyEventResult.ignored;
    }
    final delta = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -56.0,
      LogicalKeyboardKey.arrowRight => 56.0,
      _ => 0.0,
    };
    final position = _scroll.position;
    if (delta == 0 || position.maxScrollExtent == 0) {
      return KeyEventResult.ignored;
    }
    final next = (position.pixels + delta).clamp(0.0, position.maxScrollExtent);
    _scroll.jumpTo(next.toDouble());
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final accepted = widget.result.acceptedEvents;
    final suppressed = widget.result.suppressedEvents;
    final total = accepted.length + suppressed.length;
    final events = switch (_filter) {
      _EventFilter.all => [...accepted, ...suppressed],
      _EventFilter.accepted => accepted,
      _EventFilter.suppressed => suppressed,
    };
    final text = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Simülasyon olayları', style: text.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final filter in _EventFilter.values)
                  ChoiceChip(
                    label: Text(
                      '${filter.label} (${switch (filter) {
                        _EventFilter.all => total,
                        _EventFilter.accepted => accepted.length,
                        _EventFilter.suppressed => suppressed.length,
                      }})',
                    ),
                    selected: filter == _filter,
                    showCheckmark: true,
                    onSelected: (selected) {
                      if (selected) setState(() => _filter = filter);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (events.isEmpty)
              Text(
                total == 0
                    ? 'Bu çalıştırmada olay yok.'
                    : 'Bu filtreye uygun olay yok.',
              )
            else
              LayoutBuilder(
                builder: (context, constraints) {
                  const minimumWidth = 640.0;
                  final narrow = constraints.maxWidth < minimumWidth;
                  return Focus(
                    canRequestFocus: narrow,
                    onFocusChange: (focused) =>
                        setState(() => _focused = focused),
                    onKeyEvent: _scrollWithKeyboard,
                    child: Semantics(
                      key: const ValueKey('event-table-content'),
                      label: narrow
                          ? 'Olay tablosu, yatay kaydırılabilir'
                          : 'Olay tablosu',
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: _focused
                                ? AppColors.primary
                                : AppColors.border,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Scrollbar(
                          controller: _scroll,
                          thumbVisibility: narrow,
                          scrollbarOrientation: ScrollbarOrientation.bottom,
                          child: SingleChildScrollView(
                            controller: _scroll,
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: narrow
                                  ? minimumWidth
                                  : constraints.maxWidth,
                              child: DataTable(
                                columnSpacing: 24,
                                horizontalMargin: 16,
                                dataRowMaxHeight: double.infinity,
                                columns: const [
                                  DataColumn(
                                    label: Flexible(
                                      child: Text('Katılımcı no.'),
                                    ),
                                    numeric: true,
                                    columnWidth: FlexColumnWidth(1.2),
                                  ),
                                  DataColumn(
                                    label: Flexible(child: Text('Durum')),
                                    columnWidth: FlexColumnWidth(2.3),
                                  ),
                                  DataColumn(
                                    label: Flexible(child: Text('Puan')),
                                    numeric: true,
                                    columnWidth: FlexColumnWidth(1.2),
                                  ),
                                  DataColumn(
                                    label: Flexible(
                                      child: Text('Sunucu zamanı'),
                                    ),
                                    columnWidth: FlexColumnWidth(2.7),
                                  ),
                                ],
                                rows: [
                                  for (final event in events)
                                    DataRow(
                                      cells: [
                                        DataCell(
                                          Text('${event.participantNo}'),
                                        ),
                                        DataCell(
                                          Text(switch (event.status) {
                                            SimulationEventStatus.accepted =>
                                              'Kabul edildi',
                                            SimulationEventStatus
                                                .suppressedCooldown =>
                                              'Bekleme kuralıyla engellendi',
                                          }),
                                        ),
                                        DataCell(Text('${event.points}')),
                                        DataCell(
                                          Text(
                                            simulationTimestamp(
                                              event.serverTimestamp,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
