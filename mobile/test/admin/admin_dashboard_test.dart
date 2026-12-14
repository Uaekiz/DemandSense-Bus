import 'dart:async';
import 'dart:convert';
import 'dart:ui' show CheckedState, Tristate;

import 'package:demandsense_bus/admin/admin_app.dart';
import 'package:demandsense_bus/admin/admin_session.dart';
import 'package:demandsense_bus/admin/models/simulation_selection.dart';
import 'package:demandsense_bus/admin/models/simulation_result.dart';
import 'package:demandsense_bus/admin/screens/admin_dashboard_screen.dart';
import 'package:demandsense_bus/admin/widgets/simulation_config_panel.dart';
import 'package:demandsense_bus/admin/widgets/simulation_empty_state.dart';
import 'package:demandsense_bus/admin/widgets/simulation_overview.dart';
import 'package:demandsense_bus/core/network/api_client.dart';
import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/storage/memory_token_storage.dart';
import 'package:demandsense_bus/models/user.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

const admin = User(
  id: 1,
  email: 'admin@example.test',
  displayName: 'Doğrulanan Yönetici',
  role: 'admin',
);

final runButton = find.widgetWithText(FilledButton, 'Simülasyonu başlat');

Future<void> mountDashboard(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: AdminDashboardScreen(user: admin, onSignOut: () {}),
    ),
  );
}

Future<void> choose(WidgetTester tester, String label) async {
  final option = find.text(label);
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'senaryo ve profil sözleşmesi wire değerlerini ve katılımcıları korur',
    () {
      expect(
        SimulationScenario.values.map(
          (s) => (s.wireValue, s.label, s.participantCount),
        ),
        [
          ('quieter', 'Quieter', 7),
          ('normal', 'Normal', 10),
          ('busier', 'Busier', 20),
        ],
      );
      expect(SimulationFixture.values.map((f) => (f.wireValue, f.label)), [
        ('pdf', 'PDF'),
        ('markdown', 'Markdown'),
      ]);
    },
  );

  testWidgets(
    'panel gerçek yönetici, fixture bilgileri ve boş sonucu gösterir',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await mountDashboard(tester);
      expect(find.text(admin.displayName), findsOneWidget);
      expect(find.text('19K Kampüs / Merkez'), findsOneWidget);
      expect(find.text('Sentetik kullanıcı havuzu'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      expect(find.text('Etkin katılımcı'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.text('Henüz gerçek sonuç yok.'), findsOneWidget);
      expect(tester.widget<FilledButton>(runButton).onPressed, isNull);
    },
  );

  testWidgets(
    'senaryo ve profil başlangıçta boş, seçimler tekil ve başlatma kapalı',
    (tester) async {
      await mountDashboard(tester);
      final scenarios = find.byType(RadioGroup<SimulationScenario>);
      final fixtures = find.byType(RadioGroup<SimulationFixture>);
      expect(
        tester.widget<RadioGroup<SimulationScenario>>(scenarios).groupValue,
        isNull,
      );
      expect(
        tester.widget<RadioGroup<SimulationFixture>>(fixtures).groupValue,
        isNull,
      );

      for (final scenario in SimulationScenario.values) {
        await choose(tester, scenario.label);
        final tiles = tester.widgetList<RadioListTile<SimulationScenario>>(
          find.byType(RadioListTile<SimulationScenario>),
        );
        expect(tiles.where((tile) => tile.selected).map((tile) => tile.value), [
          scenario,
        ]);
        expect(
          find.text('Beklenen katılımcı: ${scenario.participantCount}'),
          findsOneWidget,
        );
      }
      await choose(tester, 'PDF');
      await choose(tester, 'Markdown');
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpAndSettle();
      expect(
        tester.widget<RadioGroup<SimulationScenario>>(scenarios).groupValue,
        SimulationScenario.busier,
      );
      final tiles = tester.widgetList<RadioListTile<SimulationFixture>>(
        find.byType(RadioListTile<SimulationFixture>),
      );
      expect(tiles.where((tile) => tile.selected).map((tile) => tile.value), [
        SimulationFixture.markdown,
      ]);
      expect(tester.widget<FilledButton>(runButton).onPressed, isNull);
      expect(find.text('—'), findsOneWidget);
    },
  );

  testWidgets(
    'servis bağlandığında yalnız iki seçimden sonra seçimi teslim eder',
    (tester) async {
      final calls = <(SimulationScenario, SimulationFixture)>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SimulationConfigPanel(
                onRun: (scenario, fixture) => calls.add((scenario, fixture)),
              ),
            ),
          ),
        ),
      );
      expect(tester.widget<FilledButton>(runButton).onPressed, isNull);
      await choose(tester, 'PDF');
      expect(tester.widget<FilledButton>(runButton).onPressed, isNull);
      await choose(tester, 'Normal');
      await tester.ensureVisible(runButton);
      await tester.tap(runButton);
      expect(calls, [(SimulationScenario.normal, SimulationFixture.pdf)]);
    },
  );

  testWidgets('klavye odak sırası, ok tuşu ve seçili radyo semantiği', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var exits = 0;
    final calls = <(SimulationScenario, SimulationFixture)>[];
    final pending = Completer<SimulationResult>();
    await tester.pumpWidget(
      MaterialApp(
        home: AdminDashboardScreen(
          user: admin,
          onSignOut: () => exits++,
          onRun: (scenario, fixture) {
            calls.add((scenario, fixture));
            return pending.future;
          },
        ),
      ),
    );

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(exits, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final quieter = find.bySemanticsLabel(RegExp(r'^Quieter'));
    final normal = find.bySemanticsLabel(RegExp(r'^Normal'));
    expect(
      tester.getSemantics(quieter).getSemanticsData().flagsCollection.isFocused,
      Tristate.isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(quieter).getSemanticsData().flagsCollection.isChecked,
      CheckedState.isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(normal).getSemanticsData().flagsCollection.isChecked,
      CheckedState.isTrue,
    );
    expect(
      tester.getSemantics(quieter).getSemanticsData().flagsCollection.isChecked,
      CheckedState.isFalse,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(find.bySemanticsLabel(RegExp(r'^Markdown')))
          .getSemanticsData()
          .flagsCollection
          .isChecked,
      CheckedState.isTrue,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(calls, [(SimulationScenario.normal, SimulationFixture.markdown)]);
    final flags = tester
        .getSemantics(runButton)
        .getSemanticsData()
        .flagsCollection;
    expect(flags.isEnabled, Tristate.isFalse);
    pending.completeError(
      const ApiException(
        code: 'VALIDATION_ERROR',
        statusCode: 422,
        message: 'fixture',
      ),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('çıkış ve yeniden giriş dashboard seçimlerini sıfırlar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1440, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final storage = MemoryTokenStorage();
    final session = AdminSession(
      client: ApiClient(
        baseUrl: 'https://admin.example.test/api/v1',
        client: MockClient((request) async {
          final body = request.method == 'POST'
              ? {
                  'access_token': 'test-token',
                  'token_type': 'bearer',
                  'expires_in': 900,
                  'user': admin.toJson(),
                }
              : admin.toJson();
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200);
        }),
      ),
      storage: storage,
    );
    await tester.pumpWidget(AdminApp(session: session));
    await session.signIn(admin.email, 'test-password');
    await tester.pumpAndSettle();
    await choose(tester, 'Busier');
    await choose(tester, 'Markdown');
    await tester.ensureVisible(find.text('Çıkış'));
    await tester.tap(find.text('Çıkış'));
    await tester.pumpAndSettle();
    expect(await storage.readToken(), isNull);
    await session.signIn(admin.email, 'test-password');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<RadioGroup<SimulationScenario>>(
            find.byType(RadioGroup<SimulationScenario>),
          )
          .groupValue,
      isNull,
    );
    expect(
      tester
          .widget<RadioGroup<SimulationFixture>>(
            find.byType(RadioGroup<SimulationFixture>),
          )
          .groupValue,
      isNull,
    );
  });

  for (final width in [1440.0, 1024.0, 768.0, 390.0]) {
    testWidgets('${width.toInt()} px dashboard yerleşimi taşmıyor', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(Size(width, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await mountDashboard(tester);
      final overview = find.byType(SimulationOverview);
      final config = find.byType(SimulationConfigPanel);
      final result = find.byType(SimulationResultPanel);
      final bounds = tester.getRect(overview);
      expect(bounds.width, lessThanOrEqualTo(1280));
      expect(bounds.center.dx, closeTo(width / 2, 0.1));
      if (width >= 1024) {
        expect(tester.getTopLeft(config).dy, tester.getTopLeft(result).dy);
        expect(
          tester.getTopRight(config).dx,
          lessThan(tester.getTopLeft(result).dx),
        );
      } else {
        expect(tester.getTopLeft(config).dx, tester.getTopLeft(result).dx);
        expect(
          tester.getBottomLeft(config).dy,
          lessThan(tester.getTopLeft(result).dy),
        );
      }
      await tester.ensureVisible(find.text('Henüz gerçek sonuç yok.'));
      await tester.pumpAndSettle();
      expect(
        find.text('Henüz gerçek sonuç yok.').hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
