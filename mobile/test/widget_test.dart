import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/app.dart';
import 'package:demandsense_bus/services/mock_auth_service.dart';
import 'package:demandsense_bus/services/mock_service_factory.dart';

Future<void> pumpApp(WidgetTester tester) async {
  final services = MockServiceFactory.create(initialScore: 13);

  await tester.pumpWidget(DemandSenseApp(services: services, isMockMode: true));

  await tester.pumpAndSettle();
}

Future<void> enterCredentials(
  WidgetTester tester, {
  required String email,
  required String password,
}) async {
  await tester.enterText(find.byKey(const Key('login_email_field')), email);

  await tester.enterText(
    find.byKey(const Key('login_password_field')),
    password,
  );
}

Future<void> submitLogin(WidgetTester tester) async {
  final button = find.byKey(const Key('login_submit_button'));

  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();

  await tester.pump(const Duration(milliseconds: 600));

  await tester.pumpAndSettle();
}

Future<void> loginWithDemo(WidgetTester tester) async {
  await enterCredentials(
    tester,
    email: MockAuthService.demoEmail,
    password: MockAuthService.demoPassword,
  );

  await submitLogin(tester);
}

void main() {
  testWidgets('Displays login screen on startup', (tester) async {
    await pumpApp(tester);

    expect(find.text('DemandSense Bus'), findsOneWidget);
    expect(find.text('Hoş geldiniz'), findsOneWidget);
    expect(find.text('Giriş yap'), findsOneWidget);
    expect(find.text('Demo modu'), findsOneWidget);
  });

  testWidgets('Validates empty login fields', (tester) async {
    await pumpApp(tester);

    await submitLogin(tester);

    expect(find.text('E-posta adresinizi girin.'), findsOneWidget);

    expect(find.text('Parolanızı girin.'), findsOneWidget);
  });

  testWidgets('Validates email format', (tester) async {
    await pumpApp(tester);

    await enterCredentials(
      tester,
      email: 'invalid-email',
      password: 'Demo1234!',
    );

    await submitLogin(tester);

    expect(find.text('Geçerli bir e-posta adresi girin.'), findsOneWidget);
  });

  testWidgets('Displays invalid credentials error', (tester) async {
    await pumpApp(tester);

    await enterCredentials(
      tester,
      email: MockAuthService.demoEmail,
      password: 'wrong-password',
    );

    await submitLogin(tester);

    expect(find.text('E-posta veya parola hatalı.'), findsOneWidget);
  });

  testWidgets('Logs in with correct credentials', (tester) async {
    await pumpApp(tester);
    await loginWithDemo(tester);

    expect(find.text('Demo User'), findsOneWidget);
    expect(find.text('Otobüs hatları'), findsOneWidget);
    expect(find.text('19K'), findsOneWidget);
    expect(find.text('Kampüs / Merkez'), findsOneWidget);
  });

  testWidgets('Returns to login screen after logout', (tester) async {
    await pumpApp(tester);
    await loginWithDemo(tester);

    await tester.tap(find.byTooltip('Çıkış yap'));
    await tester.pumpAndSettle();

    expect(find.text('Hoş geldiniz'), findsOneWidget);
    expect(find.text('Giriş yap'), findsOneWidget);
  });

  testWidgets('Filters bus lines using search', (tester) async {
    await pumpApp(tester);
    await loginWithDemo(tester);

    final search = find.byKey(const Key('line_search_field'));

    await tester.enterText(search, '19k');
    await tester.pumpAndSettle();

    expect(find.text('19K'), findsOneWidget);
    expect(find.text('1 hat'), findsOneWidget);
  });

  testWidgets('Handles empty search results', (tester) async {
    await pumpApp(tester);
    await loginWithDemo(tester);

    await tester.enterText(find.byKey(const Key('line_search_field')), '999');

    await tester.pumpAndSettle();

    expect(find.text('19K'), findsNothing);

    expect(find.text('Arama sonucu bulunamadı'), findsOneWidget);

    expect(find.text('0 hat'), findsOneWidget);

    await tester.tap(find.byTooltip('Aramayı temizle'));

    await tester.pumpAndSettle();

    expect(find.text('19K'), findsOneWidget);
  });

  testWidgets('Opens selected line and navigates back', (tester) async {
    await pumpApp(tester);
    await loginWithDemo(tester);

    final lineCard = find.byKey(const ValueKey('line_card_1'));

    await tester.ensureVisible(lineCard);
    await tester.tap(lineCard);
    await tester.pumpAndSettle();

    expect(find.text('Hat detayı'), findsOneWidget);
    expect(find.text('19K'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Otobüs hatları'), findsOneWidget);
  });
}
