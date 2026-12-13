import 'package:cacao_app_prototype/data/weekly_purchasing.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('purchase week starts Monday at midnight in Manila', () {
    final boundary = DateTime.utc(2026, 12, 6, 16);
    expect(purchasingWeek(boundary), boundary);
    expect(
      purchasingWeek(boundary.subtract(const Duration(milliseconds: 1))),
      boundary.subtract(const Duration(days: 7)),
    );
    expect(purchasingWeek(DateTime.utc(2026, 12, 11)), boundary);
    expect(manilaCalendarTime(boundary), DateTime.utc(2026, 12, 7));
  });
}
