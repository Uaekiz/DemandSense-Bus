import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/dwell_timer.dart';
import 'package:demandsense_bus/core/theme/app_theme.dart';

import 'package:demandsense_bus/models/bus_line.dart';
import 'package:demandsense_bus/models/bus_stop.dart';
import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/screens/stop_detail/stop_detail_screen.dart';
import 'package:demandsense_bus/services/demand_service.dart';

class FakeDemandService implements DemandService {
  @override
  Future<DemandResult> getDemand(int lineId) async {
    final now = DateTime.utc(2026, 11, 29, 12);

    return DemandResult(
      lineId: lineId,
      category: DemandCategory.normal,
      label: 'Normal',
      currentScore: 10,
      baselineScore: 10,
      ratio: 1.0,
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

Future<void> openStop(
  WidgetTester tester, {
  required DwellTimer timer,
  required List<InteractionEvent> events,
}) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

  addTearDown(() {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  await tester.pumpWidget(
    MaterialApp(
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
                          demandService: FakeDemandService(),
                          dwellTimer: timer,
                          onViewCompleted: events.add,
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
    ),
  );

  await tester.tap(find.text('Open stop'));

  await tester.pumpAndSettle();

  expect(find.text('Durak detayı'), findsOneWidget);
}

void main() {
  late Duration now;
  late DwellTimer timer;
  late List<InteractionEvent> events;

  setUp(() {
    now = Duration.zero;

    timer = DwellTimer(now: () => now);

    events = [];
  });

  testWidgets('Measures exact foreground viewing duration', (tester) async {
    await openStop(tester, timer: timer, events: events);

    now += const Duration(milliseconds: 4200);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(events.length, 1);

    expect(events.single.dwellSeconds, 4.2);
  });

  testWidgets('Excludes background duration', (tester) async {
    await openStop(tester, timer: timer, events: events);

    now += const Duration(seconds: 4);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);

    expect(timer.isRunning, isFalse);

    now += const Duration(seconds: 10);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    expect(timer.isRunning, isTrue);

    now += const Duration(seconds: 3);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(events.length, 1);

    expect(events.single.dwellSeconds, 7.0);
  });

  testWidgets('Reports viewing duration below threshold', (tester) async {
    await openStop(tester, timer: timer, events: events);

    now += const Duration(milliseconds: 2900);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(events.length, 1);

    expect(events.single.dwellSeconds, 2.9);
  });

  testWidgets('Reports exact three second threshold', (tester) async {
    await openStop(tester, timer: timer, events: events);

    now += const Duration(seconds: 3);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(events.length, 1);

    expect(events.single.dwellSeconds, 3.0);
  });

  testWidgets('Lifecycle transitions do not submit events', (tester) async {
    await openStop(tester, timer: timer, events: events);

    now += const Duration(seconds: 2);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);

    expect(events, isEmpty);
    expect(timer.isRunning, isFalse);

    now += const Duration(seconds: 5);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    expect(events, isEmpty);

    now += const Duration(seconds: 2);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(events.length, 1);
    expect(events.single.dwellSeconds, 4.0);
  });
}
