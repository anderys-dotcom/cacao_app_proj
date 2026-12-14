import 'package:firebase_core/firebase_core.dart' show FirebaseException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/staff_session.dart';
import '../../data/inventory_repository.dart';
import '../../data/activity_log_service.dart';
import '../../data/forecasting_repository.dart';
import '../../data/requisitions_repository.dart';
import '../../data/suppliers_repository.dart';
import '../../models/firestore_enums.dart';
import '../../models/inspection.dart';
import '../../models/requisition_assignment.dart';
import '../../models/supplier_quote.dart';
import '../../models/assignment_receipt.dart';
import '../../models/requisition_review.dart';
import '../../models/scan.dart';
import '../../models/purchase_receiving.dart';
import '../../models/activity_log.dart';
import '../../models/stock_movement.dart';
import '../../models/stockpile_alert.dart';
import 'scan_capture_service.dart';
import 'requisition_number.dart';

typedef AssignmentEntry = ({RequisitionAssignment assignment, bool pending});
typedef ReceivingKey = ({String id, String assignmentId, String receiptId});

final requisitionActivityProvider = StreamProvider.autoDispose
    .family<List<ActivityLog>, String>(
      (ref, id) =>
          ActivityLogService(ref.watch(firestoreProvider)).watchRequisition(id),
    );
final requisitionAlertsProvider = StreamProvider.autoDispose
    .family<List<StockpileAlert>, String>(
      (ref, id) =>
          ForecastingRepository(ref.watch(firestoreProvider))
              .watchRequisitionAlerts(id),
    );
final receiptMovementsProvider = StreamProvider.autoDispose
    .family<List<StockMovement>, String>(
      (ref, path) => ref.watch(inventoryProvider).watchReceiptMovements(path),
    );

final receivingsProvider = StreamProvider.autoDispose
    .family<List<PurchaseReceiving>, ReceivingKey>(
      (ref, key) => ref
          .watch(requisitionsProvider)
          .watchReceivings(key.id, key.assignmentId, key.receiptId),
    );

final captureProvider = Provider((ref) {
  final capture = ScanCaptureService();
  ref.onDispose(() {
    capture.close();
  });
  return capture;
});
final reviewsPageProvider = StreamProvider.autoDispose
    .family<List<RequisitionReview>, ({String id, RequisitionReview? after})>(
      (ref, cursor) => ref
          .watch(requisitionsProvider)
          .watchReviews(cursor.id, after: cursor.after),
    );
final scanProvider = FutureProvider.autoDispose.family<Scan?, String>(
  (ref, id) => ref.watch(requisitionsProvider).getScan(id),
);

final requisitionsProvider = Provider(
  (ref) => RequisitionsRepository(ref.watch(firestoreProvider)),
);
final pickupInspectionsProvider = StreamProvider.autoDispose
    .family<List<Inspection>, ({String id, String assignmentId})>(
      (ref, key) => ref
          .watch(requisitionsProvider)
          .watchPickupInspections(key.id, key.assignmentId),
    );
final receivingQueueProvider =
    FutureProvider.autoDispose<List<ReceivingQueueEntry>>(
      (ref) => ref.watch(requisitionsProvider).loadReceivingQueue(),
    );
final inventoryProvider = Provider(
  (ref) => InventoryRepository(ref.watch(firestoreProvider)),
);
final suppliersProvider = Provider(
  (ref) => SuppliersRepository(ref.watch(firestoreProvider)),
);
final agreedSellerQuoteProvider = FutureProvider.autoDispose
    .family<
      SupplierQuote?,
      ({String requisitionId, String assignmentId, String quoteId})
    >(
      (ref, key) => ref
          .watch(requisitionsProvider)
          .getAssignmentQuote(key.requisitionId, key.assignmentId, key.quoteId),
    );
final partnersProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(suppliersProvider).loadPartners(),
);
final cashiersProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(suppliersProvider).watchCashiers(),
);
final assignmentsProvider = FutureProvider.autoDispose
    .family<List<RequisitionAssignment>, String>((ref, id) async {
      final header = (await ref.watch(entryProvider(id).future))?.requisition;
      return header == null
          ? []
          : ref.watch(requisitionsProvider).loadAssignments(header);
    });
final assignmentProvider = StreamProvider.autoDispose
    .family<AssignmentEntry?, ({String id, String assignmentId})>(
      (ref, key) => ref
          .watch(requisitionsProvider)
          .assignments(key.id)
          .doc(key.assignmentId)
          .snapshots(includeMetadataChanges: true)
          .map((doc) {
            final assignment = doc.data();
            return assignment == null
                ? null
                : (
                    assignment: assignment,
                    pending: doc.metadata.hasPendingWrites,
                  );
          }),
    );
final receiptsProvider = FutureProvider.autoDispose
    .family<List<AssignmentReceipt>, ({String id, String assignmentId})>((
      ref,
      key,
    ) async {
      final assignment = (await ref.watch(assignmentProvider(key).future))
          ?.assignment;
      if (assignment == null) return [];
      final lines = await ref
          .watch(requisitionsProvider)
          .loadReceipts(key.id, assignment);
      if (assignment.status != AssignmentStatus.reconciled) return lines;
      final inventory = ref.watch(inventoryProvider);
      return Future.wait([
        for (final line in lines)
          if (line.receivedQuantity > 0)
            Future.value(line)
          else
            inventory
                .getStockMovement('purchase_${key.assignmentId}_${line.id}')
                .then(
                  (movement) => movement == null
                      ? line
                      : line.withReceivedQuantity(line.quantity),
                ),
      ]);
    });
final catalogProvider = FutureProvider.autoDispose(
  (ref) => ref.watch(inventoryProvider).loadCatalog(),
);

bool isRequisitionListPreconditionError(Object error) =>
    error is FirebaseException &&
    error.plugin == 'cloud_firestore' &&
    error.code == 'failed-precondition';

final listProvider = StreamProvider.autoDispose
    .family<List<RequisitionEntry>, RequisitionStatus?>(
      (ref, status) => ref.watch(requisitionsProvider).watchList(status),
      retry: (count, error) => isRequisitionListPreconditionError(error)
          ? null
          : ProviderContainer.defaultRetry(count, error),
    );
final entryProvider = StreamProvider.autoDispose
    .family<RequisitionEntry?, String>(
      (ref, id) => ref.watch(requisitionsProvider).watchEntry(id),
    );
final detailProvider = FutureProvider.autoDispose
    .family<SavedRequisition?, String>((ref, id) async {
      final repo = ref.watch(requisitionsProvider);
      final entry = await ref.watch(entryProvider(id).future);
      return entry == null
          ? null
          : repo
                .loadComplete(entry.requisition)
                .timeout(const Duration(seconds: 15));
    }, retry: (count, error) => null);

final numbersProvider = Provider((ref) {
  final repo = ref.watch(requisitionsProvider);
  final actor = ref.watch(staffProvider).requireValue!;
  final numbers = RequisitionNumbers(
    (code) => repo.claimDeviceCode(code, actor.uid),
  );
  ref.onDispose(numbers.close);
  return numbers;
});
final deviceReadyProvider = FutureProvider(
  (ref) => ref.watch(numbersProvider).prepare(),
);
