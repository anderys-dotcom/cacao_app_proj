import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/features/forecast/debug/harvest_history_tools.dart';
import 'package:cacao_app_prototype/features/forecast/domain/harvest_forecast_calculator.dart';

void main() {
  test('history covers 35 months and produces three matching years', () {
    final records = HarvestHistoryTools.records('staff-uid');
    expect(records, hasLength(35));
    expect(records.first.periodMonth, '2024-01');
    expect(records.last.periodMonth, '2026-11');
    expect(records.map((r) => r.id).toSet(), hasLength(35));
    for (final record in records) {
      expect(record.weightG, inInclusiveRange(25000, 130000));
      expect(record.weightG % 100, 0);
      expect(record.supplierId, isNull);
      expect(record.recordedBy, 'staff-uid');
    }
    final forecasts = calculateHarvestForecast(
      history: records.map(
        (r) => (periodMonth: r.periodMonth, weightG: r.weightG),
      ),
      referenceMonth: '2026-12',
    );
    expect(forecasts.map((f) => f.periodMonth), [
      '2027-01',
      '2027-02',
      '2027-03',
    ]);
    expect(forecasts.map((f) => f.matchingYears), [3, 3, 3]);
  });
}
