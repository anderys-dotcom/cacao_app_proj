import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/features/requisitions/dry_payment.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/supplier_quotes_panel.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_values.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inspection.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/pickup_inspection.dart';
import 'package:cacao_app_prototype/models/requisition_assignment.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

RequisitionAssignment assignment(
  String? tip, {
  int cap = 20000,
  int price = 10000,
}) => RequisitionAssignment(
  id: 'assignment',
  consolidatorId: 'buyer',
  consolidatorName: 'Buyer',
  supplierId: 'seller',
  supplierName: 'Seller',
  assignedAt: Timestamp.fromMillisecondsSinceEpoch(0),
  status: AssignmentStatus.issued,
  receiptIds: const [],
  dryItemId: 'beans',
  agreedQuoteId: 'quote',
  agreedQuantityG: cap,
  agreedPricePerKg: price,
  latestPickupInspectionId: tip,
);

Inspection inspection(
  String id,
  int total,
  int rejected, {
  String? previous,
  bool replace = false,
  String quoteId = 'quote',
}) => Inspection(
  id: id,
  supplierId: 'seller',
  supplierName: 'Seller',
  inspectedBy: 'buyer',
  totalWeightG: total,
  defectiveWeightG: rejected,
  grade: SupplierGrade.a,
  inspectedAt: Timestamp.fromMillisecondsSinceEpoch(0),
  pickup: PickupInspection(
    requisitionId: 'request',
    assignmentId: 'assignment',
    quoteId: quoteId,
    consolidatorName: 'Buyer',
    reinspectionOf: previous == null ? null : 'original',
    previousInspectionId: previous,
    result: PickupInspectionResult(
      totalWeightG: total,
      rejectedWeightG: rejected,
      replacementRequired: replace,
    ),
  ),
);

void main() {
  testWidgets(
    'the assignment hides the receipt until pickup QA is ready and shows the fixed payment',
    (tester) async {
      final initial = inspection('original', 20000, 1000, replace: true);
      final replacement = inspection(
        'replacement',
        500,
        0,
        previous: initial.id,
      );
      const key = (id: 'request', assignmentId: 'assignment');
      Future<void> showAssignment(String tip, List<Inspection> history) async {
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(tip),
            overrides: [
              pickupInspectionsProvider(key)
                  .overrideWith((_) => Stream.value(history)),
              staffProvider.overrideWith((_) => Stream.value(null)),
              catalogProvider.overrideWith(
                (_) async => (items: const <InventoryItem>[], cached: false),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: DryQuoteReceiptForm(
                  requisitionId: key.id,
                  assignment: assignment(tip),
                  canRecord: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await showAssignment(initial.id, [initial]);
      expect(
        find.text('Re-inspect the requested replacement before payment.'),
        findsOneWidget,
      );
      expect(find.text('Receipt number'), findsNothing);
      await showAssignment(replacement.id, [replacement, initial]);
      expect(find.text('Accepted weight 19.5 kg'), findsOneWidget);
      expect(
        find.text('Agreed price ${priceLabel(10000, 'kg')}'),
        findsOneWidget,
      );
      expect(
        find.text('Amount payable ${amountPesos(BigInt.from(195000))}'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextFormField, 'Receipt number'),
        findsOneWidget,
      );
      expect(find.byType(TextFormField), findsOneWidget);
    },
  );

  test('counts each accepted portion once, and rejected replacement weight is zero', () {
    final original = inspection('original', 20000, 2000, replace: true);
    final rejected = inspection(
      'rejected',
      2000,
      2000,
      previous: 'original',
      replace: true,
    );
    final last = inspection('accepted', 1500, 0, previous: 'rejected');
    final payment = DryPayment.fromHistory('request', assignment(last.id), [
      rejected,
      last,
      original,
    ])!;
    expect(payment.inspections.map((entry) => entry.id), [
      'original',
      'rejected',
      'accepted',
    ]);
    expect(payment.acceptedWeightG, 19500);
    expect(payment.payableWeightG, 19500);
    expect(payment.amount, BigInt.from(195000));
    expect(payment.replacementPending, isFalse);
  });

  test(
    'caps payable weight at the quote and rounds the combined grams once',
    () {
      final original = inspection('original', 3, 2, replace: true);
      final last = inspection('accepted', 2, 1, previous: 'original');
      final payment = DryPayment.fromHistory(
        'request',
        assignment(last.id, cap: 2, price: 250),
        [original, last],
      )!;
      expect(payment.amount, BigInt.one);
      final capped = DryPayment.fromHistory(
        'request',
        assignment(last.id, cap: 1, price: 500),
        [original, last],
      )!;
      expect(capped.acceptedWeightG, 2);
      expect(capped.payableWeightG, 1);
      expect(capped.amount, BigInt.one);
    },
  );

  test(
    'distinguishes missing, pending, foreign, and fully rejected inspections',
    () {
      final original = inspection('original', 20000, 2000, replace: true);
      expect(DryPayment.fromHistory('request', assignment(null), []), isNull);
      expect(
        DryPayment.fromHistory('request', assignment(original.id), [
          original,
        ])?.replacementPending,
        isTrue,
      );
      final last = inspection(
        'last',
        2000,
        0,
        previous: 'original',
        quoteId: 'different-quote',
      );
      expect(
        DryPayment.fromHistory('request', assignment(last.id), [
          original,
          last,
        ]),
        isNull,
      );
      final rejected = inspection('rejected', 20000, 20000);
      final payment = DryPayment.fromHistory(
        'request',
        assignment(rejected.id),
        [rejected],
      )!;
      expect(payment.payableWeightG, 0);
      expect(payment.amount, BigInt.zero);
      expect(payment.replacementPending, isFalse);
    },
  );
}
