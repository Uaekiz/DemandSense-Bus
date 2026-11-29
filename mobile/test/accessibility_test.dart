import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/app.dart';
import 'package:demandsense_bus/services/mock_service_factory.dart';

void main() {
  testWidgets('Login controls meet Android tap target guidelines', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    try {
      await tester.pumpWidget(
        DemandSenseApp(services: MockServiceFactory.create(), isMockMode: true),
      );

      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Login interactive controls have accessibility labels', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();

    try {
      await tester.pumpWidget(
        DemandSenseApp(services: MockServiceFactory.create(), isMockMode: true),
      );

      await tester.pumpAndSettle();

      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    } finally {
      semantics.dispose();
    }
  });
}
