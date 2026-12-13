import 'package:flutter_test/flutter_test.dart';

import 'package:cacao_app_prototype/core/weights.dart';

void main() {
  group('parseKgToGrams', () {
    test('converts kilograms to integer grams', () {
      expect(parseKgToGrams('7'), 7000);
      expect(parseKgToGrams('7.5'), 7500);
      expect(parseKgToGrams('7,5'), 7500);
      expect(parseKgToGrams('0.125'), 125);
      expect(parseKgToGrams(' 12.050 '), 12050);
    });

    test('rejects empty, malformed and sub-gram values', () {
      expect(parseKgToGrams(''), isNull);
      expect(parseKgToGrams(null), isNull);
      expect(parseKgToGrams('abc'), isNull);
      expect(parseKgToGrams('1.2.3'), isNull);
      expect(parseKgToGrams('1.2345'), isNull);
    });

    test('keeps the sign so validation can report negatives', () {
      expect(parseKgToGrams('-2'), -2000);
    });
  });

  group('formatting', () {
    test('formatKg drops trailing zeros', () {
      expect(formatKg(7000), '7');
      expect(formatKg(7500), '7.5');
      expect(formatKg(125), '0.125');
      expect(formatKg(12050), '12.05');
    });

    test('defect percent is truncated to one decimal', () {
      expect(formatDefectPercent(75, 1000), '7.5%');
      expect(formatDefectPercent(499, 10000), '4.9%');
      expect(formatDefectPercent(500, 10000), '5.0%');
      expect(formatDefectPercent(0, 1000), '0.0%');
    });
  });

  group('validateInspectionWeights', () {
    test('accepts valid weights, including all-defective and none', () {
      expect(
        validateInspectionWeights(totalWeightG: 1000, defectiveWeightG: 0),
        isNull,
      );
      expect(
        validateInspectionWeights(totalWeightG: 1000, defectiveWeightG: 1000),
        isNull,
      );
    });

    test('total of 0 is rejected', () {
      expect(
        validateInspectionWeights(totalWeightG: 0, defectiveWeightG: 0),
        InspectionWeightError.totalNotPositive,
      );
    });

    test('defective greater than total is rejected', () {
      expect(
        validateInspectionWeights(totalWeightG: 1000, defectiveWeightG: 1001),
        InspectionWeightError.defectiveExceedsTotal,
      );
    });

    test('negative and missing values are rejected', () {
      expect(
        validateInspectionWeights(totalWeightG: 1000, defectiveWeightG: -1),
        InspectionWeightError.defectiveNegative,
      );
      expect(
        validateInspectionWeights(totalWeightG: null, defectiveWeightG: 5),
        InspectionWeightError.totalRequired,
      );
      expect(
        validateInspectionWeights(totalWeightG: 1000, defectiveWeightG: null),
        InspectionWeightError.defectiveRequired,
      );
    });
  });
}
