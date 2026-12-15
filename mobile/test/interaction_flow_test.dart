import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/app.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/dwell_timer.dart';

import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/models/event_response.dart';
import 'package:demandsense_bus/models/interaction_event.dart';

import 'package:demandsense_bus/services/demand_service.dart';
import 'package:demandsense_bus/services/event_service.dart';

import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_transit_service.dart';
import 'package:demandsense_bus/services/mock_demand_service.dart';
import 'package:demandsense_bus/services/mock_demand_store.dart';
import 'package:demandsense_bus/services/mock_event_service.dart';
import 'package:demandsense_bus/services/app_services.dart';

class RecordingEventService implements EventService {
  final EventService delegate;

  final List<InteractionEvent> events = [];

  RecordingEventService({required this.delegate});

  @override
  Future<EventResponse> submitEvent(InteractionEvent event) {
    events.add(event);

    return delegate.submitEvent(event);
  }
}

class ControlledEventService implements EventService {
  final List<InteractionEvent> events = [];

  final completer = Completer<EventResponse>();

  @override
  Future<EventResponse> submitEvent(InteractionEvent event) {
    events.add(event);

    return completer.future;
  }
}

class CountingDemandService implements DemandService {
  final DemandService delegate;

  int requestCount = 0;

  CountingDemandService({required this.delegate});

  @override
  Future<DemandResult> getDemand(int lineId) {
    requestCount++;

    return delegate.getDemand(lineId);
  }
}

class FailingEventService implements EventService {
  final ApiException error;

  FailingEventService({required this.error});

  @override
  Future<EventResponse> submitEvent(InteractionEvent event) async {
    throw error;
  }
}

class TestEnvironment {
  final MockAuthService authService = MockAuthService();

  late final MockDemandStore store;

  late final CountingDemandService demandService;

  late final RecordingEventService eventService;

  TestEnvironment({int initialScore = 7}) {
    store = MockDemandStore(initialScore: initialScore);

    demandService = CountingDemandService(
      delegate: MockDemandService(authService: authService, store: store),
    );

    eventService = RecordingEventService(
      delegate: MockEventService(authService: authService, store: store),
    );
  }

  Widget buildApp({
    EventService? overrideEventService,
    DwellTimer Function()? dwellTimerFactory,
  }) {
    return DemandSenseApp(
      services: AppServices(
        auth: authService,
        transit: MockTransitService(authService: authService),
        demand: demandService,
        events: overrideEventService ?? eventService,
      ),
      isMockMode: true,
      dwellTimerFactory: dwellTimerFactory,
    );
  }
}

Future<void> openLine(
  WidgetTester tester,
  TestEnvironment environment, {
  EventService? overrideEventService,
}) async {
  await tester.pumpWidget(
    environment.buildApp(
      overrideEventService: overrideEventService,
      dwellTimerFactory: () {
        final startedAt = tester.binding.clock.now();

        return DwellTimer(
          now: () => tester.binding.clock.now().difference(startedAt),
        );
      },
    ),
  );

  await tester.pumpAndSettle();

  await tester.enterText(
    find.byKey(const Key('login_email_field')),
    MockAuthService.demoEmail,
  );

  await tester.enterText(
    find.byKey(const Key('login_password_field')),
    MockAuthService.demoPassword,
  );

  final loginButton = find.byKey(const Key('login_submit_button'));

  await tester.ensureVisible(loginButton);

  await tester.tap(loginButton);

  await tester.pump();

  await tester.pump(const Duration(milliseconds: 600));

  await tester.pumpAndSettle();

  final lineCard = find.byKey(const ValueKey('line_card_1'));

  await tester.ensureVisible(lineCard);
  await tester.tap(lineCard);

  await tester.pumpAndSettle();
}

Future<void> tapTrackingButton(WidgetTester tester) async {
  final button = find.byKey(const Key('track_line_button'));

  await tester.scrollUntilVisible(
    button,
    150,
    scrollable: find.byType(Scrollable).first,
  );

  await tester.tap(button);

  await tester.pump();
}

Future<void> openPilotStop(WidgetTester tester, {int stopId = 101}) async {
  final stop = find.byKey(ValueKey('stop_tile_$stopId'));

  await tester.scrollUntilVisible(
    stop,
    150,
    scrollable: find
        .descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        )
        .first,
  );

  await tester.pumpAndSettle();

  await tester.ensureVisible(stop);

  await tester.pumpAndSettle();

  expect(
    stop.hitTestable(),
    findsOneWidget,
    reason: 'The pilot stop must be visible and tappable.',
  );

  await tester.tap(stop);

  await tester.pumpAndSettle();

  expect(
    find.text('Durak detayı'),
    findsOneWidget,
    reason: 'The stop detail screen must open.',
  );
}

EventResponse acceptedResponse() {
  return EventResponse(
    eventId: 1,
    status: EventStatus.accepted,
    points: 3,
    serverTimestamp: DateTime.utc(2026, 11, 29, 12),
  );
}

void main() {
  testWidgets('Tracking updates displayed demand category', (tester) async {
    final environment = TestEnvironment();

    await openLine(tester, environment);

    expect(find.text('Normalden sakin'), findsOneWidget);

    await tapTrackingButton(tester);

    await tester.pumpAndSettle();

    expect(environment.eventService.events.length, 1);

    expect(
      environment.eventService.events.single.eventType,
      EventType.lineTracking,
    );

    expect(environment.store.getCurrentScore(1), 10);

    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('Repeated tracking is disabled during cooldown', (tester) async {
    final environment = TestEnvironment();

    await openLine(tester, environment);

    await tapTrackingButton(tester);
    await tester.pumpAndSettle();

    final button = find.byKey(const Key('track_line_button'));

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    expect(find.text('Takip isteği kaydedildi'), findsOneWidget);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(environment.eventService.events.length, 1);

    expect(environment.store.getCurrentScore(1), 10);

    expect(tester.widget<FilledButton>(button).onPressed, isNull);

    expect(find.text('Takip isteği kaydedildi'), findsOneWidget);
  });

  testWidgets('Tracking waits before refreshing demand', (tester) async {
    final environment = TestEnvironment();

    final controlled = ControlledEventService();

    await openLine(tester, environment, overrideEventService: controlled);

    final requestCount = environment.demandService.requestCount;

    await tapTrackingButton(tester);

    await tester.pump(const Duration(milliseconds: 100));

    expect(controlled.events.length, 1);

    expect(environment.demandService.requestCount, requestCount);

    final button = tester.widget<FilledButton>(
      find.byKey(const Key('track_line_button')),
    );

    expect(button.onPressed, isNull);

    controlled.completer.complete(acceptedResponse());

    await tester.pumpAndSettle();

    expect(environment.demandService.requestCount, requestCount + 1);
  });

  testWidgets('Leaving stop submits one stop view event', (tester) async {
    final environment = TestEnvironment();

    await openLine(tester, environment);

    await openPilotStop(tester);

    expect(environment.eventService.events, isEmpty);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(environment.eventService.events.length, 1);

    final event = environment.eventService.events.single;

    expect(event.eventType, EventType.stopView);
    expect(event.lineId, 1);
    expect(event.stopId, 101);

    expect(event.dwellSeconds!, greaterThanOrEqualTo(0));
  });

  testWidgets('Stop event completes before demand refresh', (tester) async {
    final environment = TestEnvironment();

    final controlled = ControlledEventService();

    await openLine(tester, environment, overrideEventService: controlled);

    await openPilotStop(tester);

    final requestCount = environment.demandService.requestCount;

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(controlled.events.length, 1);

    expect(environment.demandService.requestCount, requestCount);

    controlled.completer.complete(
      EventResponse(
        eventId: 5022,
        status: EventStatus.notEligible,
        points: 0,
        serverTimestamp: DateTime.utc(2026, 11, 29, 12),
      ),
    );

    await tester.pumpAndSettle();

    expect(environment.demandService.requestCount, requestCount + 1);
  });

  testWidgets('Event network error preserves line screen', (tester) async {
    final environment = TestEnvironment();

    await openLine(
      tester,
      environment,
      overrideEventService: FailingEventService(
        error: const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Connection failed.',
        ),
      ),
    );

    await tapTrackingButton(tester);

    await tester.pumpAndSettle();

    expect(find.text('Hat detayı'), findsOneWidget);

    expect(find.byType(SnackBar), findsOneWidget);

    expect(environment.store.getCurrentScore(1), 7);

    final button = tester.widget<FilledButton>(
      find.byKey(const Key('track_line_button')),
    );

    expect(button.onPressed, isNotNull);
  });

  testWidgets('Expired event session returns to login', (tester) async {
    final environment = TestEnvironment();

    await openLine(
      tester,
      environment,
      overrideEventService: FailingEventService(
        error: const ApiException(
          code: 'TOKEN_EXPIRED',
          message: 'Session expired.',
          statusCode: 401,
        ),
      ),
    );

    await tapTrackingButton(tester);

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Hat detayı'), findsNothing);
  });

  testWidgets('Pending tracking disables other interactions', (tester) async {
    final environment = TestEnvironment();

    final controlled = ControlledEventService();

    await openLine(tester, environment, overrideEventService: controlled);

    await tapTrackingButton(tester);

    await tester.pump(const Duration(milliseconds: 100));

    expect(controlled.events.length, 1);

    final trackingButton = tester.widget<FilledButton>(
      find.byKey(const Key('track_line_button')),
    );

    final refreshButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Hat detayını yenile',
      ),
    );

    expect(trackingButton.onPressed, isNull);
    expect(refreshButton.onPressed, isNull);

    final stop = find.byKey(const ValueKey('stop_tile_101'));

    await tester.scrollUntilVisible(
      stop,
      150,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.pump();

    await tester.ensureVisible(stop);
    await tester.pump();

    final stopTile = tester.widget<InkWell>(stop);

    expect(stopTile.onTap, isNull);

    controlled.completer.complete(acceptedResponse());

    await tester.pumpAndSettle();

    expect(controlled.events.length, 1);

    final enabledRefresh = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Hat detayını yenile',
      ),
    );

    expect(enabledRefresh.onPressed, isNotNull);
  });

  testWidgets('Tracking response does not show message on previous screen', (
    tester,
  ) async {
    final environment = TestEnvironment();

    final controlled = ControlledEventService();

    await openLine(tester, environment, overrideEventService: controlled);

    await tapTrackingButton(tester);

    expect(controlled.events.length, 1);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);

    final requestCount = environment.demandService.requestCount;

    controlled.completer.complete(acceptedResponse());

    await tester.pumpAndSettle();

    expect(find.byType(SnackBar), findsNothing);

    expect(environment.demandService.requestCount, requestCount);

    expect(find.text('Otobüs hatları'), findsOneWidget);
  });

  testWidgets('Expired response logs out user after leaving line screen', (
    tester,
  ) async {
    final environment = TestEnvironment();

    final controlled = ControlledEventService();

    await openLine(tester, environment, overrideEventService: controlled);

    await tapTrackingButton(tester);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);

    controlled.completer.completeError(
      const ApiException(
        code: 'TOKEN_EXPIRED',
        message: 'Session expired.',
        statusCode: 401,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Otobüs hatları'), findsNothing);
  });

  testWidgets('Stop event network failure preserves line screen', (
    tester,
  ) async {
    final environment = TestEnvironment();

    await openLine(
      tester,
      environment,
      overrideEventService: FailingEventService(
        error: const ApiException(
          code: 'NETWORK_ERROR',
          message: 'Connection failed.',
        ),
      ),
    );

    await openPilotStop(tester);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Hat detayı'), findsOneWidget);

    expect(find.byType(SnackBar), findsOneWidget);

    expect(environment.store.getCurrentScore(1), 7);

    final refreshButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Hat detayını yenile',
      ),
    );

    expect(refreshButton.onPressed, isNotNull);
  });

  testWidgets('Expired stop event session returns to login', (tester) async {
    final environment = TestEnvironment();

    await openLine(
      tester,
      environment,
      overrideEventService: FailingEventService(
        error: const ApiException(
          code: 'TOKEN_EXPIRED',
          message: 'Session expired.',
          statusCode: 401,
        ),
      ),
    );

    await openPilotStop(tester);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    expect(find.text('Hat detayı'), findsNothing);

    expect(find.text('Durak detayı'), findsNothing);
  });

  testWidgets('Old session response cannot log out a new session', (
    tester,
  ) async {
    final environment = TestEnvironment();

    final controlled = ControlledEventService();

    await openLine(tester, environment, overrideEventService: controlled);

    await tapTrackingButton(tester);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Çıkış yap'));

    await tester.pumpAndSettle();

    expect(find.text('Giriş yap'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('login_email_field')),
      MockAuthService.demoEmail,
    );

    await tester.enterText(
      find.byKey(const Key('login_password_field')),
      MockAuthService.demoPassword,
    );

    final loginButton = find.byKey(const Key('login_submit_button'));

    await tester.ensureVisible(loginButton);
    await tester.pumpAndSettle();

    await tester.tap(loginButton);
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 600));

    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);

    controlled.completer.completeError(
      const ApiException(
        code: 'TOKEN_EXPIRED',
        message: 'Old session expired.',
        statusCode: 401,
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);

    expect(find.text('Giriş yap'), findsNothing);

    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Browsing different stops increases demand only once', (
    tester,
  ) async {
    final environment = TestEnvironment();

    await openLine(tester, environment);

    expect(find.text('Normalden sakin'), findsOneWidget);

    await openPilotStop(tester, stopId: 101);

    await tester.pump(const Duration(seconds: 4));

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(environment.store.getCurrentScore(1), 8);
    expect(find.text('Normal'), findsOneWidget);

    await openPilotStop(tester, stopId: 102);

    await tester.pump(const Duration(seconds: 4));

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(environment.eventService.events, hasLength(2));

    expect(environment.eventService.events[0].stopId, 101);
    expect(environment.eventService.events[1].stopId, 102);

    for (final event in environment.eventService.events) {
      expect(event.dwellSeconds!, greaterThanOrEqualTo(3.0));
    }

    expect(environment.store.getCurrentScore(1), 8);
    expect(find.text('Normal'), findsOneWidget);
  });

  testWidgets('Tracking after stop view adds only two demand points', (
    tester,
  ) async {
    final environment = TestEnvironment(initialScore: 10);

    await openLine(tester, environment);

    expect(find.text('Normal'), findsOneWidget);

    await openPilotStop(tester);

    await tester.pump(const Duration(seconds: 4));

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(environment.store.getCurrentScore(1), 11);
    expect(find.text('Normal'), findsOneWidget);

    await tapTrackingButton(tester);
    await tester.pumpAndSettle();

    expect(environment.eventService.events, hasLength(2));

    expect(environment.eventService.events[0].eventType, EventType.stopView);

    expect(
      environment.eventService.events[1].eventType,
      EventType.lineTracking,
    );

    expect(environment.store.getCurrentScore(1), 13);

    expect(find.text('Normalden yoğun'), findsOneWidget);

    expect(find.text('Hat takip isteğiniz kaydedildi.'), findsOneWidget);
  });

  testWidgets('Browsing remains available after reaching contribution cap', (
    tester,
  ) async {
    final environment = TestEnvironment();

    await openLine(tester, environment);

    await tapTrackingButton(tester);
    await tester.pumpAndSettle();

    expect(environment.store.getCurrentScore(1), 10);

    await openPilotStop(tester, stopId: 101);

    await tester.pump(const Duration(seconds: 4));

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(environment.store.getCurrentScore(1), 10);

    await openPilotStop(tester, stopId: 103);

    await tester.pump(const Duration(seconds: 4));

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(environment.eventService.events, hasLength(3));
    for (final event in environment.eventService.events.skip(1)) {
      expect(event.eventType, EventType.stopView);
      expect(event.dwellSeconds!, greaterThanOrEqualTo(3.0));
    }

    expect(environment.store.getCurrentScore(1), 10);

    expect(find.text('Hat detayı'), findsOneWidget);
    expect(find.text('Normal'), findsOneWidget);
  });
}
