import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cacao_app_prototype/data/forecasting_repository.dart';
import 'package:cacao_app_prototype/features/forecast/presentation/forecast_screen.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/forecast.dart';
import 'package:cacao_app_prototype/models/harvest_record.dart';

void main() {
  final cases =
      <
        ({
          String name,
          List<int> years,
          bool edited,
          int? demand,
          String? label,
        })
      >[
        (
          name: 'all high',
          years: [3, 3, 3],
          edited: false,
          demand: null,
          label: 'High confidence',
        ),
        (
          name: 'mixed',
          years: [3, 2, 1],
          edited: false,
          demand: null,
          label: 'Medium confidence',
        ),
        (
          name: 'all low',
          years: [1, 1, 1],
          edited: false,
          demand: null,
          label: 'Low confidence',
        ),
        (
          name: 'edited prediction',
          years: [3, 3, 3],
          edited: true,
          demand: null,
          label: 'Edited',
        ),
        (
          name: 'demand above supply',
          years: [3, 3, 3],
          edited: false,
          demand: 100000,
          label: 'Demand exceeds supply',
        ),
        (
          name: 'demand below supply',
          years: [3, 3, 3],
          edited: false,
          demand: 20000,
          label: 'Supply covers demand',
        ),
        (
          name: 'no demand',
          years: [3, 3, 3],
          edited: false,
          demand: null,
          label: 'Estimated supply (kg)',
        ),
        (
          name: 'empty history',
          years: [0, 0, 0],
          edited: false,
          demand: null,
          label: 'Your harvest story starts here',
        ),
      ];

  for (final scenario in cases) {
    testWidgets('outlook state: ${scenario.name}', (tester) async {
      tester.view.physicalSize = const Size(440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final history = <HarvestRecord>[];
      for (var month = 1; month <= 3; month++) {
        for (var offset = 0; offset < scenario.years[month - 1]; offset++) {
          final year = 2026 - offset;
          history.add(
            HarvestRecord(
              id: '$year-$month',
              periodMonth: '$year-${month.toString().padLeft(2, '0')}',
              weightG: 60000,
              recordedBy: 'staff',
              recordedAt: Timestamp.fromDate(DateTime.utc(year, month + 1, 1)),
            ),
          );
        }
      }
      await tester.pumpWidget(
        MaterialApp(
          home: ForecastScreen(
            now: () => DateTime(2026, 12),
            loadHistory: () async => history,
            loadStoredForecast: (month) async =>
                scenario.edited || scenario.demand != null
                ? Forecast(
                    periodMonth: month,
                    calculatedSupplyG: 60000,
                    predictedSupplyG: scenario.edited ? 65000 : 60000,
                    source: scenario.edited
                        ? ForecastSource.manual
                        : ForecastSource.calculated,
                    expectedDemandG: scenario.demand,
                    generatedAt: Timestamp.fromDate(DateTime(2026, 12)),
                  )
                : null,
            loadStaffProfile: () async => null,
            saveCalculated: (_, _) async => ForecastBaselineUpdate.unchanged,
            saveManual: (_, _, _) async {},
            savePlanningDemand: (_, _, _) async {},
            recordEntryBuilder: (_) => const SizedBox.shrink(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(scenario.label!), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }
}
