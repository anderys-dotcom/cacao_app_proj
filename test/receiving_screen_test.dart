import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/receiving/presentation/receiving_screen.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/assignment_receipt.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cacao_app_prototype/models/requisition_assignment.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final staff = AppUser(
    uid: 'staff',
    name: 'Buyer',
    username: 'buyer',
    email: 'buyer@test.local',
    role: UserRole.procurementOfficer,
    createdAt: Timestamp.now(),
  );
  final header = Requisition(
    id: 'req',
    requisitionNo: 'REQ-TEST',
    triggerType: RequisitionTriggerType.urgentRequest,
    preparedBy: 'staff',
    preparedByName: 'Buyer',
    status: RequisitionStatus.reconciled,
    notes: '',
    createdAt: Timestamp.now(),
    revision: 5,
  );
  final assignment = RequisitionAssignment(
    id: 'a',
    consolidatorId: 'c',
    consolidatorName: 'Consolidator',
    supplierId: 's',
    supplierName: 'Farm Supplier',
    assignedAt: Timestamp.now(),
    status: AssignmentStatus.reconciled,
  );
  const receipt = AssignmentReceipt(
    id: 'r',
    receiptNo: 'OR-1',
    itemId: 'beans',
    itemName: 'Cacao beans',
    quantity: 10,
    receivedQuantity: 3,
    unitPrice: 100,
  );

  test('purchase receipt shows arrival progress independently', () {
    expect(receipt.arrivalStatus, 'Partially arrived');
    expect(receipt.withReceivedQuantity(0).arrivalStatus, 'Awaiting arrival');
    expect(receipt.withReceivedQuantity(10).arrivalStatus, 'Arrival complete');
    const closedShort = AssignmentReceipt(
      id: 'r', receiptNo: 'OR-1', itemId: 'beans', itemName: 'Beans',
      quantity: 10, unitPrice: 100, receivedQuantity: 3,
      deliveryClosed: true,
    );
    expect(closedShort.arrivalStatus, 'Arrival closed short');
  });

  for (final code in ['permission-denied', 'unavailable', 'unknown']) {
    testWidgets('discrepancies handles $code and retries the query', (
      tester,
    ) async {
      final repository = _DiscrepancyRepository(code);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            staffProvider.overrideWith((_) => Stream.value(staff)),
            receivingQueueProvider.overrideWith(
              (_) async => <ReceivingQueueEntry>[],
            ),
            requisitionsProvider.overrideWithValue(repository),
          ],
          child: const MaterialApp(home: ReceivingScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delivery discrepancies'));
      await tester.pumpAndSettle();
      expect(find.text("Couldn't load discrepancies"), findsOneWidget);
      expect(find.textContaining('PRIVATE TECHNICAL ERROR'), findsNothing);
      expect(
        find.text(
          code == 'permission-denied'
              ? "You don't have access to this screen"
              : code == 'unavailable'
              ? 'Check your connection and try again.'
              : 'Please try again in a moment.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(repository.calls, 2);
      expect(find.text('No discrepancies'), findsOneWidget);
    });
  }

  testWidgets('Receiving lists outstanding lines from reconciled purchases', (
    tester,
  ) async {
    final line = (
      header: header,
      assignment: assignment,
      receipt: receipt,
      pending: false,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          receivingQueueProvider.overrideWith(
            (_) async => <ReceivingQueueEntry>[line],
          ),
        ],
        child: const MaterialApp(home: ReceivingScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Receiving'), findsOneWidget);
    expect(find.text('Cacao beans'), findsOneWidget);
    expect(find.text('REQ-TEST'), findsOneWidget);
    expect(find.text('7 g'), findsOneWidget);
    expect(find.text('Purchase receipt: OR-1'), findsOneWidget);
    expect(find.text('Partially arrived'), findsOneWidget);
  });

  testWidgets('Receiving requires a staff session', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(null)),
          receivingQueueProvider.overrideWith(
            (_) async => <ReceivingQueueEntry>[],
          ),
        ],
        child: const MaterialApp(home: ReceivingScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Staff access is required'), findsOneWidget);
  });

  testWidgets(
    'wet arrival uses kg, a fermentation box, and six days by default',
    (tester) async {
      const wet = AssignmentReceipt(
        id: 'wet',
        receiptNo: 'OR-WET',
        itemId: 'wet_cacao_beans_purchase',
        itemName: 'Wet cacao beans',
        quantity: 5000,
        receivedQuantity: 2000,
        unitPrice: 12000,
        pricingUnit: 'kg',
        kind: 'wetBeans',
      );
      final line = (
        header: header,
        assignment: assignment,
        receipt: wet,
        pending: false,
      );
      const key = (id: 'req', assignmentId: 'a', receiptId: 'wet');
      const path = 'requisitions/req/assignments/a/receipts/wet';
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            staffProvider.overrideWith((_) => Stream.value(staff)),
            receivingsProvider(key).overrideWith((_) => Stream.value([])),
            receiptMovementsProvider(path)
                .overrideWith((_) => Stream.value([])),
          ],
          child: MaterialApp(
            home: ReceivingDetailScreen(line, batches: Stream.value(const [])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Purchased'), findsWidgets);
      expect(find.text('Record arrival'), findsOneWidget);
      expect(find.text('Purchase receipt'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Delivered wet weight'), 200);
      expect(find.text('Delivered wet weight'), findsOneWidget);
      expect(find.text('Choose a fermentation box'), findsOneWidget);
      expect(find.text('Box 1'), findsOneWidget);
      expect(find.text('Box 2'), findsOneWidget);
      expect(find.text('6 days'), findsOneWidget);
      expect(find.text('Close short delivery'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

class _DiscrepancyRepository implements RequisitionsRepository {
  _DiscrepancyRepository(this.code);
  final String code;
  int calls = 0;
  @override
  Stream<QuerySnapshot<Map<String, dynamic>>>
  watchOpenReceivingDiscrepancies() {
    calls++;
    return calls == 1
        ? Stream.error(
            FirebaseException(
              plugin: 'cloud_firestore',
              code: code,
              message: 'PRIVATE TECHNICAL ERROR',
            ),
          )
        : Stream.value(_EmptyDiscrepancySnapshot());
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _EmptyDiscrepancySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  @override
  List<QueryDocumentSnapshot<Map<String, dynamic>>> get docs => [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
