import 'dart:async';
import 'package:fl_chart/fl_chart.dart';

import 'package:cacao_app_prototype/data/forecasting_repository.dart';
import 'package:cacao_app_prototype/features/forecast/presentation/forecast_screen.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/forecast.dart';
import 'package:cacao_app_prototype/models/harvest_record.dart';
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Finder _inMonth(String periodMonth, String text) => find.descendant(
  of: find.byKey(ValueKey(periodMonth)),
  matching: find.text(text),
);

HarvestRecord _record(String month, int grams, {String? id}) => HarvestRecord(
  id: id ?? '$month-$grams',
  periodMonth: month,
  weightG: grams,
  recordedBy: 'staff-fixture',
  recordedAt: Timestamp.fromDate(DateTime.utc(2026, 12)),
);

DateTime _december() => DateTime(2026, 12, 10);

Future<Forecast?> _noStoredForecast(String _) async => null;
Future<AppUser?> _noProfile() async => null;

ForecastScreen _screen({
  required Future<List<HarvestRecord>> Function() loadHistory,
  Future<Forecast?> Function(String) loadStoredForecast = _noStoredForecast,
  Future<AppUser?> Function() loadStaffProfile = _noProfile,
  Future<ForecastBaselineUpdate> Function(String, int)? saveCalculated,
  Future<void> Function(String, int, String?)? saveManual,
  WidgetBuilder? recordEntryBuilder,
}) => ForecastScreen(
  now: _december,
  loadHistory: loadHistory,
  loadStoredForecast: loadStoredForecast,
  loadStaffProfile: loadStaffProfile,
  saveCalculated:
      saveCalculated ??
      (_, _) async => throw StateError('Unexpected forecast write'),
  saveManual:
      saveManual ??
      (_, _, _) async => throw StateError('Unexpected manual write'),
  recordEntryBuilder: recordEntryBuilder ?? (_) => const SizedBox.shrink(),
);

Forecast _saved(
  String month,
  int predictionG, {
  int? baselineG,
  bool manual = false,
}) => Forecast(
  periodMonth: month,
  predictedSupplyG: predictionG,
  calculatedSupplyG: baselineG,
  source: manual ? ForecastSource.manual : ForecastSource.calculated,
  generatedAt: Timestamp.fromDate(_december()),
);

AppUser _staff(UserRole role) => AppUser(
  uid: 'staff-fixture',
  name: 'Staff fixture',
  username: 'test-staff',
  email: 'staff@example.test',
  role: role,
  createdAt: Timestamp.fromDate(_december()),
);

void main() {
  testWidgets('forecasts from harvest records beyond the first 50', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final history = Completer<List<HarvestRecord>>();
    await tester.pumpWidget(
      MaterialApp(home: _screen(loadHistory: () => history.future)),
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Insufficient history'), findsNothing);
    history.complete([
      for (var index = 0; index < 51; index++)
        _record('2026-10', 1000, id: 'recent-$index'),
      _record('2026-02', 0),
      _record('2026-01', 960000),
      _record('2025-01', 300000),
      _record('2025-01', 540000),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('Harvest Outlook'), findsOneWidget);
    expect(find.text('Sample data'), findsNothing);
    expect(find.text('As of December 2026'), findsOneWidget);
    expect(_inMonth('2027-01', 'January 2027'), findsOneWidget);
    expect(_inMonth('2027-01', '900 kg'), findsOneWidget);
    expect(_inMonth('2027-01', 'Normal season'), findsNothing);
    expect(_inMonth('2027-02', 'February 2027'), findsOneWidget);
    expect(_inMonth('2027-02', '0 kg'), findsOneWidget);
    expect(_inMonth('2027-02', 'Lean season'), findsNothing);
    expect(_inMonth('2027-02', 'Low confidence'), findsOneWidget);
    expect(_inMonth('2027-03', 'March 2027'), findsOneWidget);
    expect(_inMonth('2027-03', 'Insufficient history'), findsOneWidget);
    expect(find.text('Estimated supply (kg)'), findsOneWidget);
    expect(find.byKey(const ValueKey('2027-04')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'shows insufficient history for all three months after an empty read',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: _screen(loadHistory: () async => [])),
      );
      await tester.pumpAndSettle();
      expect(find.text('Insufficient history'), findsNWidgets(3));
      expect(find.text('0 kg'), findsNothing);
      expect(find.text('Estimated supply (kg)'), findsNothing);
    },
  );

  testWidgets('distinguishes load failure from empty history and can retry', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: _screen(
          loadHistory: () async {
            if (++attempts == 1) throw StateError('Firestore unavailable');
            return [_record('2025-01', 12340)];
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    final error = find.text('Could not load harvest history from Firestore.');
    expect(error, findsOneWidget);
    expect(find.text('Insufficient history'), findsNothing);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(_inMonth('2027-01', '12.34 kg'), findsOneWidget);
  });

  testWidgets('reloads history after a confirmed record save', (tester) async {
    final records = <HarvestRecord>[];
    var reads = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: _screen(
          loadHistory: () async {
            reads++;
            return [...records];
          },
          recordEntryBuilder: (context) => Scaffold(
            body: TextButton(
              onPressed: () {
                records.add(_record('2026-01', 480000));
                Navigator.of(context).pop(true);
              },
              child: const Text('Confirm test save'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(_inMonth('2027-01', 'Insufficient history'), findsOneWidget);
    await tester.tap(find.text('Record harvest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm test save'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(_inMonth('2027-01', '480 kg'), findsOneWidget);
    expect(find.text('Harvest record saved.'), findsOneWidget);
  });

  testWidgets('saves the zero baseline and skips a missing month', (
    tester,
  ) async {
    final requested = <(String, int)>[];
    final pending = Completer<ForecastBaselineUpdate>();
    await tester.pumpWidget(
      MaterialApp(
        home: _screen(
          loadHistory: () async => [
            _record('2026-01', 900000),
            _record('2026-02', 0),
          ],
          saveCalculated: (month, grams) async {
            requested.add((month, grams));
            return month == '2027-02'
                ? pending.future
                : ForecastBaselineUpdate.unchanged;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save forecast'));
    await tester.pump();
    expect(requested, [('2027-01', 900000), ('2027-02', 0)]);
    expect(find.text('Forecast saved for 2 months.'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Saving forecast…'),
          )
          .onPressed,
      isNull,
    );
    pending.complete(ForecastBaselineUpdate.created);
    await tester.pumpAndSettle();
    expect(find.text('Forecast saved for 2 months.'), findsOneWidget);
  });

  testWidgets(
    'reports partial and total failures separately from loading and harvest entry',
    (tester) async {
      var failBoth = false;
      await tester.pumpWidget(
        MaterialApp(
          home: _screen(
            loadHistory: () async => [
              _record('2026-01', 1),
              _record('2026-02', 2),
            ],
            saveCalculated: (month, _) async {
              if (month == '2027-02' || failBoth) throw StateError('Offline');
              return ForecastBaselineUpdate.created;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save forecast'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Saved 1 of 2 forecast months. Could not save: February 2027.',
        ),
        findsOneWidget,
      );
      expect(find.text('Forecast saved for 2 months.'), findsNothing);
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
          .removeCurrentSnackBar();
      failBoth = true;
      await tester.tap(find.text('Save forecast'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not save forecast for January 2027, February 2027.'),
        findsOneWidget,
      );
      expect(
        find.text('Could not load harvest history from Firestore.'),
        findsNothing,
      );
      expect(find.text('Harvest record saved.'), findsNothing);
    },
  );

  testWidgets(
    'loads only the displayed IDs and uses a manual prediction in the chart and card',
    (tester) async {
      final loaded = <String>[];
      final requested = <(String, int)>[];
      var january = _saved('2027-01', 450000, baselineG: 840000, manual: true);
      await tester.pumpWidget(
        MaterialApp(
          home: _screen(
            loadHistory: () async => [
              _record('2026-01', 900000),
              _record('2026-02', 900000),
            ],
            loadStoredForecast: (month) async {
              loaded.add(month);
              return month == '2027-01' ? january : null;
            },
            loadStaffProfile: () async => _staff(UserRole.procurementOfficer),
            saveCalculated: (month, grams) async {
              requested.add((month, grams));
              if (month == '2027-01') {
                january = _saved(month, 450000, baselineG: grams, manual: true);
              }
              return ForecastBaselineUpdate.updated;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(loaded, ['2027-01', '2027-02', '2027-03']);
      expect(_inMonth('2027-01', '450 kg'), findsOneWidget);
      expect(
        _inMonth('2027-01', 'Calculated baseline: 900 kg'),
        findsOneWidget,
      );
      expect(_inMonth('2027-01', 'Manual override'), findsOneWidget);
      expect(find.text('Edit prediction'), findsNothing);
      expect(find.byType(BarChart), findsOneWidget);

      await tester.tap(find.text('Save forecast'));
      await tester.pumpAndSettle();
      expect(requested, [('2027-01', 900000), ('2027-02', 900000)]);
      expect(_inMonth('2027-01', '450 kg'), findsOneWidget);
      expect(_inMonth('2027-01', 'Manual override'), findsOneWidget);
    },
  );

  testWidgets(
    'admin can validate and save a manual prediction on a saved month',
    (tester) async {
      var january = _saved('2027-01', 900000, baselineG: 900000);
      final manualWrites = <(String, int, String?)>[];
      final pending = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: _screen(
            loadHistory: () async => [
              _record('2026-01', 900000),
              _record('2026-02', 100000),
            ],
            loadStoredForecast: (month) async =>
                month == '2027-01' ? january : null,
            loadStaffProfile: () async => _staff(UserRole.admin),
            saveManual: (month, grams, note) async {
              manualWrites.add((month, grams, note));
              await pending.future;
              january = _saved(month, grams, baselineG: 900000, manual: true);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit prediction'), findsOneWidget);
      expect(_inMonth('2027-01', 'Edit prediction'), findsOneWidget);
      await tester.ensureVisible(find.text('Edit prediction'));
      await tester.tap(find.text('Edit prediction'));
      await tester.pumpAndSettle();
      final weight = find.widgetWithText(TextFormField, 'Prediction (kg)');
      for (final invalid in ['', '-1', '0.0001']) {
        await tester.enterText(weight, invalid);
        await tester.tap(find.text('Save prediction'));
        await tester.pumpAndSettle();
        expect(
          find.text('Enter 0 or more kg, using up to 3 decimal places.'),
          findsOneWidget,
        );
      }
      expect(manualWrites, isEmpty);
      await tester.enterText(weight, '0');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Adjustment note (optional)'),
        ' Confirmed ',
      );
      await tester.tap(find.text('Save prediction'));
      await tester.pump();
      expect(manualWrites, [('2027-01', 0, 'Confirmed')]);
      expect(find.text('Manual prediction saved.'), findsNothing);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Manual prediction saved.'), findsOneWidget);
      expect(_inMonth('2027-01', '0 kg'), findsOneWidget);
      expect(
        _inMonth('2027-01', 'Calculated baseline: 900 kg'),
        findsOneWidget,
      );
    },
  );

  testWidgets('reports a stored forecast read failure without enabling saves', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: _screen(
          loadHistory: () async => [_record('2026-01', 1)],
          loadStoredForecast: (_) async =>
              throw StateError('Forecast read failed'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Could not load saved forecasts from Firestore.'),
      findsOneWidget,
    );
    expect(
      find.text('Could not load harvest history from Firestore.'),
      findsNothing,
    );
    expect(find.text('Save forecast'), findsNothing);
    expect(find.text('Record harvest'), findsOneWidget);
  });
}
