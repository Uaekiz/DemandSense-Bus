import 'dart:ui' show Tristate;

import 'package:demandsense_bus/admin/models/simulation_result.dart';
import 'package:demandsense_bus/admin/models/simulation_selection.dart';
import 'package:demandsense_bus/admin/screens/admin_dashboard_screen.dart';
import 'package:demandsense_bus/admin/widgets/simulation_event_table.dart';
import 'package:demandsense_bus/admin/widgets/simulation_result_view.dart';
import 'package:demandsense_bus/core/theme/app_theme.dart';
import 'package:demandsense_bus/models/user.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const runId = '12345678-1234-4234-8234-123456789abc';
const secondId = '12345678-1234-4234-8234-123456789abd';
const beforeTime = '2026-12-14T10:20:30.123456Z';
const afterTime = '2026-12-14T13:21:30.654321+03:00';

Map<String, Object> event(String status, int points) => {
  'participant_no': 7,
  'status': status,
  'points': points,
  'server_timestamp': beforeTime,
};

SimulationResult fixture({
  int before = 10,
  int after = 30,
  double baseline = 20,
  String id = runId,
  SimulationScenario scenario = SimulationScenario.busier,
  SimulationFixture profile = SimulationFixture.pdf,
  bool accepted = true,
  bool suppressed = true,
  String calculatedBefore = beforeTime,
}) => SimulationResult.fromJson(
  {
    'run_id': id,
    'status': 'completed',
    'scenario': scenario.wireValue,
    'fixture': profile.wireValue,
    'line_id': 8,
    'stop_id': 101,
    'synthetic_user_pool_size': 20,
    'active_participant_count': 4,
    'baseline_score': baseline,
    'baseline_slot': 17,
    'before': {
      'current_score': before,
      'ratio': 0.125,
      'category': 'INSUFFICIENT_DATA',
      'calculated_at': calculatedBefore,
    },
    'after': {
      'current_score': after,
      'ratio': 1.75,
      'category': 'NORMAL',
      'calculated_at': afterTime,
    },
    'accepted_events': [
      if (accepted) ...[event('ACCEPTED', 9), event('ACCEPTED', 6)],
    ],
    'suppressed_events': [if (suppressed) event('SUPPRESSED_COOLDOWN', 0)],
  },
  scenario: scenario,
  fixture: profile,
);

Future<void> viewport(WidgetTester tester, double width) async {
  await tester.binding.setSurfaceSize(Size(width, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> mountResult(WidgetTester tester, SimulationResult result) =>
    tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                SimulationResultView(result: result),
                SimulationEventTable(result: result),
              ],
            ),
          ),
        ),
      ),
    );

Future<void> tapText(WidgetTester tester, String label) async {
  final target = find.text(label);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

List<DataRow> rows(WidgetTester tester) =>
    tester.widget<DataTable>(find.byType(DataTable)).rows;

String cell(DataRow row, int index) => (row.cells[index].child as Text).data!;

void main() {
  testWidgets(
    'kartlar ve erişilebilir grafik oran, kategori ve zamanı doğrudan modelden gösterir',
    (tester) async {
      await viewport(tester, 1024);
      await mountResult(tester, fixture());
      expect(find.text('Tamamlandı'), findsOneWidget);
      expect(find.text('Busier · PDF · 4 etkin katılımcı'), findsOneWidget);
      expect(find.text('Hat ID: 8'), findsOneWidget);
      expect(find.text('Durak ID: 101'), findsOneWidget);
      expect(find.text('Sentetik kullanıcı havuzu: 20'), findsOneWidget);
      expect(find.text('Referans skor: 20.0'), findsOneWidget);
      expect(find.text('Referans dilim (slot): 17'), findsOneWidget);
      expect(find.text('Skor: 10'), findsOneWidget);
      expect(find.text('Skor: 30'), findsOneWidget);
      expect(find.text('Oran: 0.125'), findsOneWidget);
      expect(find.text('Oran: 1.75'), findsOneWidget);
      expect(find.text('INSUFFICIENT_DATA · Yetersiz veri'), findsOneWidget);
      expect(find.text('NORMAL · Normal'), findsOneWidget);
      expect(
        find.text('Hesaplanma zamanı: 2026-12-14 10:20:30.123456 UTC'),
        findsOneWidget,
      );
      expect(
        find.text('Hesaplanma zamanı: 2026-12-14 10:21:30.654321 UTC'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(
            r'Sıfırdan 30.0 değerine ortak ölçek. Önce: 10. Sonra: 30. Referans skor: 20.0.',
          ),
        ),
        findsOneWidget,
      );

      final previous = tester.getRect(
        find.byKey(const ValueKey('before-score-bar')),
      );
      final following = tester.getRect(
        find.byKey(const ValueKey('after-score-bar')),
      );
      final reference = tester.getRect(
        find.byKey(const ValueKey('baseline-reference')),
      );
      expect(previous.width / following.width, closeTo(1 / 3, 0.001));
      expect(
        (reference.left - following.left) / following.width,
        closeTo(2 / 3, 0.001),
      );
      await mountResult(
        tester,
        fixture(calculatedBefore: '2026-12-14T10:20:30.123456'),
      );
      expect(
        find.text(
          'Hesaplanma zamanı: 2026-12-14 10:20:30.123456 (saat dilimi belirtilmemiş)',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'grafik sıfır skorları ve skorların üzerindeki büyük referansı güvenle çizer',
    (tester) async {
      await viewport(tester, 390);
      final before = find.byKey(const ValueKey('before-score-bar'));
      final after = find.byKey(const ValueKey('after-score-bar'));
      final marker = find.byKey(const ValueKey('baseline-reference'));
      await mountResult(
        tester,
        fixture(before: 0, after: 0, baseline: double.minPositive),
      );
      expect(tester.getSize(before).width, 0);
      expect(tester.getSize(after).width, 0);
      expect(
        tester.getRect(marker).left,
        greaterThan(tester.getRect(after).left),
      );

      await mountResult(
        tester,
        fixture(before: 0, after: 9007199254740991, baseline: double.maxFinite),
      );
      expect(tester.getSize(before).width, 0);
      expect(tester.getSize(after).width.isFinite, isTrue);
      expect(tester.getRect(marker).right, lessThanOrEqualTo(390));
      expect(
        tester.getRect(marker).left,
        greaterThan(tester.getRect(after).right),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Run ID tam kopyalanır, clipboard reddinde başarısızlık gösterilir',
    (tester) async {
      final calls = <MethodCall>[];
      var deny = false;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          calls.add(call);
          if (deny) throw PlatformException(code: 'clipboard_denied');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await viewport(tester, 390);
      await mountResult(tester, fixture());
      await tapText(tester, 'Run ID kopyala');
      expect(calls.single.arguments, {'text': runId});
      expect(find.text('Run ID kopyalandı.'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      deny = true;
      await tapText(tester, 'Run ID kopyala');
      expect(calls.last.arguments, {'text': runId});
      expect(find.text('Run ID kopyalanamadı.'), findsOneWidget);
      expect(find.text('Run ID kopyalandı.'), findsNothing);
    },
  );

  testWidgets(
    'filtreler sayaçları, tekrarlanan katılımcıları ve orijinal listeleri korur',
    (tester) async {
      await viewport(tester, 1024);
      final result = fixture();
      await mountResult(tester, result);
      final table = find.byType(SimulationEventTable);
      final all = find.text('Tümü (3)');
      await tester.ensureVisible(all);
      await tester.pumpAndSettle();
      expect(find.text('Kabul edilen (2)'), findsOneWidget);
      expect(find.text('Engellenen (1)'), findsOneWidget);
      expect(rows(tester).map((row) => cell(row, 0)), ['7', '7', '7']);
      expect(rows(tester).map((row) => cell(row, 2)), ['9', '6', '0']);
      expect(
        rows(tester).map((row) => cell(row, 3)),
        everyElement('2026-12-14 10:20:30.123456 UTC'),
      );
      await tapText(tester, 'Kabul edilen (2)');
      expect(rows(tester).map((row) => cell(row, 2)), ['9', '6']);
      await tapText(tester, 'Engellenen (1)');
      expect(cell(rows(tester).single, 1), 'Bekleme kuralıyla engellendi');
      expect(cell(rows(tester).single, 2), '0');
      final selected = find.descendant(
        of: table,
        matching: find.bySemanticsLabel(RegExp(r'^Engellenen \(1\)$')),
      );
      expect(
        tester
            .getSemantics(selected)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      await tapText(tester, 'Tümü (3)');
      expect(rows(tester), hasLength(3));
      expect(result.acceptedEvents.map((e) => e.points), [9, 6]);
      expect(result.suppressedEvents.single.points, 0);
    },
  );

  testWidgets(
    'boş liste ve boş filtre farklı mesaj gösterir, yeni sonuç filtreyi sıfırlar',
    (tester) async {
      await viewport(tester, 1024);
      await mountResult(tester, fixture(accepted: false, suppressed: false));
      expect(find.text('Bu çalıştırmada olay yok.'), findsOneWidget);
      await mountResult(tester, fixture(suppressed: false));
      await tapText(tester, 'Engellenen (0)');
      expect(find.text('Bu filtreye uygun olay yok.'), findsOneWidget);
      expect(find.byType(DataTable), findsNothing);
      await mountResult(tester, fixture(id: secondId));
      expect(rows(tester), hasLength(3));
    },
  );

  const admin = User(
    id: 1,
    email: 'admin@example.test',
    displayName:
        'Doğrulanmış Yönetici Uzun Görünen Adı Birden Fazla Satıra Yayılabilir',
    role: 'admin',
  );

  for (final (width, scale) in [
    (1440.0, 1.0),
    (1024.0, 1.0),
    (768.0, 1.0),
    (390.0, 1.0),
    (390.0, 1.5),
    (390.0, 2.0),
  ]) {
    final suffix = scale == 1.0 ? '' : ' ($scale metin ölçeği)';
    testWidgets(
      '${width.toInt()} px sonuç ve event alanı kullanılabilir$suffix',
      (tester) async {
        await viewport(tester, width);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: AdminDashboardScreen(
              user: admin,
              onSignOut: () {},
              onRun: (scenario, profile) async =>
                  fixture(scenario: scenario, profile: profile),
            ),
          ),
        );
        await tapText(tester, 'Busier');
        await tapText(tester, 'PDF');
        await tapText(tester, 'Simülasyonu başlat');
        final view = find.byType(SimulationResultView);
        final table = find.byType(SimulationEventTable);
        final eventBounds = tester.getRect(table);
        expect(eventBounds.width, lessThanOrEqualTo(1280));
        expect(eventBounds.center.dx, closeTo(width / 2, 0.01));
        if (width >= 1024) {
          expect(tester.getSize(view).width, lessThan(eventBounds.width));
          expect(
            tester.getTopLeft(find.text('Simülasyon öncesi')).dy,
            tester.getTopLeft(find.text('Simülasyon sonrası')).dy,
          );
        } else if (width == 390) {
          expect(
            tester.getTopLeft(find.text('Simülasyon öncesi')).dy,
            lessThan(tester.getTopLeft(find.text('Simülasyon sonrası')).dy),
          );
        }
        final uuid = tester.getRect(find.text(runId));
        expect(uuid.left, greaterThanOrEqualTo(0));
        expect(uuid.right, lessThanOrEqualTo(width));
        final copy = find.bySemanticsLabel('Run ID kopyala');
        await tester.ensureVisible(copy);
        await tester.pumpAndSettle();
        expect(copy.hitTestable(), findsOneWidget);
        await tester.ensureVisible(table);
        await tester.pumpAndSettle();
        final scroller = tester.widget<SingleChildScrollView>(
          find.descendant(
            of: table,
            matching: find.byType(SingleChildScrollView),
          ),
        );
        expect(scroller.scrollDirection, Axis.horizontal);
        final position = scroller.controller!.position;
        if (width == 390 && scale == 1.0) {
          expect(position.maxScrollExtent, greaterThan(0));
          final scrollable = find.descendant(
            of: table,
            matching: find.byType(SingleChildScrollView),
          );
          await tester.drag(scrollable, const Offset(-160, 0));
          await tester.pumpAndSettle();
          expect(position.pixels, greaterThan(0));
          scroller.controller!.jumpTo(0);
          final semantics = find.byKey(const ValueKey('event-table-content'));
          Focus.of(tester.element(semantics)).requestFocus();
          await tester.pump();
          await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
          await tester.pumpAndSettle();
          expect(position.pixels, greaterThan(0));
        } else if (width != 390) {
          expect(position.maxScrollExtent, 0);
        } else {
          expect(position.maxScrollExtent, greaterThan(0));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
