import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/theme/app_theme.dart';
import 'package:demandsense_bus/models/demand_result.dart';
import 'package:demandsense_bus/widgets/demand_indicator.dart';
import 'package:demandsense_bus/widgets/empty_view.dart';
import 'package:demandsense_bus/widgets/error_view.dart';
import 'package:demandsense_bus/widgets/line_badge.dart';
import 'package:demandsense_bus/widgets/loading_view.dart';

Widget buildTestApp(Widget child) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: Scaffold(body: child),
  );
}

void main() {
  group('DemandIndicator', () {
    for (final category in DemandCategory.values) {
      testWidgets('Displays ${category.name} category', (tester) async {
        await tester.pumpWidget(
          buildTestApp(DemandIndicator(category: category)),
        );

        expect(find.text(category.displayText), findsOneWidget);

        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Shared widgets', () {
    testWidgets('Displays loading message', (tester) async {
      await tester.pumpWidget(
        buildTestApp(const LoadingView(message: 'Hatlar yükleniyor...')),
      );

      expect(find.text('Hatlar yükleniyor...'), findsOneWidget);

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('Displays empty state and calls retry', (tester) async {
      var retryCalled = false;

      await tester.pumpWidget(
        buildTestApp(
          EmptyView(
            title: 'Hat bulunamadı',
            message: 'Gösterilecek hat yok.',
            onRetry: () {
              retryCalled = true;
            },
          ),
        ),
      );

      expect(find.text('Hat bulunamadı'), findsOneWidget);

      expect(find.text('Gösterilecek hat yok.'), findsOneWidget);

      await tester.tap(find.text('Yenile'));
      await tester.pump();

      expect(retryCalled, isTrue);
    });

    testWidgets('Displays error state and calls retry', (tester) async {
      var retryCalled = false;

      await tester.pumpWidget(
        buildTestApp(
          ErrorView(
            message: 'Bağlantı kurulamadı.',
            onRetry: () {
              retryCalled = true;
            },
          ),
        ),
      );

      expect(find.text('Bir sorun oluştu'), findsOneWidget);

      expect(find.text('Bağlantı kurulamadı.'), findsOneWidget);

      await tester.tap(find.text('Tekrar dene'));
      await tester.pump();

      expect(retryCalled, isTrue);
    });

    testWidgets('Displays bus line code', (tester) async {
      await tester.pumpWidget(buildTestApp(const LineBadge(code: '19K')));

      expect(find.text('19K'), findsOneWidget);
    });
  });
}
