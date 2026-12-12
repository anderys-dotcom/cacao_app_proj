import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/purchasing_queue_screen.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _PurchasingRepository extends Fake implements RequisitionsRepository {
  final requested = <RequisitionStatus?>[];

  @override
  Stream<List<RequisitionEntry>> watchList(RequisitionStatus? status) {
    requested.add(status);
    if (status == RequisitionStatus.purchased) {
      return Stream.value([
        (
          requisition: Requisition(
            id: 'purchase-1',
            requisitionNo: 'REQ-PURCHASE-1',
            triggerType: RequisitionTriggerType.weeklySchedule,
            preparedBy: 'buyer',
            preparedByName: 'Buyer',
            status: RequisitionStatus.purchased,
            notes: '',
            createdAt: Timestamp.fromDate(DateTime.utc(2026, 12, 10)),
          ),
          pending: false,
        ),
      ]);
    }
    return Stream.value([]);
  }
}

void main() {
  testWidgets('Purchasing cabinet separates active work and history', (
    tester,
  ) async {
    final repo = _PurchasingRepository();
    final staff = AppUser(
      uid: 'officer',
      name: 'Officer',
      username: 'officer',
      email: 'officer@example.test',
      role: UserRole.procurementOfficer,
      createdAt: Timestamp.now(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          requisitionsProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: PurchasingQueueScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(repo.requested, contains(RequisitionStatus.approved));
    expect(find.text('Nothing to purchase right now'), findsOneWidget);

    await tester.tap(find.textContaining('Awaiting completion'));
    await tester.pumpAndSettle();
    expect(repo.requested, contains(RequisitionStatus.purchased));
    expect(find.text('REQ-PURCHASE-1'), findsOneWidget);

    await tester.ensureVisible(find.textContaining('Completed'));
    await tester.tap(find.textContaining('Completed'));
    await tester.pumpAndSettle();
    expect(repo.requested, contains(RequisitionStatus.reconciled));
    expect(find.text('No completed purchases yet'), findsOneWidget);
  });
}
