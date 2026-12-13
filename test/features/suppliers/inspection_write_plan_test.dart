import 'package:flutter_test/flutter_test.dart';

import 'package:cacao_app_prototype/core/grading.dart';
import 'package:cacao_app_prototype/core/weights.dart';
import 'package:cacao_app_prototype/data/inspection_write_plan.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/supplier.dart';

const supplier = Supplier(id: 'sup-1', name: 'Supplier X', isRegular: true);

InspectionWritePlan plan({
  int totalWeightG = 100000,
  int defectiveWeightG = 7500,
  List<InspectionSample> existing = const [],
}) => planInspection(
  inspectionId: 'insp-1',
  activityLogId: 'log-1',
  supplier: supplier,
  inspectedBy: 'uid-1',
  totalWeightG: totalWeightG,
  defectiveWeightG: defectiveWeightG,
  inspectedAt: DateTime(2026, 12, 9, 8),
  now: DateTime(2026, 12, 9, 9),
  existingRecent: existing,
);

void main() {
  group('planInspection (the three documents of one batch)', () {
    test('produces the inspection, the supplier grade and the log', () {
      final result = plan();

      expect(result.inspection.id, 'insp-1');
      expect(result.inspection.supplierId, 'sup-1');
      expect(result.inspection.supplierName, 'Supplier X');
      expect(result.inspection.inspectedBy, 'uid-1');
      expect(result.inspection.totalWeightG, 100000);
      expect(result.inspection.defectiveWeightG, 7500);
      expect(result.inspection.receiptPath, isNull);
      expect(result.inspection.grade, SupplierGrade.b); // 7.5%
      expect(result.supplierGrade, SupplierGrade.b);

      final log = result.activityLog;
      expect(log.userId, 'uid-1');
      expect(log.action, 'create');
      expect(log.entityType, 'Inspection');
      expect(log.entityId, 'insp-1');
      expect(
        log.description,
        'Inspected Supplier X: 7.5% defective, grade B',
      );
    });

    test('stored weights are integers (grams)', () {
      final stored = plan().inspection.toFirestore();
      expect(stored['totalWeightG'], isA<int>());
      expect(stored['defectiveWeightG'], isA<int>());
      expect(stored.containsKey('defectRate'), isFalse);
    });

    test('merges the new inspection with earlier ones for the supplier', () {
      // Earlier: 100 kg at 2%. New: 10 kg at 20%. Pooled is about 3.6%: A,
      // while the new delivery alone is D.
      final result = plan(
        totalWeightG: 10000,
        defectiveWeightG: 2000,
        existing: [
          InspectionSample(
            inspectedAt: DateTime(2026, 12, 1),
            totalWeightG: 100000,
            defectiveWeightG: 2000,
          ),
        ],
      );
      expect(result.inspection.grade, SupplierGrade.d);
      expect(result.supplierGrade, SupplierGrade.a);
    });

    test('works as the first inspection of a supplier', () {
      final result = plan(defectiveWeightG: 0);
      expect(result.supplierGrade, SupplierGrade.a);
    });

    test('rejects defective weight above the total', () {
      expect(
        () => plan(totalWeightG: 1000, defectiveWeightG: 1001),
        throwsA(
          isA<InspectionValidationException>().having(
            (e) => e.error,
            'error',
            InspectionWeightError.defectiveExceedsTotal,
          ),
        ),
      );
    });

    test('rejects a total of 0', () {
      expect(
        () => plan(totalWeightG: 0, defectiveWeightG: 0),
        throwsA(isA<InspectionValidationException>()),
      );
    });
  });
}
