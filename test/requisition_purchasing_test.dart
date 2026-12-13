import 'package:cacao_app_prototype/features/requisitions/requisition_values.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_assignment_screen.dart';
import 'package:cacao_app_prototype/core/theme/app_theme.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cacao_app_prototype/models/requisition_assignment.dart';
import 'package:cacao_app_prototype/models/consolidator.dart';
import 'package:cacao_app_prototype/models/supplier.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/assignment_receipt.dart';
import 'package:cacao_app_prototype/models/requisition_item.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('single-line receipt reviews filled purchase details before editing',
      (tester) async {
    final header = Requisition(
      id: 'req', requisitionNo: 'REQ-TEST',
      triggerType: RequisitionTriggerType.urgentRequest,
      preparedBy: 'u', preparedByName: 'Buyer',
      status: RequisitionStatus.approved, notes: '',
      createdAt: Timestamp.now(), assignmentIds: const ['a'], revision: 2,
    );
    final assignment = RequisitionAssignment(
      id: 'a', consolidatorId: 'c', consolidatorName: 'Buyer',
      supplierId: 's', supplierName: 'Seller', assignedAt: Timestamp.now(),
      status: AssignmentStatus.issued, amountIssued: 1000, receiptIds: const [],
    );
    const item = InventoryItem(
      id: 'pouch', name: 'Pouch', category: InventoryCategory.packaging,
      variant: InventoryVariant.pouch, unit: InventoryUnit.pcs,
      quantityOnHand: 10, reorderLevel: 2,
    );
    const line = RequisitionItem(
      id: 'line', itemId: 'pouch', itemName: 'Pouch',
      quantityRequested: 2, estimatedUnitPrice: 150, pricingUnit: 'pcs',
    );
    const key = (id: 'req', assignmentId: 'a');
    await tester.pumpWidget(ProviderScope(
      overrides: [
        entryProvider('req').overrideWith(
          (_) => Stream.value((requisition: header, pending: false))),
        assignmentProvider(key).overrideWith(
          (_) => Stream.value((assignment: assignment, pending: false))),
        receiptsProvider(key).overrideWith((_) async => []),
        detailProvider('req').overrideWith(
          (_) async => SavedRequisition(header, [line])),
        partnersProvider.overrideWith((_) async => (
          suppliers: <Supplier>[], consolidators: <Consolidator>[], cached: false)),
        catalogProvider.overrideWith((_) async => (
          items: <InventoryItem>[item], cached: false)),
      ],
      child: MaterialApp(theme: AppTheme.lightTheme,
        home: const RequisitionAssignmentScreen('req', 'a')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Item: Pouch'), findsOneWidget);
    expect(find.text('Quantity: 2'), findsOneWidget);
    expect(find.text('Change item, quantity, or price'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Purchased quantity (pieces) *'), findsNothing);
    await tester.drag(find.byType(ListView).first, const Offset(0, -450));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change item, quantity, or price'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Purchased quantity (pieces) *'), findsOneWidget);
  });

  test('receipt totals and cash difference use exact centavos', () {
    const lines = [
      AssignmentReceipt(
        id: 'one',
        receiptNo: 'OR-1',
        itemId: 'beans',
        itemName: 'Beans',
        quantity: 125,
        unitPrice: 37,
      ),
      AssignmentReceipt(
        id: 'two',
        receiptNo: 'OR-1',
        itemId: 'labels',
        itemName: 'Labels',
        quantity: 2,
        unitPrice: 99,
      ),
    ];
    expect(receiptTotal(lines), BigInt.from(4823));
    expect(cashDifference(5000, lines, 177), BigInt.zero);
    expect(cashDifference(5000, lines, 100), BigInt.from(77));
    expect(signedAmountPesos(BigInt.from(-77)), '-₱0.77');
  });

  testWidgets(
    'narrow assignment form shows pending sync and nonzero difference with keyboard open',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final header = Requisition(
        id: 'req',
        requisitionNo: 'REQ-TEST',
        triggerType: RequisitionTriggerType.urgentRequest,
        preparedBy: 'u',
        preparedByName: 'Buyer',
        status: RequisitionStatus.purchased,
        notes: '',
        createdAt: Timestamp.now(),
        assignmentIds: const ['a'],
        openAssignmentCount: 1,
        revision: 5,
      );
      final assignment = RequisitionAssignment(
        id: 'a',
        consolidatorId: 'c',
        consolidatorName: 'Consolidator',
        supplierId: 'walkin',
        supplierName: 'Walk-in market',
        assignedAt: Timestamp.now(),
        status: AssignmentStatus.issued,
        amountIssued: 1000,
        issuedByName: 'Cashier',
        receiptIds: const ['r'],
      );
      const receipt = AssignmentReceipt(
        id: 'r',
        receiptNo: 'OR-1',
        itemId: 'item',
        itemName: 'Beans',
        quantity: 2,
        unitPrice: 300,
      );
      const key = (id: 'req', assignmentId: 'a');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            entryProvider('req').overrideWith(
              (_) => Stream.value((requisition: header, pending: false)),
            ),
            assignmentProvider(key).overrideWith(
              (_) => Stream.value((assignment: assignment, pending: true)),
            ),
            receiptsProvider(key).overrideWith((_) async => [receipt]),
            partnersProvider.overrideWith(
              (_) async => (
                suppliers: <Supplier>[],
                consolidators: <Consolidator>[],
                cached: false,
              ),
            ),
            catalogProvider.overrideWith(
              (_) async => (items: <InventoryItem>[], cached: false),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const RequisitionAssignmentScreen('req', 'a'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pending sync'), findsOneWidget);
      final returned = find.widgetWithText(TextFormField, 'Amount returned *');
      await tester.ensureVisible(returned);
      await tester.enterText(returned, '1.00');
      await tester.showKeyboard(returned);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(find.text('Difference: ₱3.00'), findsOneWidget);
      await tester.ensureVisible(find.text('Reconcile assignment'));
      expect(tester.takeException(), isNull);
    },
  );
}
