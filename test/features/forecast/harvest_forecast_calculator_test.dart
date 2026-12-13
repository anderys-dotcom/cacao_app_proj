import 'package:cacao_app_prototype/features/forecast/domain/harvest_forecast_calculator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('averages 840 kg and 960 kg to 900 kg', () {
    final june = calculateHarvestForecast(
      referenceMonth: '2026-05',
      history: [
        (periodMonth: '2024-06', weightG: 840000),
        (periodMonth: '2025-06', weightG: 960000),
      ],
    ).first;

    expect(june.periodMonth, '2026-06');
    expect(june.calculatedSupplyG, 900000);
    expect(june.matchingYears, 2);
    expect(june.isLowConfidence, isFalse);
  });

  test('adds all supplier records before averaging monthly totals', () {
    final june = calculateHarvestForecast(
      referenceMonth: '2026-05',
      history: [
        (periodMonth: '2024-06', weightG: 300000), // Supplier A
        (periodMonth: '2024-06', weightG: 540000), // Supplier B
        (periodMonth: '2025-06', weightG: 200000), // Supplier A
        (periodMonth: '2025-06', weightG: 360000), // Supplier B
        (periodMonth: '2025-06', weightG: 400000), // Supplier C
        (periodMonth: '2025-09', weightG: 2000000),
      ],
    ).first;

    expect(june.calculatedSupplyG, 900000);
    expect(june.matchingYears, 2);
  });

  test('returns an empty estimate for every month with no history', () {
    final outlook = calculateHarvestForecast(
      referenceMonth: '2026-05',
      history: [],
      annualMonthlyAverageG: 1000000,
    );

    expect(outlook.map((month) => month.periodMonth), [
      '2026-06',
      '2026-07',
      '2026-08',
    ]);
    for (final month in outlook) {
      expect(month.calculatedSupplyG, isNull);
      expect(month.matchingYears, 0);
      expect(month.isLowConfidence, isFalse);
      expect(month.season, isNull);
    }
  });

  test('flags a single matching year and ignores nonmatching months', () {
    final outlook = calculateHarvestForecast(
      referenceMonth: '2026-05',
      history: [
        (periodMonth: '2025-06', weightG: 300000),
        (periodMonth: '2025-06', weightG: 540000),
        (periodMonth: '2024-09', weightG: 960000),
      ],
    );

    expect(outlook.first.calculatedSupplyG, 840000);
    expect(outlook.first.matchingYears, 1);
    expect(outlook.first.isLowConfidence, isTrue);
    expect(outlook[1].calculatedSupplyG, isNull);
    expect(outlook[1].matchingYears, 0);
  });

  test('counts a recorded zero and keeps it distinct from missing data', () {
    final outlook = calculateHarvestForecast(
      referenceMonth: '2026-05',
      annualMonthlyAverageG: 1000000,
      history: [
        (periodMonth: '2025-06', weightG: 0),
        (periodMonth: '2024-07', weightG: 0),
        (periodMonth: '2025-07', weightG: 900000),
      ],
    );

    expect(outlook[0].calculatedSupplyG, 0);
    expect(outlook[0].matchingYears, 1);
    expect(outlook[0].isLowConfidence, isTrue);
    expect(outlook[0].season, HarvestSeason.lean);
    expect(outlook[1].calculatedSupplyG, 450000);
    expect(outlook[1].matchingYears, 2);
    expect(outlook[2].calculatedSupplyG, isNull);
  });

  test('rolls over from December and uses only earlier years of history', () {
    final outlook = calculateHarvestForecast(
      referenceMonth: '2026-12',
      history: [
        (periodMonth: '2025-01', weightG: 840000),
        (periodMonth: '2026-01', weightG: 960000),
        (periodMonth: '2027-01', weightG: 1000000),
        (periodMonth: '2028-01', weightG: 2000000),
        (periodMonth: '2026-02', weightG: 610000),
        (periodMonth: '2026-03', weightG: 720000),
      ],
    );

    expect(outlook.map((month) => month.periodMonth), [
      '2027-01',
      '2027-02',
      '2027-03',
    ]);
    expect(outlook.map((month) => month.calculatedSupplyG), [
      900000,
      610000,
      720000,
    ]);
    expect(outlook.first.matchingYears, 2);
  });

  const seasonCases = {
    699999: HarvestSeason.lean,
    700000: HarvestSeason.normal,
    1000000: HarvestSeason.normal,
    1200000: HarvestSeason.normal,
    1200001: HarvestSeason.peak,
  };
  for (final seasonCase in seasonCases.entries) {
    test('classifies ${seasonCase.key} g as ${seasonCase.value.name}', () {
      final june = calculateHarvestForecast(
        referenceMonth: '2026-05',
        annualMonthlyAverageG: 1000000,
        history: [(periodMonth: '2025-06', weightG: seasonCase.key)],
      ).first;

      expect(june.season, seasonCase.value);
    });
  }

  test('leaves season unclassified when reference is missing or zero', () {
    for (final average in [null, 0]) {
      final june = calculateHarvestForecast(
        referenceMonth: '2026-05',
        annualMonthlyAverageG: average,
        history: [(periodMonth: '2025-06', weightG: 900000)],
      ).first;

      expect(june.calculatedSupplyG, 900000);
      expect(june.season, isNull);
    }
  });

  test('rounds half grams up and uses the exact mean for thresholds', () {
    final june = calculateHarvestForecast(
      referenceMonth: '2026-05',
      annualMonthlyAverageG: 1000,
      history: [
        (periodMonth: '2024-06', weightG: 699),
        (periodMonth: '2025-06', weightG: 700),
      ],
    ).first;

    expect(june.calculatedSupplyG, 700);
    expect(june.season, HarvestSeason.lean);
  });

  test('rejects a malformed calendar month and negative harvest weight', () {
    expect(
      () => calculateHarvestForecast(referenceMonth: '2026-13', history: []),
      throwsFormatException,
    );
    expect(
      () => calculateHarvestForecast(
        referenceMonth: '2026-05',
        history: [(periodMonth: '2025-06', weightG: -1)],
      ),
      throwsArgumentError,
    );
  });
}
