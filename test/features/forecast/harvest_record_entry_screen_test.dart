import 'dart:async';

import 'package:cacao_app_prototype/features/forecast/presentation/forecast_screen.dart';
import 'package:cacao_app_prototype/features/forecast/presentation/harvest_record_entry_screen.dart';
import 'package:cacao_app_prototype/models/harvest_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final _weight = find.widgetWithText(TextFormField, 'Actual weight (kg)');
final _save = find.widgetWithText(FilledButton, 'Save');

void main() {
  testWidgets('opens harvest entry from Harvest Outlook', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ForecastScreen(
          loadHistory: () async => [],
          loadStoredForecast: (_) async => null,
          loadStaffProfile: () async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Record harvest'));
    await tester.pumpAndSettle();

    expect(find.byType(HarvestRecordEntryScreen), findsOneWidget);
    expect(_weight, findsOneWidget);
  });

  testWidgets('rejects invalid weights and saves a recorded zero', (
    tester,
  ) async {
    final records = <HarvestRecord>[];
    await tester.pumpWidget(
      MaterialApp(
        home: HarvestRecordEntryScreen(
          currentUid: () => 'staff-uid',
          newRecordId: () => 'zero-id',
          saveRecord: (record) async => records.add(record),
        ),
      ),
    );

    await tester.tap(_save);
    await tester.pump();
    expect(find.text('Enter the actual weight.'), findsOneWidget);
    for (final invalid in ['-1', '0.0001', '1.2345']) {
      await tester.enterText(_weight, invalid);
      await tester.tap(_save);
      await tester.pump();
      expect(
        find.text('Enter 0 or more kg, using up to 3 decimal places.'),
        findsOneWidget,
      );
    }
    expect(records, isEmpty);

    await tester.enterText(_weight, '0');
    await tester.tap(_save);
    await tester.pumpAndSettle();
    expect(records.single.weightG, 0);
  });

  testWidgets('waits for save confirmation and reuses the record on retry', (
    tester,
  ) async {
    final records = <HarvestRecord>[];
    final requests = <Completer<void>>[];
    bool? saved;
    var idCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                saved = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => HarvestRecordEntryScreen(
                      currentUid: () => 'staff-uid',
                      newRecordId: () => 'record-${++idCount}',
                      saveRecord: (record) {
                        records.add(record);
                        requests.add(Completer<void>());
                        return requests.last.future;
                      },
                    ),
                  ),
                );
              },
              child: const Text('Open form'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('April').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Harvest year'),
      '2025',
    );
    await tester.enterText(_weight, '12.345');
    await tester.tap(_save);
    await tester.pump();

    final first = records.single;
    expect(first.id, 'record-1');
    expect(first.periodMonth, '2025-04');
    expect(first.weightG, 12345);
    expect(first.recordedBy, 'staff-uid');
    expect(first.supplierId, isNull);
    final saving = find.widgetWithText(FilledButton, 'Saving…');
    expect(tester.widget<FilledButton>(saving).onPressed, isNull);
    expect(saved, isNull);

    requests.first.completeError(StateError('Save failed'));
    await tester.pump();
    expect(
      find.textContaining('Could not save the harvest record'),
      findsOneWidget,
    );
    expect(saved, isNull);

    await tester.tap(_save);
    await tester.pump();
    expect(records, hasLength(2));
    expect(records.last, same(first));
    expect(records.last.recordedAt, first.recordedAt);
    expect(idCount, 1);
    expect(saved, isNull);

    requests.last.complete();
    await tester.pumpAndSettle();
    expect(saved, isTrue);
    expect(find.byType(HarvestRecordEntryScreen), findsNothing);
  });

  testWidgets('requires a signed-in user before creating a record', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: HarvestRecordEntryScreen(
          currentUid: () => null,
          newRecordId: () => throw StateError('Unexpected new record ID'),
          saveRecord: (_) async => fail('Unexpected save'),
        ),
      ),
    );
    await tester.enterText(_weight, '1');
    await tester.tap(_save);
    await tester.pump();
    expect(find.text('Sign in to record a harvest.'), findsOneWidget);
  });
}
