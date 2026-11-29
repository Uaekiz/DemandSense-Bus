import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/app.dart';

import 'package:demandsense_bus/core/config/app_constants.dart';

import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_service_factory.dart';

Future<void> configureViewport(
  WidgetTester tester, {
  required Size size,
  double textScale = 1.0,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = size;

  tester.platformDispatcher.textScaleFactorTestValue = textScale;

  addTearDown(() {
    tester.view.resetPhysicalSize();

    tester.view.resetDevicePixelRatio();

    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

Future<void> pumpApp(WidgetTester tester) async {
  final services = MockServiceFactory.create();

  await tester.pumpWidget(DemandSenseApp(services: services, isMockMode: true));

  await tester.pumpAndSettle();
}

Future<void> revealWidget(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find.byType(Scrollable).first,
    );
  }

  await tester.ensureVisible(finder);

  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await revealWidget(tester, finder);

  expect(finder.hitTestable(), findsOneWidget);

  await tester.tap(finder);

  await tester.pump();
}

Future<void> loginWithDemo(WidgetTester tester) async {
  final emailField = find.byKey(const Key('login_email_field'));

  final passwordField = find.byKey(const Key('login_password_field'));

  await revealWidget(tester, emailField);

  await tester.enterText(emailField, MockAuthService.demoEmail);

  await revealWidget(tester, passwordField);

  await tester.enterText(passwordField, MockAuthService.demoPassword);

  FocusManager.instance.primaryFocus?.unfocus();

  await tester.pumpAndSettle();

  await tapVisible(tester, find.byKey(const Key('login_submit_button')));

  await tester.pump(const Duration(milliseconds: 600));

  await tester.pumpAndSettle();

  expect(find.text('Otobüs hatları'), findsOneWidget);
}

Future<void> openLine(WidgetTester tester) async {
  await tapVisible(tester, find.byKey(const ValueKey('line_card_1')));

  await tester.pumpAndSettle();

  expect(find.text('Hat detayı'), findsOneWidget);
}

Future<void> openPilotStop(WidgetTester tester) async {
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

  await tester.pumpAndSettle();

  await tapVisible(tester, stop);

  await tester.pumpAndSettle();

  expect(find.text('Durak detayı'), findsOneWidget);
}

void main() {
  final screenSizes = <String, Size>{
    'small phone': const Size(320, 568),
    'standard phone': const Size(390, 844),
    'tablet': const Size(768, 1024),
    'desktop': const Size(1280, 800),
    'landscape phone': const Size(844, 390),
  };

  for (final entry in screenSizes.entries) {
    testWidgets('Login is usable on ${entry.key}', (tester) async {
      await configureViewport(tester, size: entry.value);

      await pumpApp(tester);

      await loginWithDemo(tester);

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Complete navigation works on small phone', (tester) async {
    await configureViewport(tester, size: const Size(320, 568));

    await pumpApp(tester);

    await loginWithDemo(tester);

    await openLine(tester);

    await openPilotStop(tester);

    expect(tester.takeException(), isNull);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(find.text('Hat detayı'), findsOneWidget);

    await tester.pageBack();

    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Complete navigation works on tablet', (tester) async {
    await configureViewport(tester, size: const Size(768, 1024));

    await pumpApp(tester);

    await loginWithDemo(tester);

    await openLine(tester);

    await openPilotStop(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Login remains usable with large text', (tester) async {
    await configureViewport(tester, size: const Size(390, 844), textScale: 2.0);

    await pumpApp(tester);

    await loginWithDemo(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('Line detail remains usable with large text', (tester) async {
    await configureViewport(tester, size: const Size(390, 844), textScale: 2.0);

    await pumpApp(tester);

    await loginWithDemo(tester);

    await openLine(tester);

    await revealWidget(tester, find.byKey(const Key('track_line_button')));

    expect(
      find.byKey(const Key('track_line_button')).hitTestable(),
      findsOneWidget,
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('Stop detail disclaimer is accessible with large text', (
    tester,
  ) async {
    await configureViewport(tester, size: const Size(390, 844), textScale: 2.0);

    await pumpApp(tester);

    await loginWithDemo(tester);

    await openLine(tester);

    await openPilotStop(tester);

    final disclaimer = find.text(AppConstants.demandDisclaimer);

    await tester.scrollUntilVisible(
      disclaimer,
      150,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );

    await tester.pumpAndSettle();

    await revealWidget(tester, disclaimer);

    expect(disclaimer, findsOneWidget);

    expect(tester.takeException(), isNull);
  });
}
