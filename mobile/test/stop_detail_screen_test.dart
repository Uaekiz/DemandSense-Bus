import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/config/app_constants.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/theme/app_theme.dart';

import 'package:demandsense_bus/models/bus_line.dart';
import 'package:demandsense_bus/models/bus_stop.dart';
import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/screens/stop_detail/stop_detail_screen.dart';
import 'package:demandsense_bus/services/demand_service.dart';

class FakeDemandService implements DemandService {
  final DemandCategory category;
  final bool shouldFail;

  int requestCount = 0;

  FakeDemandService({
    this.category = DemandCategory.busier,
    this.shouldFail = false,
  });

  @override
  Future<DemandResult> getDemand(int lineId) async {
    requestCount++;

    if (shouldFail) {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Connection failed.',
      );
    }

    final now = DateTime.utc(2026, 11, 29, 12, 30);

    final hasBaseline = category != DemandCategory.insufficientData;

    return DemandResult(
      lineId: lineId,
      category: category,
      label: category.displayText,
      currentScore: 13,
      baselineScore: hasBaseline ? 10.0 : null,
      ratio: hasBaseline ? 1.3 : null,
      window: DemandWindow(
        start: now.subtract(const Duration(minutes: 15)),
        end: now,
      ),
      calculatedAt: now,
      disclaimer: 'Not a passenger count.',
    );
  }
}

const pilotStop = BusStop(
  id: 101,
  name: 'Mühendislik Fakültesi Durağı',
  sequence: 2,
);

const pilotLine = BusLine(
  id: 1,
  code: '19K',
  name: 'Kampüs / Merkez',
  stops: [pilotStop],
);

Widget buildTestApp({
  DemandService? demandService,
  ValueChanged<InteractionEvent>? onViewCompleted,
}) {
  final service = demandService ?? FakeDemandService();

  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(
      body: Builder(
        builder: (context) {
          return Center(
            child: FilledButton(
              onPressed: () {
                Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (context) {
                      return StopDetailScreen(
                        line: pilotLine,
                        stop: pilotStop,
                        demandService: service,
                        onViewCompleted: onViewCompleted ?? (_) {},
                        onSessionExpired: () {},
                        isMockMode: true,
                      );
                    },
                  ),
                );
              },
              child: const Text('Open stop'),
            ),
          );
        },
      ),
    ),
  );
}

Future<void> openStop(
  WidgetTester tester, {
  DemandService? demandService,
  ValueChanged<InteractionEvent>? onViewCompleted,
}) async {
  await tester.pumpWidget(
    buildTestApp(
      demandService: demandService,
      onViewCompleted: onViewCompleted,
    ),
  );

  await tester.tap(find.text('Open stop'));

  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Displays stop and selected line details', (tester) async {
    await openStop(tester);

    expect(find.text('Durak detayı'), findsOneWidget);

    expect(find.text('Mühendislik Fakültesi Durağı'), findsOneWidget);

    expect(find.text('Hat üzerindeki 2. durak'), findsOneWidget);

    expect(find.text('19K'), findsOneWidget);

    expect(find.text('Kampüs / Merkez'), findsOneWidget);
  });

  testWidgets('Displays demand category and disclaimer', (tester) async {
    await openStop(tester);

    await tester.scrollUntilVisible(
      find.text(AppConstants.demandDisclaimer),
      150,
    );

    expect(find.text('Normalden yoğun'), findsOneWidget);

    expect(find.text(AppConstants.demandDisclaimer), findsOneWidget);
  });

  testWidgets('Displays insufficient reference data', (tester) async {
    await openStop(
      tester,
      demandService: FakeDemandService(
        category: DemandCategory.insufficientData,
      ),
    );

    await tester.scrollUntilVisible(find.text('Yetersiz referans verisi'), 150);

    expect(find.text('Yetersiz referans verisi'), findsOneWidget);
  });

  testWidgets('Refreshes demand information', (tester) async {
    final service = FakeDemandService();

    await openStop(tester, demandService: service);

    expect(service.requestCount, 1);

    await tester.tap(find.byTooltip('Talep durumunu yenile'));

    await tester.pumpAndSettle();

    expect(service.requestCount, 2);
  });

  testWidgets('Demand failure preserves stop details', (tester) async {
    await openStop(tester, demandService: FakeDemandService(shouldFail: true));

    expect(find.text('Mühendislik Fakültesi Durağı'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Talep durumu alınamadı'),
      150,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    expect(find.text('Talep durumu alınamadı'), findsOneWidget);
  });

  testWidgets('Creates exactly one stop view event on exit', (tester) async {
    final events = <InteractionEvent>[];

    await openStop(tester, onViewCompleted: events.add);

    expect(events, isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(events.length, 1);

    final event = events.single;

    expect(event.eventType, EventType.stopView);
    expect(event.lineId, 1);
    expect(event.stopId, 101);
    expect(event.dwellSeconds, isNotNull);

    expect(event.dwellSeconds!, greaterThanOrEqualTo(0));

    expect(find.text('Open stop'), findsOneWidget);
  });

  testWidgets('Does not complete event during refresh', (tester) async {
    final events = <InteractionEvent>[];

    await openStop(tester, onViewCompleted: events.add);

    await tester.tap(find.byTooltip('Talep durumunu yenile'));

    await tester.pumpAndSettle();

    expect(events, isEmpty);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(events.length, 1);
  });

  testWidgets('Each stop visit creates a separate event', (tester) async {
    final events = <InteractionEvent>[];

    await openStop(tester, onViewCompleted: events.add);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open stop'));
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(events.length, 2);

    expect(events.every((event) => event.stopId == 101), isTrue);
  });
}
