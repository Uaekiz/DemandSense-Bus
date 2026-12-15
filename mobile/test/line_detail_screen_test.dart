import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/config/app_constants.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/theme/app_theme.dart';

import 'package:demandsense_bus/models/bus_line.dart';
import 'package:demandsense_bus/models/bus_stop.dart';
import 'package:demandsense_bus/models/demand_result.dart';

import 'package:demandsense_bus/screens/line_detail/line_detail_screen.dart';
import 'package:demandsense_bus/services/transit_service.dart';
import 'package:demandsense_bus/services/demand_service.dart';

class FakeTransitService implements TransitService {
  final bool shouldFail;

  FakeTransitService({this.shouldFail = false});

  static const pilotLine = BusLine(
    id: 1,
    code: '19K',
    name: 'Kampüs / Merkez',
    stops: [
      BusStop(id: 101, name: 'Mühendislik Fakültesi Durağı', sequence: 1),
    ],
  );

  @override
  Future<List<BusLine>> getLines() async {
    return [pilotLine];
  }

  @override
  Future<BusLine> getLineDetail(int lineId) async {
    if (shouldFail) {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Connection failed.',
      );
    }

    return pilotLine;
  }
}

class FakeDemandService implements DemandService {
  final DemandCategory category;
  final bool shouldFail;

  FakeDemandService({
    this.category = DemandCategory.busier,
    this.shouldFail = false,
  });

  @override
  Future<DemandResult> getDemand(int lineId) async {
    if (shouldFail) {
      throw const ApiException(
        code: 'NETWORK_ERROR',
        message: 'Connection failed.',
      );
    }

    final now = DateTime.utc(2026, 11, 29, 12, 30);

    return DemandResult(
      lineId: lineId,
      category: category,
      label: category.displayText,
      currentScore: 13,
      baselineScore: category == DemandCategory.insufficientData ? null : 10.0,
      ratio: category == DemandCategory.insufficientData ? null : 1.3,
      window: DemandWindow(
        start: now.subtract(const Duration(minutes: 15)),
        end: now,
      ),
      calculatedAt: now,
      disclaimer: 'Not a passenger count.',
    );
  }
}

Widget buildScreen({
  TransitService? transitService,
  DemandService? demandService,
  ValueChanged<BusStop>? onStopSelected,
  VoidCallback? onTrackLine,
  Future<DateTime?> Function()? trackingAction,
  Future<DateTime?> Function()? loadTrackingCooldown,
  DateTime Function()? now,
}) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: LineDetailScreen(
      line: FakeTransitService.pilotLine,
      transitService: transitService ?? FakeTransitService(),
      demandService: demandService ?? FakeDemandService(),
      onStopSelected: (_, _, stop) async {
        onStopSelected?.call(stop);
      },
      onTrackLine: (_, _) async {
        onTrackLine?.call();

        if (trackingAction != null) {
          return await trackingAction();
        }

        return null;
      },
      loadTrackingCooldown: loadTrackingCooldown,
      now: now,
      onSessionExpired: () {},
      isMockMode: true,
    ),
  );
}

void main() {
  testWidgets('Displays line and demand details', (tester) async {
    await tester.pumpWidget(buildScreen());
    await tester.pumpAndSettle();

    expect(find.text('19K'), findsOneWidget);
    expect(find.text('Kampüs / Merkez'), findsOneWidget);
    expect(find.text('Normalden yoğun'), findsOneWidget);

    expect(find.text(AppConstants.demandDisclaimer), findsOneWidget);
  });

  testWidgets('Displays insufficient reference data', (tester) async {
    await tester.pumpWidget(
      buildScreen(
        demandService: FakeDemandService(
          category: DemandCategory.insufficientData,
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Yetersiz referans verisi'), findsOneWidget);
  });

  testWidgets('Displays line request error', (tester) async {
    await tester.pumpWidget(
      buildScreen(transitService: FakeTransitService(shouldFail: true)),
    );

    await tester.pumpAndSettle();

    expect(find.text('Bir sorun oluştu'), findsOneWidget);

    expect(find.text('Tekrar dene'), findsOneWidget);
  });

  testWidgets('Demand error does not hide line details', (tester) async {
    await tester.pumpWidget(
      buildScreen(demandService: FakeDemandService(shouldFail: true)),
    );

    await tester.pumpAndSettle();

    expect(find.text('19K'), findsOneWidget);

    expect(find.text('Talep durumu alınamadı'), findsOneWidget);
  });

  testWidgets('Selects the correct bus stop', (tester) async {
    BusStop? selectedStop;

    await tester.pumpWidget(
      buildScreen(
        onStopSelected: (stop) {
          selectedStop = stop;
        },
      ),
    );

    await tester.pumpAndSettle();

    final stopTile = find.byKey(const ValueKey('stop_tile_101'));

    await tester.scrollUntilVisible(stopTile, 200);

    await tester.tap(stopTile);
    await tester.pumpAndSettle();

    expect(selectedStop?.id, 101);
  });

  testWidgets('Calls line tracking action', (tester) async {
    var trackingCalled = false;

    await tester.pumpWidget(
      buildScreen(
        onTrackLine: () {
          trackingCalled = true;
        },
      ),
    );

    await tester.pumpAndSettle();

    final button = find.byKey(const Key('track_line_button'));

    await tester.scrollUntilVisible(button, 200);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(trackingCalled, isTrue);
  });

  testWidgets('Accepted tracking disables button until cooldown expires', (
    tester,
  ) async {
    final startedAt = tester.binding.clock.now();

    await tester.pumpWidget(
      buildScreen(
        now: () => tester.binding.clock.now(),
        trackingAction: () async {
          return startedAt.add(const Duration(minutes: 15));
        },
      ),
    );

    await tester.pumpAndSettle();

    final button = find.byKey(const Key('track_line_button'));

    await tester.scrollUntilVisible(button, 200);

    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('Takip isteği kaydedildi'), findsOneWidget);

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    final deadline = startedAt.add(const Duration(minutes: 15));

    final remaining = deadline.difference(tester.binding.clock.now());

    await tester.pump(remaining - const Duration(seconds: 1));

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    expect(find.text('Hattı takip et'), findsOneWidget);

    expect(find.text('Takip isteği kaydedildi'), findsNothing);
  });

  testWidgets('Stored active cooldown disables tracking on screen entry', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildScreen(
        now: () => tester.binding.clock.now(),
        loadTrackingCooldown: () async {
          return tester.binding.clock.now().add(const Duration(minutes: 10));
        },
      ),
    );

    await tester.pumpAndSettle();

    final button = find.byKey(const Key('track_line_button'));

    await tester.scrollUntilVisible(button, 200);

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    expect(find.text('Takip isteği kaydedildi'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('Expired stored cooldown leaves tracking enabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildScreen(
        now: () => tester.binding.clock.now(),
        loadTrackingCooldown: () async {
          return tester.binding.clock.now().subtract(
            const Duration(seconds: 1),
          );
        },
      ),
    );

    await tester.pumpAndSettle();

    final button = find.byKey(const Key('track_line_button'));

    await tester.scrollUntilVisible(button, 200);

    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    expect(find.text('Hattı takip et'), findsOneWidget);
  });

  testWidgets('Failed tracking without deadline leaves button enabled', (
    tester,
  ) async {
    await tester.pumpWidget(buildScreen(trackingAction: () async => null));

    await tester.pumpAndSettle();

    final button = find.byKey(const Key('track_line_button'));

    await tester.scrollUntilVisible(button, 200);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(tester.widget<FilledButton>(button).onPressed, isNotNull);

    expect(find.text('Hattı takip et'), findsOneWidget);
  });

  testWidgets('Cooldown timer is cancelled when screen is disposed', (
    tester,
  ) async {
    await tester.pumpWidget(
      buildScreen(
        now: () => tester.binding.clock.now(),
        loadTrackingCooldown: () async {
          return tester.binding.clock.now().add(const Duration(minutes: 15));
        },
      ),
    );

    await tester.pumpAndSettle();

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();

    await tester.pump(const Duration(minutes: 16));

    expect(tester.takeException(), isNull);
  });
}
