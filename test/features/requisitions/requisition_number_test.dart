import 'package:cacao_app_prototype/features/requisitions/requisition_number.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('independent registered codes separate same-day offline sequences', () {
    final day = DateTime(2026, 12, 9);
    final ids = {
      for (final code in ['ABCD2345', 'WXYZ6789'])
        for (var sequence = 1; sequence <= 100; sequence++)
          RequisitionNumbers.format(code, day, sequence),
    };
    expect(ids, hasLength(200));
    expect(ids, contains('REQ-ABCD2345-20261209-0001'));
  });
  test('registration retries a taken code', () async {
    final candidates = ['ABCD2345', 'WXYZ6789'].iterator;
    final code = await RequisitionNumbers.reserveCode(
      (code) async => code == 'WXYZ6789',
      () {
        candidates.moveNext();
        return candidates.current;
      },
    );
    expect(code, 'WXYZ6789');
  });
}
