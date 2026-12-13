import 'package:cacao_app_prototype/features/inventory/presentation/fermentation_notice.dart';
import 'package:cacao_app_prototype/features/inventory/presentation/inventory_screen.dart';
import 'package:cacao_app_prototype/models/fermentation_batch.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('shows the difference before saving wet beans', (tester) async {
    await tester.pumpWidget(MaterialApp(home: StartBatchScreen(
      batches: Stream.value(const []))));
    await tester.enterText(find.widgetWithText(TextField, 'Weight on purchase receipt (kg)'), '50');
    final actual = find.widgetWithText(TextField, 'Wet weight (kg)');
    await tester.enterText(actual, '48.5');
    await tester.pump();
    expect(find.text('Shortage: 1.500 kg'), findsOneWidget);
    await tester.enterText(actual, '51');
    await tester.pump();
    expect(find.text('Excess: 1 kg'), findsOneWidget);
    await tester.enterText(actual, '50');
    await tester.pump();
    expect(find.text('Weights match'), findsOneWidget);
  });

  testWidgets('a due notification clears when processing ends', (tester) async {
    final start = DateTime.now().subtract(const Duration(hours: 2));
    Widget notice(FermentationStatus status) => MaterialApp(
      home: BatchDeadlineNotice(batches: [
        FermentationBatch(
          id: 'demo',
          userId: 'operator',
          wetWeightG: 50000,
          startedAt: Timestamp.fromDate(start),
          durationHours: 1,
          endsAt: Timestamp.fromDate(start.add(const Duration(hours: 1))),
          status: status,
          boxNumber: 'EX-box2',
        ),
      ]),
    );
    await tester.pumpWidget(notice(FermentationStatus.fermenting));
    expect(find.textContaining('Box 2'), findsOneWidget);
    expect(find.textContaining('EX-box2'), findsNothing);
    await tester.pumpWidget(notice(FermentationStatus.done));
    expect(find.textContaining('Box 2'), findsNothing);
  });
}
