import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/app.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_service_factory.dart';

Future<void> openLines(WidgetTester tester) async {
  final services = MockServiceFactory.create();

  await tester.pumpWidget(DemandSenseApp(services: services, isMockMode: true));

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

  expect(find.text('Otobüs hatları'), findsOneWidget);
}

Future<void> search(WidgetTester tester, String query) async {
  final searchField = find.byKey(const Key('line_search_field'));

  await tester.ensureVisible(searchField);

  await tester.enterText(searchField, query);

  await tester.pumpAndSettle();
}

void main() {
  const lineKey = ValueKey('line_card_1');

  final validQueries = ['kampus', 'KAMPÜS', '  kampüs  ', 'MERKEZ', '19k'];

  for (final query in validQueries) {
    testWidgets('Line search matches "$query"', (tester) async {
      await openLines(tester);

      await search(tester, query);

      expect(find.byKey(lineKey), findsOneWidget);

      expect(find.text('1 hat'), findsOneWidget);

      expect(find.text('Kampüs / Merkez'), findsOneWidget);
    });
  }

  testWidgets('Whitespace query preserves all lines', (tester) async {
    await openLines(tester);

    await search(tester, '   ');

    expect(find.byKey(lineKey), findsOneWidget);

    expect(find.text('1 hat'), findsOneWidget);
  });

  testWidgets('Unmatched query can be cleared', (tester) async {
    await openLines(tester);

    await search(tester, 'istanbul');

    expect(find.byKey(lineKey), findsNothing);

    expect(find.text('Arama sonucu bulunamadı'), findsOneWidget);

    await tester.tap(find.byTooltip('Aramayı temizle'));

    await tester.pumpAndSettle();

    expect(find.byKey(lineKey), findsOneWidget);

    expect(find.text('1 hat'), findsOneWidget);
  });
}
