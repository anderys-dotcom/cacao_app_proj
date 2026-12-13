import 'package:flutter_test/flutter_test.dart';

import 'package:cacao_app_prototype/core/grading.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';

InspectionSample sample(
  int totalKg,
  int defectiveG, {
  DateTime? at,
}) => InspectionSample(
  inspectedAt: at ?? DateTime(2026, 1, 1),
  totalWeightG: totalKg * 1000,
  defectiveWeightG: defectiveG,
);

SupplierGrade gradeOfPercent(int hundredths) => gradeForWeights(
  totalWeightG: 10000,
  defectiveWeightG: hundredths,
);

void main() {
  group('delivery grade boundaries', () {
    // 10 kg total, so 1 g of defects = 0.01%.
    test('4.99% is A', () => expect(gradeOfPercent(499), SupplierGrade.a));
    test('5% is B', () => expect(gradeOfPercent(500), SupplierGrade.b));
    test('9.99% is B', () => expect(gradeOfPercent(999), SupplierGrade.b));
    test('10% is C', () => expect(gradeOfPercent(1000), SupplierGrade.c));
    test('14.99% is C', () => expect(gradeOfPercent(1499), SupplierGrade.c));
    test('15% is D', () => expect(gradeOfPercent(1500), SupplierGrade.d));
    test('0% is A', () => expect(gradeOfPercent(0), SupplierGrade.a));
    test('100% is D', () => expect(gradeOfPercent(10000), SupplierGrade.d));

    test('exact boundaries hold for awkward totals', () {
      // 3 g of 60 g is exactly 5%, 6 of 60 exactly 10%, 9 of 60 exactly 15%.
      expect(
        gradeForWeights(totalWeightG: 60, defectiveWeightG: 3),
        SupplierGrade.b,
      );
      expect(
        gradeForWeights(totalWeightG: 60, defectiveWeightG: 6),
        SupplierGrade.c,
      );
      expect(
        gradeForWeights(totalWeightG: 60, defectiveWeightG: 9),
        SupplierGrade.d,
      );
    });

    test('a total of zero is rejected', () {
      expect(
        () => gradeForWeights(totalWeightG: 0, defectiveWeightG: 0),
        throwsArgumentError,
      );
    });
  });

  group('custom cutoffs', () {
    const strict = GradeCutoffs(aMax: 0.01, bMax: 0.02, cMax: 0.03);

    test('settings values replace the defaults', () {
      // 4% would be A with defaults but is D with these cutoffs.
      expect(gradeForRate(0.04, strict), SupplierGrade.d);
      expect(gradeForRate(0.04), SupplierGrade.a);
      expect(gradeForRate(0.01, strict), SupplierGrade.b);
    });

    test('standard fallback is 0.05, 0.10 and 0.15', () {
      expect(GradeCutoffs.standard.aMax, 0.05);
      expect(GradeCutoffs.standard.bMax, 0.10);
      expect(GradeCutoffs.standard.cMax, 0.15);
    });

    test('supplier grade uses the same cutoffs', () {
      final samples = [sample(100, 4000)]; // 4%
      expect(supplierGrade(samples), SupplierGrade.a);
      expect(supplierGrade(samples, cutoffs: strict), SupplierGrade.d);
    });
  });

  group('supplier grade', () {
    test('no inspections means ungraded', () {
      expect(supplierGrade(const []), isNull);
    });

    test('pooled rate, not the average of rates', () {
      // 100 kg at 2% and 10 kg at 20%.
      final samples = [
        sample(100, 2000, at: DateTime(2026, 1, 1)),
        sample(10, 2000, at: DateTime(2026, 1, 2)),
      ];
      // Pooled: 4000 / 110000 = about 3.6%, grade A.
      expect(supplierGrade(samples), SupplierGrade.a);
      // A plain average of 2% and 20% would be 11%, grade C. That is wrong.
      expect(gradeForRate((0.02 + 0.20) / 2), SupplierGrade.c);
    });

    test('fewer than five inspections uses what exists', () {
      final samples = [
        sample(10, 1000, at: DateTime(2026, 1, 1)), // 10%
        sample(10, 1000, at: DateTime(2026, 1, 2)), // 10%
      ];
      expect(supplierGrade(samples), SupplierGrade.c);
    });

    test('only the latest five by inspectedAt count, not creation order', () {
      // Listed oldest-looking first on purpose: the list order is irrelevant.
      final bad = sample(10, 5000, at: DateTime(2025, 1, 1)); // 50%, oldest
      final good = [
        for (var day = 1; day <= 5; day++)
          sample(10, 100, at: DateTime(2026, 2, day)), // 1% each
      ];
      expect(supplierGrade([...good, bad]), SupplierGrade.a);
      expect(supplierGrade([bad, ...good]), SupplierGrade.a);
      expect(latestSamples([bad, ...good]), hasLength(5));
      expect(latestSamples([bad, ...good]), isNot(contains(bad)));
    });

    test('a sixth, newer inspection pushes the oldest one out', () {
      final samples = [
        sample(10, 5000, at: DateTime(2026, 1, 1)), // 50%, will drop out
        for (var day = 2; day <= 6; day++)
          sample(10, 100, at: DateTime(2026, 1, day)),
      ];
      expect(supplierGrade(samples), SupplierGrade.a);
    });
  });
}
