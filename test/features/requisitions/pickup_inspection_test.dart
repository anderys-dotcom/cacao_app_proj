import 'dart:typed_data';

import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/pickup_inspections_panel.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inspection.dart';
import 'package:cacao_app_prototype/models/pickup_inspection.dart';
import 'package:cacao_app_prototype/models/requisition_assignment.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _PickupRepository implements RequisitionsRepository {
  PickupInspectionResult? recorded;

  @override
  Stream<List<Inspection>> watchPickupInspections(
    String requisitionId,
    String assignmentId,
  ) => Stream.value([]);

  @override
  Future<void> recordPickupInspection(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    PickupInspectionResult result,
  ) async {
    recorded = result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  PickupInspectionResult result(
    int total,
    int rejected, {
    bool replace = false,
  }) => PickupInspectionResult(
    totalWeightG: total,
    rejectedWeightG: rejected,
    moldWeightG: rejected > 0 ? 1 : 0,
    replacementRequired: replace,
    notes: '  Keep the affected beans separate.  ',
  );

  test('outcome and accepted weight are derived exactly to the gram', () {
    expect(result(20000, 0).outcome, PickupOutcome.accepted);
    final partial = result(20000, 1, replace: true);
    expect(partial.acceptedWeightG, 19999);
    expect(partial.outcome, PickupOutcome.partiallyAccepted);
    expect(result(20000, 20000).outcome, PickupOutcome.rejected);
    expect(result(20000, 20000).acceptedWeightG, 0);
    expect(partial.toFirestore(), {
      'acceptedWeightG': 19999,
      'rejectedWeightG': 1,
      'outcome': 'partiallyAccepted',
      'moldWeightG': 1,
      'insectWeightG': 0,
      'moistureIssue': false,
      'foreignMatterWeightG': 0,
      'replacementRequired': true,
      'notes': 'Keep the affected beans separate.',
    });
  });

  test(
    'rejects invalid weights and replacement requests without rejected beans',
    () {
      expect(result(0, 0).validate(maxWeightG: 20000), isNotNull);
      expect(result(20001, 0).validate(maxWeightG: 20000), isNotNull);
      expect(result(20000, -1).validate(maxWeightG: 20000), isNotNull);
      expect(result(20000, 20001).validate(maxWeightG: 20000), isNotNull);
      expect(
        result(20000, 0, replace: true).validate(maxWeightG: 20000),
        isNotNull,
      );
      expect(result(1001, 0).validate(maxWeightG: 1000), isNotNull);
      expect(result(1000, 0).validate(maxWeightG: 1000), isNull);
      expect(
        result(20000, 20000, replace: true).validate(maxWeightG: 20000),
        isNull,
      );
    },
  );

  test(
    'weighed defects fit inside rejected weight and a scan needs a signer',
    () {
      expect(
        const PickupInspectionResult(
          totalWeightG: 20000,
          rejectedWeightG: 1000,
          moldWeightG: 600,
          insectWeightG: 400,
          foreignMatterWeightG: 1,
        ).validate(),
        isNotNull,
      );
      expect(
        const PickupInspectionResult(
          totalWeightG: 21000,
          rejectedWeightG: 1000,
          moldWeightG: 600,
          insectWeightG: 400,
          moistureIssue: true,
        ).validate(),
        isNull,
      );
      final jpeg = Uint8List.fromList([255, 216, 255, 217]);
      expect(
        PickupInspectionResult(
          totalWeightG: 20000,
          rejectedWeightG: 0,
          signatureJpeg: jpeg,
        ).validate(),
        isNotNull,
      );
      expect(
        PickupInspectionResult(
          totalWeightG: 20000,
          rejectedWeightG: 0,
          signatureJpeg: jpeg,
          supplierSignatureName: 'Seller',
        ).validate(),
        isNull,
      );
    },
  );

  testWidgets(
    'pickup form validates and saves a replacement request on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repository = _PickupRepository();
      final time = Timestamp.now();
      final actor = AppUser(
        uid: 'buyer',
        name: 'Buyer',
        username: 'buyer',
        email: 'buyer@example.test',
        role: UserRole.procurementOfficer,
        createdAt: time,
      );
      final purchase = RequisitionAssignment(
        id: 'purchase',
        consolidatorId: 'consolidator',
        consolidatorName: 'Consolidator',
        supplierId: 'supplier',
        supplierName: 'Supplier',
        assignedAt: time,
        status: AssignmentStatus.issued,
        dryItemId: 'dried-beans',
        dryLineId: 'line',
        agreedQuoteId: 'quote',
        agreedQuantityG: 18000,
        agreedPricePerKg: 10000,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            requisitionsProvider.overrideWithValue(repository),
            staffProvider.overrideWith((_) => Stream.value(actor)),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: PickupInspectionsPanel(
                  requisitionId: 'request',
                  assignment: purchase,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record pickup inspection'));
      await tester.pumpAndSettle();
      final save = find.text('Save inspection');
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.recorded, isNull);
      expect(
        find.text('Enter a positive weight up to 100000 kg.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Inspected weight (kg)'),
        '18',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Rejected weight (kg)'),
        '0.001',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mold weight (kg)'),
        '0.002',
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The combined defect weights cannot exceed the rejected weight.',
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mold weight (kg)'),
        '0.001',
      );
      await tester.pumpAndSettle();
      final request = find.text('Request replacement for rejected beans');
      await tester.ensureVisible(request);
      await tester.tap(request);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(repository.recorded?.acceptedWeightG, 17999);
      expect(repository.recorded?.replacementRequired, isTrue);
      expect(repository.recorded?.moldWeightG, 1);
      expect(find.text('Pickup inspection recorded.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
