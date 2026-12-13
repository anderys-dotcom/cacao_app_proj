import 'package:cacao_app_prototype/core/grading.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/inspection_write_plan.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/wet_pickup_inspections_panel.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/requisition_assignment.dart';
import 'package:cacao_app_prototype/models/supplier.dart';
import 'package:cacao_app_prototype/models/wet_pickup_inspection.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class RecordingRepository implements RequisitionsRepository {
  WetPickupWeights? saved;
  String? source;

  @override
  Future<void> recordWetPickupInspection(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    WetPickupWeights weights, {
    String? wetLineId,
    String? receiptId,
  }) async {
    saved = weights;
    source = wetLineId;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'reclassifies hidden defects and pools the delivery by total pod weight',
    () {
      const weights = WetPickupWeights(
        goodPodWeightG: 30000,
        defectivePodWeightG: 2000,
        hiddenDefectWeightG: 1000,
        extractedBeanWeightG: 8000,
      );
      expect(weights.validate(), isNull);
      expect(weights.adjustedGoodWeightG, 29000);
      expect(weights.defectiveWeightG, 3000);
      expect(weights.totalWeightG, 32000);
      final now = DateTime(2026, 12, 11);
      final plan = planInspection(
        inspectionId: 'inspection',
        activityLogId: 'pickup_inspection',
        supplier: const Supplier(
          id: 'farm',
          name: 'Maya Test Farm',
          isRegular: true,
        ),
        inspectedBy: 'staff',
        totalWeightG: weights.totalWeightG,
        defectiveWeightG: weights.defectiveWeightG,
        inspectedAt: now,
        now: now,
        existingRecent: [
          InspectionSample(
            inspectedAt: now.subtract(const Duration(days: 1)),
            totalWeightG: 24000,
            defectiveWeightG: 0,
          ),
        ],
        wetPickup: const WetPickupInspection(
          requisitionId: 'request',
          assignmentId: 'assignment',
          consolidatorName: 'Buyer',
          wetLineId: 'wet',
          weights: weights,
        ),
      );
      expect(plan.inspection.defectRateBps, 937);
      expect(plan.inspection.grade, SupplierGrade.b);
      expect(plan.supplierDefectRateBps, 535);
      expect(plan.defectSampleCount, 2);
      expect(plan.inspection.toFirestore()['beanType'], 'wet');
      expect(plan.inspection.toFirestore()['hiddenDefectWeightG'], 1000);
      expect(plan.activityLog.newValues?['assignmentId'], 'assignment');
      expect(plan.activityLog.newValues?['defectRateBps'], 937);
    },
  );

  test('rejects invalid pod or bean weights and allows gram precision', () {
    String? check(int good, int visible, int hidden, int beans) =>
        WetPickupWeights(
          goodPodWeightG: good,
          defectivePodWeightG: visible,
          hiddenDefectWeightG: hidden,
          extractedBeanWeightG: beans,
        ).validate();
    expect(check(24000, 0, 0, 1), isNull);
    expect(check(30000, -1, 0, 8000), isNotNull);
    expect(check(-1, 2000, 0, 1), isNotNull);
    expect(check(1000, 3000, 1001, 1), isNotNull);
    expect(check(1000, 0, -1, 1), isNotNull);
    expect(check(0, 5000, 0, 0), isNotNull);
    expect(check(1000, 2000, 500, 501), isNotNull);
    expect(check(1000, 2000, 500, 500), isNull);
  });

  testWidgets(
    'wet pickup dialog previews the reclassified weights and saves the wet line',
    (tester) async {
      final repository = RecordingRepository();
      final at = Timestamp.fromMillisecondsSinceEpoch(0);
      final actor = AppUser(
        uid: 'staff',
        name: 'Staff',
        username: 'staff',
        email: 'staff@example.test',
        role: UserRole.procurementOfficer,
        createdAt: at,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            requisitionsProvider.overrideWithValue(repository),
            staffProvider.overrideWith((_) => Stream.value(actor)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: WetPickupInspectionsPanel(
                requisitionId: 'request',
                assignment: RequisitionAssignment(
                  id: 'assignment',
                  consolidatorId: 'buyer',
                  consolidatorName: 'Buyer',
                  supplierId: 'farm',
                  supplierName: 'Farm',
                  assignedAt: at,
                  status: AssignmentStatus.issued,
                ),
                canRecord: true,
                wetReceipts: const [],
                wetLineId: 'wet',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record wet-bean pickup inspection'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Initially good pods (kg)'),
        '30',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Initially defective pods (kg)'),
        '2',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Hidden defects (kg)'),
        '1',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Extracted beans (kg)'),
        '8',
      );
      await tester.pumpAndSettle();
      expect(find.text('Final defective pods 3 kg'), findsOneWidget);
      expect(find.text('Defect rate 9.37%'), findsOneWidget);
      await tester.tap(find.text('Save inspection'));
      await tester.pumpAndSettle();
      expect(repository.source, 'wet');
      expect(repository.saved?.extractedBeanWeightG, 8000);
    },
  );
}
