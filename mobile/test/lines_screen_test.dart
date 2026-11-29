import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:demandsense_bus/core/network/api_exception.dart';
import 'package:demandsense_bus/core/theme/app_theme.dart';
import 'package:demandsense_bus/models/bus_line.dart';
import 'package:demandsense_bus/models/user.dart';
import 'package:demandsense_bus/screens/lines/lines_screen.dart';
import 'package:demandsense_bus/services/transit_service.dart';

class FakeTransitService implements TransitService {
  final Future<List<BusLine>> Function() loadLines;

  FakeTransitService({required this.loadLines});

  @override
  Future<List<BusLine>> getLines() {
    return loadLines();
  }

  @override
  Future<BusLine> getLineDetail(int lineId) {
    throw UnimplementedError();
  }
}

Widget buildScreen(TransitService service) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    home: LinesScreen(
      user: const User(
        id: 1,
        email: 'demo@demandsense.local',
        displayName: 'Demo User',
        role: 'user',
      ),
      transitService: service,
      onLogout: () {},
      onLineSelected: (_, _) {},
      isMockMode: true,
    ),
  );
}

void main() {
  testWidgets('Displays loading state', (tester) async {
    final completer = Completer<List<BusLine>>();

    await tester.pumpWidget(
      buildScreen(FakeTransitService(loadLines: () => completer.future)),
    );

    expect(find.text('Hatlar yükleniyor...'), findsOneWidget);

    completer.complete([]);

    await tester.pumpAndSettle();
  });

  testWidgets('Displays empty line list', (tester) async {
    await tester.pumpWidget(
      buildScreen(FakeTransitService(loadLines: () async => [])),
    );

    await tester.pumpAndSettle();

    expect(find.text('Hat bulunamadı'), findsOneWidget);
  });

  testWidgets('Displays error and supports retry', (tester) async {
    var requestCount = 0;

    final service = FakeTransitService(
      loadLines: () async {
        requestCount++;

        if (requestCount == 1) {
          throw const ApiException(
            code: 'NETWORK_ERROR',
            message: 'Connection failed.',
          );
        }

        return const [BusLine(id: 1, code: '19K', name: 'Kampüs / Merkez')];
      },
    );

    await tester.pumpWidget(buildScreen(service));

    await tester.pumpAndSettle();

    expect(find.text('Bir sorun oluştu'), findsOneWidget);

    final retryButton = find.text('Tekrar dene');

    await tester.ensureVisible(retryButton);
    await tester.tap(retryButton);
    await tester.pumpAndSettle();

    expect(requestCount, 2);
    expect(find.text('19K'), findsOneWidget);
  });
}
