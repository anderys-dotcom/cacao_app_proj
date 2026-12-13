import 'package:cacao_app_prototype/features/inventory/batch_code.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('format uses date, first letter and daily sequence', () {
    expect(
      BatchCodes.format('A2345678', DateTime(2026, 12, 10), 1),
      'FB-261210-A1',
    );
    expect(
      BatchCodes.format('9B345678', DateTime(2026, 12, 10), 12),
      'FB-261210-B12',
    );
    expect(
      BatchCodes.format('23456789', DateTime(2026, 12, 11), 1),
      'FB-261211-A1',
    );
    expect(
      BatchCodes.format('C2345678', DateTime(2026, 12, 10), 1),
      isNot(BatchCodes.format('D2345678', DateTime(2026, 12, 10), 1)),
    );
  });
}
