import 'package:cacao_app_prototype/core/widgets/record_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final width in [320.0, 360.0]) {
    testWidgets('record card fits a $width pixel phone with large text', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 568),
                textScaler: const TextScaler.linear(1.3),
              ),
              child: ListView(
                padding: recordPagePadding,
                children: const [
                  RecordCard(
                    title: 'Very long cacao bean product name and quantity 12 kg +3 more',
                    status: StatusChip(status: RecordStatus.partiallyReceived),
                    subtitle: Text(
                      'A very long supplier name that should stay readable',
                    ),
                    code: 'REQ-20261212-0001',
                    body: RecordProgress(
                      label: '6 of 12 kg delivered',
                      value: .5,
                    ),
                  ),
                  SizedBox(height: 12),
                  EmptyState(
                    message: 'No deliveries expected',
                    detail:
                        'New purchases will appear here when delivery is due.',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('6 of 12 kg delivered'), findsOneWidget);
    });
  }
}
