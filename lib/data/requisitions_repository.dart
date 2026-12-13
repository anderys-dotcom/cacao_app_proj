import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../features/requisitions/requisition_values.dart';
import '../features/requisitions/dry_payment.dart';
import '../models/assignment_receipt.dart';
import '../models/requisition.dart';
import '../models/requisition_assignment.dart';
import '../models/requisition_item.dart';
import '../models/requisition_review.dart';
import '../models/scan.dart';
import '../models/purchase_receiving.dart';
import '../models/pickup_inspection.dart';
import '../models/fermentation_batch.dart';
import '../models/inspection.dart';
import '../models/purchase_evidence.dart';
import '../models/wet_pickup_inspection.dart';

import '../models/firestore_enums.dart';
import '../models/app_user.dart';
import '../models/consolidator.dart';
import '../models/supplier.dart';
import '../models/supplier_quote.dart';
import '../models/supplier_notice.dart';
import 'activity_log_service.dart';
import 'alerts_repository.dart';
import 'inventory_repository.dart';
import 'inspection_write_plan.dart';
import 'quality_repository.dart';
import 'suppliers_repository.dart';
import '../features/inventory/wet_locations.dart';

typedef RequisitionEntry = ({Requisition requisition, bool pending});
typedef ReceivingQueueEntry = ({
  Requisition header,
  RequisitionAssignment assignment,
  AssignmentReceipt receipt,
  bool pending,
});

class SavedRequisition {
  const SavedRequisition(this.header, this.lines);
  final Requisition header;
  final List<RequisitionItem> lines;

  void checkComplete() {
    final ids = header.itemIds;
    if (ids == null) return; // Legacy headers are read using server-only pages.
    final found = lines.map((line) => line.id).toSet();
    if (found.length != ids.length || !found.containsAll(ids)) {
      throw StateError(
        'Some line items are unavailable. Reconnect to load the complete requisition.',
      );
    }
  }
}

class RequisitionsRepository {
  const RequisitionsRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Requisition> get requisitions => _firestore
      .collection('requisitions')
      .withConverter<Requisition>(
        fromFirestore: Requisition.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<Requisition?> getRequisition(String requisitionId) async {
    final snapshot = await requisitions.doc(requisitionId).get();
    return snapshot.data();
  }

  Stream<Requisition?> watchRequisition(String requisitionId) => requisitions
      .doc(requisitionId)
      .snapshots()
      .map((snapshot) => snapshot.data());

  Stream<List<Requisition>> watchRequisitions({int limit = 50}) => requisitions
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  CollectionReference<RequisitionItem> items(String requisitionId) =>
      requisitions
          .doc(requisitionId)
          .collection('items')
          .withConverter<RequisitionItem>(
            fromFirestore: RequisitionItem.fromFirestore,
            toFirestore: (value, _) => value.toFirestore(),
          );

  Future<RequisitionItem?> getItem(String requisitionId, String itemId) async {
    final snapshot = await items(requisitionId).doc(itemId).get();
    return snapshot.data();
  }

  Stream<List<RequisitionItem>> watchItems(
    String requisitionId, {
    int limit = 50,
  }) =>
      items(requisitionId)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  String newLineId() => requisitions.doc().id;

  Stream<List<RequisitionEntry>> watchList(RequisitionStatus? status) {
    Query<Requisition> query = requisitions;
    if (status != null) {
      query = query.where('status', isEqualTo: status.wireValue);
    }
    return query
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots(includeMetadataChanges: true)
        .map(
          (page) => [
            for (final doc in page.docs)
              (requisition: doc.data(), pending: doc.metadata.hasPendingWrites),
          ],
        );
  }

  Stream<RequisitionEntry?> watchEntry(String id) =>
      requisitions.doc(id).snapshots(includeMetadataChanges: true).map((doc) {
        final header = doc.data();
        return header == null
            ? null
            : (requisition: header, pending: doc.metadata.hasPendingWrites);
      });

  Future<SavedRequisition> loadComplete(Requisition header) async {
    final collected = <String, RequisitionItem>{};
    final ids = header.itemIds;
    if (ids == null) {
      QueryDocumentSnapshot<RequisitionItem>? cursor;
      do {
        var page = items(header.id).orderBy(FieldPath.documentId).limit(50);
        if (cursor != null) page = page.startAfterDocument(cursor);
        final snapshot = await page.get(
          const GetOptions(source: Source.server),
        );
        for (final doc in snapshot.docs) {
          collected[doc.id] = doc.data();
        }
        if (snapshot.docs.length < 50) break;
        cursor = snapshot.docs.last;
      } while (true);
    } else {
      for (var start = 0; start < ids.length; start += 30) {
        final group = ids.skip(start).take(30).toList();
        final snapshot = await items(header.id)
            .where(FieldPath.documentId, whereIn: group)
            .limit(30)
            .get();
        for (final doc in snapshot.docs) {
          collected[doc.id] = doc.data();
        }
      }
    }
    final saved = SavedRequisition(header, [
      for (final id in ids ?? collected.keys)
        if (collected.containsKey(id)) collected[id]!,
    ]);
    saved.checkComplete();
    return saved;
  }

  Future<bool> claimDeviceCode(String code, String uid) =>
      _firestore.runTransaction((tx) async {
        final ref = _firestore.collection('deviceCodes').doc(code);
        if ((await tx.get(ref)).exists) return false;
        tx.set(ref, {
          'registeredBy': uid,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return true;
      });

  void _requireOfficer(AppUser actor) {
    if (actor.role != UserRole.procurementOfficer) {
      throw StateError('A procurement officer is required.');
    }
  }

  void _validateLines(List<RequisitionItem> lines) {
    if (lines.isEmpty) throw StateError('Add at least one item.');
    final itemIds = <String>{};
    final lineIds = <String>{};
    for (final line in lines) {
      if (line.id.isEmpty ||
          line.itemId.isEmpty ||
          line.itemName.trim().isEmpty ||
          line.quantityRequested <= 0 ||
          line.estimatedUnitPrice < 0 ||
          !itemIds.add(line.itemId) ||
          !lineIds.add(line.id)) {
        throw StateError('Check the item, quantity, and price on each line.');
      }
    }
  }

  void _log(
    WriteBatch batch,
    String id,
    String number,
    AppUser actor,
    String action,
    int revision,
  ) {
    const descriptions = {
      'create': 'created',
      'submit': 'submitted',
      'approve': 'approved',
      'deny': 'denied',
      'return_for_revision': 'returned for revision',
      'cancel': 'cancelled',
      'assign': 'assigned a consolidator',
      'purchase': 'marked purchasing done',
      'reconcile': 'reconciled an assignment',
    };
    ActivityLogService(_firestore).addToBatch(
      batch,
      id: '${id}_${action}_$revision',
      userId: actor.uid,
      action: action,
      entityType: 'requisition',
      entityId: id,
      description: '$number ${descriptions[action]!}.',
    );
  }

  void _notify(
    WriteBatch batch, {
    required String userId,
    required String title,
    required String message,
    required String requisitionId,
  }) {
    AlertsRepository(_firestore).addToBatch(
      batch,
      userId: userId,
      type: AlertType.requisition,
      title: title,
      message: message,
      targetType: 'requisition',
      targetId: requisitionId,
    );
  }

  Future<void> createDraft({
    required String number,
    required AppUser actor,
    required RequisitionTriggerType trigger,
    required String notes,
    required List<RequisitionItem> lines,
    String? triggerSourceId,
  }) {
    _requireOfficer(actor);
    _validateLines(lines);
    final ref = requisitions.doc(number);
    final batch = _firestore.batch();
    if (triggerSourceId != null) {
      final collection = switch (trigger) {
        RequisitionTriggerType.leanSeasonStockpile => 'stockpileAlerts',
        RequisitionTriggerType.weeklySchedule => 'weeklyPurchaseReminders',
        _ => throw StateError('This trigger does not support a linked source.'),
      };
      batch.update(_firestore.collection(collection).doc(triggerSourceId), {
        'requisitionId': ref.id,
      });
    }
    batch.set(
      ref,
      Requisition(
        id: ref.id,
        requisitionNo: number,
        triggerType: trigger,
        triggerSourceId: triggerSourceId,
        preparedBy: actor.uid,
        preparedByName: actor.name,
        notes: notes,
        status: RequisitionStatus.draft,
        createdAt: Timestamp.now(),
        itemIds: lines.map((line) => line.id).toList(),
        assignmentIds: const [],
        revision: 1,
      ),
    );
    for (final line in lines) {
      batch.set(items(ref.id).doc(line.id), line);
    }
    _log(batch, ref.id, number, actor, 'create', 1);
    return batch.commit();
  }

  Future<void> editDraft(
    SavedRequisition original,
    AppUser actor,
    RequisitionTriggerType trigger,
    String notes,
    List<RequisitionItem> lines,
  ) {
    _requireOfficer(actor);
    original.checkComplete();
    _validateLines(lines);
    final header = original.header;
    if (header.status != RequisitionStatus.draft) {
      throw StateError('Only drafts can be edited.');
    }
    if (header.triggerSourceId != null && trigger != header.triggerType) {
      throw StateError('The trigger is linked to a planning record.');
    }
    final old = {for (final line in original.lines) line.id: line};
    final batch = _firestore.batch();
    batch.update(requisitions.doc(header.id), {
      if (trigger != header.triggerType) 'triggerType': trigger.wireValue,
      if (notes != header.notes) 'notes': notes,
      'itemIds': lines.map((line) => line.id).toList(),
      'revision': header.revision + 1,
    });
    for (final line in lines) {
      final ref = items(header.id).doc(line.id);
      final previous = old.remove(line.id);
      if (previous == null) {
        batch.set(ref, line);
      } else {
        final before = previous.toFirestore();
        final changes = line.toFirestore()
          ..removeWhere((key, value) => before[key] == value);
        if (changes.isNotEmpty) batch.update(ref, changes);
      }
    }
    for (final removed in old.keys) {
      batch.delete(items(header.id).doc(removed));
    }
    return batch.commit();
  }

  Future<void> submit(SavedRequisition original, AppUser actor) {
    _requireOfficer(actor);
    original.checkComplete();
    _validateLines(original.lines);
    final header = original.header;
    if (header.status != RequisitionStatus.draft) {
      throw StateError('Only drafts can be submitted.');
    }
    final batch = _firestore.batch();
    batch.update(requisitions.doc(header.id), {
      'status': 'submitted',
      'revision': header.revision + 1,
      if (header.itemIds == null)
        'itemIds': original.lines.map((line) => line.id).toList(),
    });
    _log(
      batch,
      header.id,
      header.requisitionNo,
      actor,
      'submit',
      header.revision + 1,
    );
    _notify(
      batch,
      userId: actor.uid,
      title: 'Requisition submitted',
      message: '${header.requisitionNo} was submitted for review.',
      requisitionId: header.id,
    );
    return batch.commit();
  }

  CollectionReference<RequisitionReview> reviews(String requisitionId) =>
      requisitions
          .doc(requisitionId)
          .collection('reviews')
          .withConverter<RequisitionReview>(
            fromFirestore: RequisitionReview.fromFirestore,
            toFirestore: (value, _) => value.toFirestore(),
          );

  Future<RequisitionReview?> getReview(
    String requisitionId,
    String reviewId,
  ) async {
    final snapshot = await reviews(requisitionId).doc(reviewId).get();
    return snapshot.data();
  }

  Stream<List<RequisitionReview>> watchReviews(
    String requisitionId, {
    int limit = 50,
    RequisitionReview? after,
  }) {
    var query = reviews(requisitionId)
        .orderBy('decidedAt', descending: true)
        .orderBy(FieldPath.documentId, descending: true);
    if (after != null) query = query.startAfter([after.decidedAt, after.id]);
    return query
        .limit(limit)
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  Future<void> recordDecision(
    Requisition header,
    AppUser actor, {
    required ReviewDecision decision,
    required String reviewerName,
    required DateTime decidedAt,
    required String remarks,
    required List<Uint8List> pages,
  }) {
    if (header.status != RequisitionStatus.submitted) {
      throw StateError('Only submitted requisitions can be reviewed.');
    }
    final recordingForManager = actor.role == UserRole.procurementOfficer;
    if (!actor.role.canReviewRequisitions && !recordingForManager) {
      throw StateError('Staff access is required to record this decision.');
    }
    if (decision == ReviewDecision.approved &&
        actor.uid == header.preparedBy &&
        !recordingForManager) {
      throw StateError('The preparer cannot approve their own requisition.');
    }
    if (decision == ReviewDecision.denied) {
      throw ArgumentError('Choose return for revision or cancel.');
    }
    if (decision != ReviewDecision.approved && remarks.trim().isEmpty) {
      throw ArgumentError(
        'Explain why this requisition is being returned or cancelled.',
      );
    }
    final name = reviewerName.trim();
    if (name.isEmpty) throw ArgumentError('Enter the manager’s name.');
    if ((decision == ReviewDecision.approved || recordingForManager) &&
        pages.isEmpty) {
      throw ArgumentError('Attach the manager’s signed decision page.');
    }
    final problem = Scan.payloadError(pages, name, remarks);
    if (problem != null) throw ArgumentError(problem);
    final revision = header.revision + 1;
    final review = reviews(header.id).doc('round-$revision');
    final batch = _firestore.batch();
    final ids = <String>[];
    final now = Timestamp.now();
    for (var i = 0; i < pages.length; i++) {
      final ref = scans.doc();
      ids.add(ref.id);
      batch.set(
        ref,
        Scan(
          id: ref.id,
          requisitionId: header.id,
          reviewId: review.id,
          page: i + 1,
          mimeType: 'image/jpeg',
          dataBase64: base64Encode(pages[i]),
          createdAt: now,
        ),
      );
    }
    batch.set(
      review,
      RequisitionReview(
        id: review.id,
        decision: decision,
        reviewerName: name,
        recordedBy: actor.uid,
        scanIds: ids,
        remarks: remarks.trim(),
        decidedAt: Timestamp.fromDate(decidedAt),
        recordedOnBehalfOfManager: recordingForManager,
      ),
    );
    batch.update(requisitions.doc(header.id), {
      'status': decision.resultingStatus.wireValue,
      'revision': revision,
    });
    _log(
      batch,
      header.id,
      header.requisitionNo,
      actor,
      decision.auditAction,
      revision,
    );
    _notify(
      batch,
      userId: header.preparedBy,
      title: 'Requisition ${decision.label.toLowerCase()}',
      message:
          '${header.requisitionNo} was ${decision.label.toLowerCase()} by $name.',
      requisitionId: header.id,
    );
    return batch.commit();
  }

  Future<void> resolveDenial(
    Requisition header,
    AppUser actor, {
    required bool returnForRevision,
  }) {
    if (!actor.role.canReviewRequisitions) {
      throw StateError('Only a manager or admin can resolve a denial.');
    }
    if (header.status != RequisitionStatus.denied) {
      throw StateError('Only a denied requisition can be resolved.');
    }
    final revision = header.revision + 1;
    final batch = _firestore.batch();
    batch.update(requisitions.doc(header.id), {
      'status': returnForRevision ? 'draft' : 'cancelled',
      'revision': revision,
    });
    _log(
      batch,
      header.id,
      header.requisitionNo,
      actor,
      returnForRevision ? 'return_for_revision' : 'cancel',
      revision,
    );
    _notify(
      batch,
      userId: header.preparedBy,
      title: returnForRevision
          ? 'Requisition returned for revision'
          : 'Requisition cancelled',
      message: returnForRevision
          ? '${header.requisitionNo} was returned to draft for revision.'
          : '${header.requisitionNo} was cancelled.',
      requisitionId: header.id,
    );
    return batch.commit();
  }

  CollectionReference<RequisitionAssignment> assignments(
    String requisitionId,
  ) => requisitions
      .doc(requisitionId)
      .collection('assignments')
      .withConverter<RequisitionAssignment>(
        fromFirestore: RequisitionAssignment.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<RequisitionAssignment?> getAssignment(
    String requisitionId,
    String assignmentId,
  ) async {
    final snapshot = await assignments(requisitionId).doc(assignmentId).get();
    return snapshot.data();
  }

  Stream<List<RequisitionAssignment>> watchAssignments(
    String requisitionId, {
    int limit = 50,
  }) =>
      assignments(requisitionId)
          .orderBy('assignedAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Future<List<RequisitionAssignment>> loadAssignments(
    Requisition header,
  ) async {
    final ids = header.assignmentIds;
    if (ids != null) {
      final found = await Future.wait([
        for (final id in ids) assignments(header.id).doc(id).get(),
      ]);
      if (found.any((doc) => !doc.exists)) {
        throw StateError(
          'Some assignments are unavailable. Reconnect and retry.',
        );
      }
      return [for (final doc in found) doc.data()!];
    }
    final result = <RequisitionAssignment>[];
    QueryDocumentSnapshot<RequisitionAssignment>? cursor;
    while (true) {
      var query = assignments(header.id)
          .orderBy(FieldPath.documentId)
          .limit(50);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get(const GetOptions(source: Source.server));
      result.addAll(page.docs.map((doc) => doc.data()));
      if (page.docs.length < 50) return result;
      cursor = page.docs.last;
    }
  }

  Future<String> assign(
    Requisition header,
    AppUser actor,
    Consolidator consolidator,
    Supplier? supplier, {
    RequisitionItem? dryLine,
  }) async {
    if (header.status != RequisitionStatus.approved) {
      throw StateError('Only approved requisitions can receive assignments.');
    }
    if (header.assignmentIds?.isNotEmpty == true) {
      throw StateError('This purchase request already has a consolidator.');
    }
    if (!consolidator.isActive) {
      throw StateError('Select an active consolidator.');
    }
    if (dryLine != null && dryLine.kind != 'dryBeans') {
      throw StateError('Select a dried-bean request line.');
    }
    if (dryLine == null && (supplier == null || !supplier.isActive)) {
      throw StateError('Select an active supplier.');
    }
    final prior = await loadAssignments(header);
    if (prior.isNotEmpty) {
      throw StateError('This purchase request already has a consolidator.');
    }
    final ref = assignments(header.id).doc();
    final batch = _firestore.batch();
    batch.set(
      ref,
      RequisitionAssignment(
        id: ref.id,
        consolidatorId: consolidator.id,
        consolidatorName: consolidator.name,
        supplierId: dryLine == null ? supplier!.id : '',
        supplierName: dryLine == null ? supplier!.name : '',
        assignedAt: Timestamp.now(),
        status: AssignmentStatus.assigned,
        receiptIds: const [],
        dryLineId: dryLine?.id,
        dryItemId: dryLine?.itemId,
      ),
    );
    final revision = header.revision + 1;
    batch.update(requisitions.doc(header.id), {
      'assignmentIds': [ref.id],
      'openAssignmentCount': 1,
      'lastAssignmentId': ref.id,
      'revision': revision,
    });
    _log(batch, header.id, header.requisitionNo, actor, 'assign', revision);
    await batch.commit();
    return ref.id;
  }

  CollectionReference<SupplierQuote> _quotes(
    String requisitionId,
    String assignmentId,
  ) =>
      assignments(requisitionId)
          .doc(assignmentId)
          .collection('quotes')
          .withConverter(
            fromFirestore: SupplierQuote.fromFirestore,
            toFirestore: (quote, _) => quote.toFirestore(),
          );

  Stream<List<SupplierQuote>> watchQuotes(
    String requisitionId,
    String assignmentId,
  ) => _quotes(requisitionId, assignmentId)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  void _checkOpenQuotes(RequisitionAssignment assignment) {
    if (!assignment.isDryPurchase ||
        assignment.status != AssignmentStatus.assigned ||
        assignment.agreedQuoteId != null) {
      throw StateError('This assignment is no longer accepting quotes.');
    }
  }

  void _checkQuoteTerms(int quantityG, int? pricePerKg) {
    if (quantityG <= 0 ||
        quantityG > maxReceiptQuantity ||
        (pricePerKg != null &&
            (pricePerKg <= 0 || pricePerKg > maxReceiptPriceCentavos))) {
      throw ArgumentError('Enter a valid weight and positive price per kg.');
    }
  }

  Future<void> requestQuote(
    String requisitionId,
    RequisitionAssignment assignment,
    Supplier supplier,
    AppUser actor, {
    required int quantityG,
    required String notes,
    int? pricePerKg,
  }) async {
    _checkOpenQuotes(assignment);
    _checkQuoteTerms(quantityG, pricePerKg);
    if (!supplier.isApproved || notes.trim().length > 500) {
      throw ArgumentError(
        'Select an approved seller and use at most 500 characters for notes.',
      );
    }
    final ref = _quotes(requisitionId, assignment.id).doc();
    await ref.set(
      SupplierQuote(
        id: ref.id,
        supplierId: supplier.id,
        supplierName: supplier.name,
        quantityG: quantityG,
        pricePerKg: pricePerKg,
        notes: notes.trim(),
        status: QuoteStatus.requested,
        recordedBy: actor.uid,
        createdAt: Timestamp.now(),
      ),
    );
  }

  Future<void> declineQuote(
    String requisitionId,
    RequisitionAssignment assignment,
    SupplierQuote quote,
    String reason,
  ) async {
    _checkOpenQuotes(assignment);
    if (quote.status != QuoteStatus.requested ||
        reason.trim().isEmpty ||
        reason.trim().length > 500) {
      throw ArgumentError('Enter a reason for declining this quote.');
    }
    await _quotes(requisitionId, assignment.id).doc(quote.id).update({
      'status': 'declined',
      'declineReason': reason.trim(),
    });
  }

  Future<void> agreeQuote(
    String requisitionId,
    RequisitionAssignment assignment,
    SupplierQuote quote, {
    required int quantityG,
    required int pricePerKg,
    required String agreementReference,
  }) async {
    _checkOpenQuotes(assignment);
    _checkQuoteTerms(quantityG, pricePerKg);
    final reference = agreementReference.trim();
    if (quote.status != QuoteStatus.requested ||
        reference.isEmpty ||
        reference.length > 120) {
      throw ArgumentError('Enter the signed quote reference.');
    }
    final batch = _firestore.batch();
    batch.update(_quotes(requisitionId, assignment.id).doc(quote.id), {
      'quantityG': quantityG,
      'pricePerKg': pricePerKg,
      'status': 'agreed',
      'agreedAt': Timestamp.now(),
      'agreementReference': reference,
    });
    batch.update(assignments(requisitionId).doc(assignment.id), {
      if (assignment.supplierId.isNotEmpty) 'supplierId': quote.supplierId,
      if (assignment.supplierId.isNotEmpty) 'supplierName': quote.supplierName,
      'agreedQuoteId': quote.id,
      'agreedQuantityG': quantityG,
      'agreedPricePerKg': pricePerKg,
    });
    await batch.commit();
  }

  Future<SupplierQuote?> getAssignmentQuote(
    String requisitionId,
    String assignmentId,
    String quoteId,
  ) async =>
      (await _quotes(requisitionId, assignmentId).doc(quoteId).get()).data();

  Stream<List<Inspection>> watchPickupInspections(
    String requisitionId,
    String assignmentId,
  ) =>
      QualityRepository(_firestore).inspections
          .where('assignmentId', isEqualTo: assignmentId)
          .orderBy('inspectedAt', descending: true)
          .snapshots()
          .map(
            (snapshot) => [
              for (final doc in snapshot.docs)
                if (doc.data().pickupRequisitionId == requisitionId) doc.data(),
            ],
          );

  Future<Uint8List?> loadPickupAcknowledgment(String inspectionId) async {
    final snapshot = await _pickupAcknowledgment(inspectionId).get();
    final data = snapshot.data()?['dataBase64'] as String?;
    return data == null ? null : base64Decode(data);
  }

  DocumentReference<Map<String, dynamic>> _pickupAcknowledgment(
    String inspectionId,
  ) => _firestore
      .collection('inspections')
      .doc(inspectionId)
      .collection('evidence')
      .doc(PickupInspection.signatureEvidenceId);

  Future<void> recordPickupInspection(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    PickupInspectionResult result,
  ) async {
    final assignmentRef = assignments(requisitionId).doc(assignment.id);
    final quality = QualityRepository(_firestore);
    final inspectionRef = quality.inspections.doc();
    final logRef = ActivityLogService(_firestore).collection
        .doc('pickup_${inspectionRef.id}');
    final cutoffs = await quality.loadGradeCutoffs();

    await _firestore.runTransaction((transaction) async {
      final current = (await transaction.get(assignmentRef)).data();
      final quoteId = current?.agreedQuoteId;
      if (current == null ||
          !current.canRecordPickupInspection ||
          quoteId == null ||
          quoteId != assignment.agreedQuoteId ||
          current.latestPickupInspectionId !=
              assignment.latestPickupInspectionId) {
        throw StateError(
          'The purchase changed. Reload before recording pickup QA.',
        );
      }
      final quote = (await transaction.get(
        _quotes(requisitionId, current.id).doc(quoteId),
      )).data();
      if (quote == null ||
          quote.status != QuoteStatus.agreed ||
          (current.supplierId.isNotEmpty &&
              quote.supplierId != current.supplierId) ||
          (current.supplierName.isNotEmpty &&
              quote.supplierName != current.supplierName) ||
          quote.quantityG != current.agreedQuantityG ||
          quote.pricePerKg != current.agreedPricePerKg) {
        throw StateError(
          'Pickup QA requires the agreed quote for this purchase.',
        );
      }

      final previousId = current.latestPickupInspectionId;
      Inspection? previous;
      if (previousId != null) {
        previous = (await transaction.get(quality.inspections.doc(previousId)))
            .data();
        final pickup = previous?.pickup;
        if (previous == null ||
            pickup == null ||
            pickup.requisitionId != requisitionId ||
            pickup.assignmentId != current.id ||
            pickup.quoteId != quoteId ||
            previous.supplierId != quote.supplierId ||
            !pickup.result.replacementRequired) {
          throw StateError('There is no replacement awaiting re-inspection.');
        }
      }

      final error = result.validate(
        maxWeightG:
            previous?.pickup?.result.rejectedWeightG ??
            PickupInspectionResult.maxInspectedWeightG,
      );
      if (error != null) throw ArgumentError(error);

      final receiptRef = receipts(requisitionId, current.id).doc(quoteId);
      final hasReceipt = current.receiptIds?.contains(quoteId) == true;
      if (hasReceipt) {
        final receipt = (await transaction.get(receiptRef)).data();
        if (receipt?.quoteId != quoteId ||
            receipt?.itemId != current.dryItemId) {
          throw StateError(
            'The purchase receipt does not match the agreed quote.',
          );
        }
      }

      final supplierRef = _firestore
          .collection('suppliers')
          .doc(quote.supplierId);
      final supplierSnapshot = await transaction.get(supplierRef);
      if (!supplierSnapshot.exists) {
        throw StateError('The seller record is unavailable.');
      }
      final supplier = Supplier.fromFirestore(supplierSnapshot);
      // A concurrent inspection also changes this supplier document. Firestore
      // retries the transaction and reloads the sample set in that case.
      final recent = await quality.recentSamples(supplier.id, serverOnly: true);
      final now = DateTime.now();
      final previousDate = previous?.inspectedAt.toDate();
      final inspectedAt = previousDate != null && !now.isAfter(previousDate)
          ? previousDate.add(const Duration(microseconds: 1))
          : now;
      final signature = result.signatureJpeg;
      final plan = planInspection(
        inspectionId: inspectionRef.id,
        activityLogId: logRef.id,
        supplier: supplier,
        inspectedBy: actor.uid,
        totalWeightG: result.totalWeightG,
        defectiveWeightG: result.rejectedWeightG,
        inspectedAt: inspectedAt,
        now: now,
        existingRecent: recent,
        receiptPath: hasReceipt ? receiptRef.path : null,
        pickup: PickupInspection(
          requisitionId: requisitionId,
          assignmentId: current.id,
          quoteId: quoteId,
          consolidatorName: current.consolidatorName,
          result: result,
          receiptId: hasReceipt ? receiptRef.id : null,
          reinspectionOf: previous?.pickup?.reinspectionOf ?? previous?.id,
          previousInspectionId: previous?.id,
          replacedAt: previous == null ? null : Timestamp.fromDate(inspectedAt),
          signatureScanId: signature == null
              ? null
              : PickupInspection.signatureEvidenceId,
        ),
        cutoffs: cutoffs,
      );

      transaction
        ..set(inspectionRef, plan.inspection)
        ..update(assignmentRef, {'latestPickupInspectionId': inspectionRef.id})
        ..update(supplierRef, plan.supplierSummary)
        ..set(logRef, plan.activityLog);
      if (signature != null) {
        transaction.set(_pickupAcknowledgment(inspectionRef.id), {
          'mimeType': 'image/jpeg',
          'dataBase64': base64Encode(signature),
        });
      }
    });
  }

  Future<void> recordWetPickupInspection(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    WetPickupWeights weights, {
    String? wetLineId,
    String? receiptId,
  }) async {
    final error = weights.validate();
    if (error != null) throw ArgumentError(error);
    if ((wetLineId == null) == (receiptId == null)) {
      throw ArgumentError('Select a wet-bean request line or receipt.');
    }

    final assignmentRef = assignments(requisitionId).doc(assignment.id);
    final quality = QualityRepository(_firestore);
    final inspectionRef = quality.inspections.doc();
    final logRef = ActivityLogService(_firestore).collection
        .doc('pickup_${inspectionRef.id}');
    await _firestore.runTransaction((transaction) async {
      final current = (await transaction.get(assignmentRef)).data();
      final header = (await transaction.get(requisitions.doc(requisitionId)))
          .data();
      if (current == null ||
          current.isDryPurchase ||
          current.status == AssignmentStatus.reconciled ||
          current.supplierId != assignment.supplierId ||
          header == null ||
          (header.status != RequisitionStatus.approved &&
              header.status != RequisitionStatus.purchased) ||
          header.assignmentIds?.contains(current.id) == false) {
        throw StateError('The wet purchase assignment is unavailable.');
      }
      if (current.wetPickupInspectionId != null) {
        throw StateError('Pickup QA is already recorded for this assignment.');
      }
      if (current.supplierId.trim().isEmpty ||
          current.supplierId == SuppliersRepository.walkInId) {
        throw StateError(
          'Pickup QA requires a named supplier so the grade is attributed to the right farm.',
        );
      }

      String? receiptPath;
      if (receiptId != null) {
        final receiptRef = receipts(requisitionId, current.id).doc(receiptId);
        final receipt = (await transaction.get(receiptRef)).data();
        if (receipt?.isWetBeans != true ||
            receipt?.itemId != wetBeansItemId ||
            current.receiptIds?.contains(receiptId) == false) {
          throw StateError('Select a wet-bean receipt from this assignment.');
        }
        receiptPath = receiptRef.path;
      } else {
        final line = (await transaction.get(
          items(requisitionId).doc(wetLineId),
        )).data();
        if (line?.isWetBeans != true ||
            line?.itemId != wetBeansItemId ||
            header.itemIds?.contains(wetLineId) == false) {
          throw StateError('Select a wet-bean line from this requisition.');
        }
      }

      final supplierRef = _firestore
          .collection('suppliers')
          .doc(current.supplierId);
      final supplierSnapshot = await transaction.get(supplierRef);
      if (!supplierSnapshot.exists) {
        throw StateError('The farmer’s supplier record is unavailable.');
      }
      final supplier = Supplier.fromFirestore(supplierSnapshot);
      final cutoffs = await quality.loadGradeCutoffs(transaction: transaction);
      // An inspection updates this supplier document, causing a concurrent
      // transaction to retry and read the current set of grading samples.
      final recent = await quality.recentSamples(supplier.id, serverOnly: true);
      final now = DateTime.now();
      final plan = planInspection(
        inspectionId: inspectionRef.id,
        activityLogId: logRef.id,
        supplier: supplier,
        inspectedBy: actor.uid,
        totalWeightG: weights.totalWeightG,
        defectiveWeightG: weights.defectiveWeightG,
        inspectedAt: now,
        now: now,
        existingRecent: recent,
        cutoffs: cutoffs,
        receiptPath: receiptPath,
        wetPickup: WetPickupInspection(
          requisitionId: requisitionId,
          assignmentId: current.id,
          consolidatorName: current.consolidatorName,
          weights: weights,
          wetLineId: wetLineId,
          receiptId: receiptId,
        ),
      );
      transaction
        ..set(inspectionRef, plan.inspection)
        ..update(assignmentRef, {'wetPickupInspectionId': inspectionRef.id})
        ..update(supplierRef, plan.supplierSummary)
        ..set(logRef, plan.activityLog);
    });
  }

  DocumentReference<Map<String, dynamic>> _purchaseEvidence(
    String requisitionId,
    String assignmentId,
    PurchaseEvidenceKind kind,
    String? receiptId,
  ) =>
      assignments(requisitionId)
          .doc(assignmentId)
          .collection('purchaseEvidence')
          .doc(kind.documentId(receiptId));

  Future<({String? signer, Uint8List image})?> loadPurchaseEvidence(
    String requisitionId,
    String assignmentId,
    PurchaseEvidenceKind kind, {
    String? receiptId,
  }) async {
    final doc = await _purchaseEvidence(
      requisitionId,
      assignmentId,
      kind,
      receiptId,
    ).get();
    final data = doc.data();
    return data == null
        ? null
        : (
            signer: data['signer'] as String?,
            image: base64Decode(data['dataBase64'] as String),
          );
  }

  Future<void> recordPurchaseEvidence(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    PurchaseEvidenceKind kind,
    Uint8List image, {
    String? signer,
    String? receiptId,
  }) async {
    final name = signer?.trim();
    if (kind == PurchaseEvidenceKind.receipt
        ? receiptId == null
        : (name == null || name.isEmpty || name.length > 120)) {
      throw ArgumentError('Select a receipt or enter the signer’s name.');
    }
    final error = Scan.payloadError([image], name ?? '', '');
    if (error != null) throw ArgumentError(error);
    final ref = _purchaseEvidence(
      requisitionId,
      assignment.id,
      kind,
      receiptId,
    );
    await ref.set({
      'kind': kind.name,
      'recordedBy': actor.uid,
      'recordedAt': FieldValue.serverTimestamp(),
      'dataBase64': base64Encode(image),
      if (kind != PurchaseEvidenceKind.receipt) 'signer': name,
      if (kind == PurchaseEvidenceKind.receipt) 'receiptId': receiptId,
      if (kind == PurchaseEvidenceKind.wetSupplierConfirmation)
        'inspectionId': assignment.wetPickupInspectionId,
    });
  }

  DocumentReference<Map<String, dynamic>> _supplierNotice(
    String requisitionId,
    String assignmentId,
    SupplierNoticeKind kind,
  ) =>
      assignments(requisitionId)
          .doc(assignmentId)
          .collection('supplierNotices')
          .doc(kind.name);

  Future<({String name, SupplierContactMethod method, Timestamp at})?>
  loadSupplierNotice(
    String requisitionId,
    String assignmentId,
    SupplierNoticeKind kind,
  ) async {
    final data = (await _supplierNotice(
      requisitionId,
      assignmentId,
      kind,
    ).get()).data();
    if (data == null) return null;
    return (
      name: data['notifiedName'] as String,
      method: SupplierContactMethod.values.byName(data['method'] as String),
      at: data['recordedAt'] as Timestamp,
    );
  }

  Future<void> recordSupplierNotice(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    SupplierNoticeKind kind,
    SupplierContactMethod method,
    String notifiedName,
  ) async {
    final name = notifiedName.trim();
    if (name.isEmpty || name.length > 120) {
      throw ArgumentError('Enter the name of the supplier contact.');
    }
    final batch = _firestore.batch();
    batch.set(_supplierNotice(requisitionId, assignment.id, kind), {
      'recordedBy': actor.uid,
      'recordedAt': FieldValue.serverTimestamp(),
      'supplierId': assignment.supplierId,
      'notifiedName': name,
      'method': method.name,
    });
    ActivityLogService(_firestore).addToBatch(
      batch,
      id: 'supplier-notice_${requisitionId}_${assignment.id}_${kind.name}',
      userId: actor.uid,
      action: 'record_supplier_notice',
      entityType: 'supplierNotice',
      entityId: assignment.id,
      description:
          'Recorded ${kind.label.toLowerCase()} for ${assignment.supplierName}.',
      newValues: {
        'requisitionId': requisitionId,
        'kind': kind.name,
        'supplierId': assignment.supplierId,
        'notifiedName': name,
        'method': method.name,
      },
    );
    await batch.commit();
  }

  Future<void> issueCash(
    String requisitionId,
    RequisitionAssignment assignment,
    Supplier supplier,
    AppUser actor, {
    required int amountIssued,
    required String issuedByName,
    String? acknowledgmentReceiptNo,
  }) {
    if (assignment.status != AssignmentStatus.assigned) {
      throw StateError('Cash has already been issued for this assignment.');
    }
    if ((!assignment.isDryPurchase || assignment.supplierId.isNotEmpty) &&
            assignment.supplierId != supplier.id ||
        amountIssued < 0 ||
        issuedByName.trim().isEmpty) {
      throw ArgumentError('Check the supplier, amount and cashier name.');
    }
    final receiptNo = acknowledgmentReceiptNo?.trim();
    if (assignment.isDryPurchase &&
        (assignment.agreedQuoteId == null || !supplier.isApproved)) {
      throw StateError(
        'Agree a signed quote from an approved seller before issuing cash.',
      );
    }
    if (supplier.isRegular && (receiptNo == null || receiptNo.isEmpty)) {
      throw ArgumentError('Enter the acknowledgment receipt number.');
    }
    if (amountIssued > maxCashCentavos) {
      throw ArgumentError('The cash advance is above the supported amount.');
    }
    final batch = _firestore.batch();
    batch.update(assignments(requisitionId).doc(assignment.id), {
      'status': AssignmentStatus.issued.wireValue,
      'amountIssued': amountIssued,
      'issuedByName': issuedByName.trim(),
      'issuedRecordedBy': actor.uid,
      'issuedAt': Timestamp.now(),
      'acknowledgmentReceiptNo': supplier.isRegular ? receiptNo : null,
    });
    _assignmentLog(
      batch,
      requisitionId,
      assignment.id,
      actor,
      action: 'issue_cash',
      sequence: 'issue',
      description:
          'Cash advance recorded by ${actor.name} for ${supplier.name}.',
      values: {
        'amountIssued': amountIssued,
        'cashierName': issuedByName.trim(),
      },
    );
    return batch.commit();
  }

  CollectionReference<AssignmentReceipt> receipts(
    String requisitionId,
    String assignmentId,
  ) =>
      assignments(requisitionId)
          .doc(assignmentId)
          .collection('receipts')
          .withConverter<AssignmentReceipt>(
            fromFirestore: AssignmentReceipt.fromFirestore,
            toFirestore: (value, _) => value.toFirestore(),
          );

  Future<AssignmentReceipt?> getReceipt(
    String requisitionId,
    String assignmentId,
    String receiptId,
  ) async {
    final snapshot = await receipts(
      requisitionId,
      assignmentId,
    ).doc(receiptId).get();
    return snapshot.data();
  }

  Stream<List<AssignmentReceipt>> watchReceipts(
    String requisitionId,
    String assignmentId, {
    int limit = 50,
  }) => receipts(requisitionId, assignmentId)
      .limit(limit)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Future<List<AssignmentReceipt>> loadReceipts(
    String requisitionId,
    RequisitionAssignment assignment,
  ) async {
    final ids = assignment.receiptIds;
    if (ids != null) {
      final found = await Future.wait([
        for (final id in ids)
          receipts(requisitionId, assignment.id).doc(id).get(),
      ]);
      if (found.any((doc) => !doc.exists)) {
        throw StateError(
          'Some receipt lines are unavailable. Reconnect and retry.',
        );
      }
      return [for (final doc in found) doc.data()!];
    }
    final result = <AssignmentReceipt>[];
    QueryDocumentSnapshot<AssignmentReceipt>? cursor;
    while (true) {
      var query = receipts(
        requisitionId,
        assignment.id,
      ).orderBy(FieldPath.documentId).limit(50);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get(const GetOptions(source: Source.server));
      result.addAll(page.docs.map((doc) => doc.data()));
      if (page.docs.length < 50) return result;
      cursor = page.docs.last;
    }
  }

  /// Finds outstanding purchase lines across requisitions in bounded pages.
  Future<List<ReceivingQueueEntry>> loadReceivingQueue() async {
    final result = <ReceivingQueueEntry>[];
    final inventory = InventoryRepository(_firestore);
    Future<List<ReceivingQueueEntry>> entriesForHeader(
      QueryDocumentSnapshot<Requisition> headerDoc,
    ) async {
      final entries = <ReceivingQueueEntry>[];
      final header = headerDoc.data();
      for (final assignment in await loadAssignments(header)) {
        if (assignment.status != AssignmentStatus.issued &&
            assignment.status != AssignmentStatus.reconciled) {
          continue;
        }
        for (final receipt in await loadReceipts(header.id, assignment)) {
          if (receipt.isFullyReceived ||
              await inventory.getStockMovement(
                    'purchase_${assignment.id}_${receipt.id}',
                  ) !=
                  null) {
            continue;
          }
          entries.add((
            header: header,
            assignment: assignment,
            receipt: receipt,
            pending: headerDoc.metadata.hasPendingWrites,
          ));
        }
      }
      return entries;
    }

    for (final status in [
      RequisitionStatus.purchased,
      RequisitionStatus.reconciled,
    ]) {
      QueryDocumentSnapshot<Requisition>? cursor;
      while (true) {
        var query = requisitions
            .where('status', isEqualTo: status.wireValue)
            .limit(50);
        if (cursor != null) query = query.startAfterDocument(cursor);
        final page = await query.get(const GetOptions(source: Source.server));
        for (var offset = 0; offset < page.docs.length; offset += 4) {
          final end = offset + 4 < page.docs.length
              ? offset + 4
              : page.docs.length;
          final groups = await Future.wait(
            page.docs.sublist(offset, end).map(entriesForHeader),
          );
          for (final entries in groups) {
            result.addAll(entries);
          }
        }
        if (page.docs.length < 50) break;
        cursor = page.docs.last;
      }
    }
    result.sort(
      (a, b) => a.header.requisitionNo.compareTo(b.header.requisitionNo),
    );
    return result;
  }

  void _assignmentLog(
    WriteBatch batch,
    String requisitionId,
    String assignmentId,
    AppUser actor, {
    required String action,
    required String sequence,
    required String description,
    required Map<String, dynamic> values,
  }) {
    ActivityLogService(_firestore).addToBatch(
      batch,
      id: '${requisitionId}_${assignmentId}_$sequence',
      userId: actor.uid,
      action: action,
      entityType: 'requisitionAssignment',
      entityId: assignmentId,
      description: description,
      newValues: {'requisitionId': requisitionId, ...values},
    );
  }

  Future<void> addReceipts(
    String requisitionId,
    RequisitionAssignment assignment, {
    required AppUser actor,
    required String receiptNo,
    required List<AssignmentReceipt> lines,
    String? pickupInspectionId,
  }) async {
    if (assignment.status != AssignmentStatus.issued) {
      throw StateError('Issue cash before recording receipts.');
    }
    if (receiptNo.trim().isEmpty ||
        lines.isEmpty ||
        lines.length > maxReceiptLinesPerSave ||
        lines.any(
          (line) =>
              line.itemId.isEmpty ||
              line.itemName.trim().isEmpty ||
              line.quantity <= 0 ||
              line.quantity > maxReceiptQuantity ||
              line.unitPrice < 0 ||
              line.unitPrice > maxReceiptPriceCentavos,
        )) {
      throw ArgumentError(
        'Check the receipt number, quantities and prices. Save up to three lines at a time.',
      );
    }
    final prior = await loadReceipts(requisitionId, assignment);
    if (prior.length + lines.length > 248) {
      throw StateError(
        'This assignment has too many receipt lines for one reconciliation.',
      );
    }
    final assignmentRef = assignments(requisitionId).doc(assignment.id);
    final current = (await assignmentRef.get()).data();
    if (current == null ||
        current.status != AssignmentStatus.issued ||
        (current.receiptIds != null &&
            !listEquals(
              current.receiptIds,
              prior.map((line) => line.id).toList(),
            ))) {
      throw StateError(
        'Receipts changed. Reload the assignment before saving.',
      );
    }
    if (current.isDryPurchase) {
      if (prior.isNotEmpty ||
          lines.length != 1 ||
          lines.single.itemId != current.dryItemId ||
          lines.single.isWetBeans ||
          lines.single.pricingUnit != 'kg') {
        throw StateError('Record one receipt for the dried-bean assignment.');
      }
      final payment = await _dryPayment(
        requisitionId,
        current,
        pickupInspectionId,
      );
      if (lines.single.quantity != payment.payableWeightG ||
          lines.single.unitPrice != payment.unitPrice) {
        throw StateError(
          'Use the payable weight and agreed quote price shown on the assignment.',
        );
      }
      await _verifyDryPaymentWeights(payment);
    }
    final wetLines = lines.where((line) => line.isWetBeans).toList();
    if (wetLines.isNotEmpty) {
      final inspection = pickupInspectionId == null
          ? null
          : await QualityRepository(_firestore)
                .getInspection(pickupInspectionId);
      final pickup = inspection?.wetPickup;
      final line = wetLines.first;
      if (prior.isNotEmpty ||
          wetLines.length != 1 ||
          pickupInspectionId != current.wetPickupInspectionId ||
          inspection?.supplierId != current.supplierId ||
          pickup == null ||
          pickup.requisitionId != requisitionId ||
          pickup.assignmentId != current.id ||
          pickup.receiptId != null ||
          line.itemId != wetBeansItemId ||
          line.pricingUnit != 'kg' ||
          line.quantity != pickup.weights.extractedBeanWeightG) {
        throw StateError(
          'Record wet-bean pickup QA first and use its extracted weight on the first receipt.',
        );
      }
    }
    final oldTotal = receiptTotal(prior);
    final newTotal = oldTotal + receiptTotal(lines);
    if (newTotal > BigInt.from(maxCashCentavos)) {
      throw ArgumentError('The receipt total is above the supported amount.');
    }
    if (prior.isNotEmpty && current.receiptTotalCentavos == null) {
      _requireCheckableLegacyReceipts(current, prior);
      await assignmentRef.update({'receiptTotalCentavos': oldTotal.toInt()});
    }
    final batch = _firestore.batch();
    final ids = <String>[...prior.map((line) => line.id)];
    for (final line in lines) {
      final ref = receipts(requisitionId, assignment.id).doc(
        line.isWetBeans ? 'wet-$pickupInspectionId' : current.agreedQuoteId,
      );
      ids.add(ref.id);
      batch.set(
        ref,
        AssignmentReceipt(
          id: ref.id,
          receiptNo: receiptNo.trim(),
          itemId: line.itemId,
          itemName: line.itemName,
          quantity: line.quantity,
          unitPrice: line.unitPrice,
          pricingUnit: line.pricingUnit,
          kind: line.kind,
          quoteId: current.agreedQuoteId,
          pickupInspectionId: current.isDryPurchase || line.isWetBeans
              ? pickupInspectionId
              : null,
        ),
      );
    }
    batch.update(assignmentRef, {
      'receiptIds': ids,
      'receiptTotalCentavos': newTotal.toInt(),
      if (current.isDryPurchase) 'dryPaymentInspectionId': pickupInspectionId,
    });
    _assignmentLog(
      batch,
      requisitionId,
      assignment.id,
      actor,
      action: 'record_receipts',
      sequence: 'receipts_${ids.length}',
      description: 'Recorded receipt ${receiptNo.trim()} for the assignment.',
      values: {
        'receiptNo': receiptNo.trim(),
        'lineCount': lines.length,
        'receiptTotalCentavos': newTotal.toInt(),
      },
    );
    return batch.commit();
  }

  Future<DryPayment> _dryPayment(
    String requisitionId,
    RequisitionAssignment assignment,
    String? expectedInspectionId,
  ) async {
    if (!assignment.isDryPurchase ||
        assignment.status != AssignmentStatus.issued ||
        assignment.receiptIds?.isEmpty != true ||
        assignment.dryPaymentInspectionId != null) {
      throw StateError(
        'This assignment is unavailable for dried-bean payment.',
      );
    }
    if (assignment.latestPickupInspectionId == null) {
      throw StateError('Record pickup quality inspection before payment.');
    }
    if (expectedInspectionId != assignment.latestPickupInspectionId) {
      throw StateError(
        'Pickup inspection changed. Review the updated payment amount.',
      );
    }
    final history = await QualityRepository(_firestore).inspections
        .where('assignmentId', isEqualTo: assignment.id)
        .get(const GetOptions(source: Source.server));
    final payment = DryPayment.fromHistory(
      requisitionId,
      assignment,
      history.docs.map((doc) => doc.data()),
    );
    if (payment == null) {
      throw StateError('The pickup inspection history is incomplete.');
    }
    if (payment.replacementPending) {
      throw StateError('Re-inspect the requested replacement before payment.');
    }
    return payment;
  }

  Future<void> _verifyDryPaymentWeights(DryPayment payment) async {
    // Verify each immutable link independently so older or long histories fit
    // within Firestore rules' per-request document access limits.
    final inspections = QualityRepository(_firestore).inspections;
    var accepted = 0;
    for (final inspection in payment.inspections) {
      accepted += eligibleDryWeight(inspection.pickup!.result);
      if (inspection.acceptedThroughG != accepted) {
        await inspections.doc(inspection.id).update({
          'acceptedThroughG': accepted,
        });
      }
    }
  }

  Future<void> closeDryPurchaseWithoutPayment(
    String requisitionId,
    RequisitionAssignment assignment,
    AppUser actor,
    String pickupInspectionId,
  ) async {
    final assignmentRef = assignments(requisitionId).doc(assignment.id);
    final current = (await assignmentRef.get()).data();
    if (current == null) {
      throw StateError('The purchase assignment is unavailable.');
    }
    final payment = await _dryPayment(
      requisitionId,
      current,
      pickupInspectionId,
    );
    if (payment.payableWeightG != 0) {
      throw StateError(
        'The inspection has accepted beans to record on a receipt.',
      );
    }
    await _verifyDryPaymentWeights(payment);
    final batch = _firestore.batch()
      ..update(assignmentRef, {
        'dryPaymentInspectionId': pickupInspectionId,
        'receiptTotalCentavos': 0,
      });
    _assignmentLog(
      batch,
      requisitionId,
      assignment.id,
      actor,
      action: 'record_no_dry_purchase',
      sequence: 'no_dry_purchase',
      description: 'Closed dried-bean pickup with no accepted weight or supplier payment.',
      values: {'pickupInspectionId': pickupInspectionId},
    );
    await batch.commit();
  }

  void _requireCheckableLegacyReceipts(
    RequisitionAssignment assignment,
    List<AssignmentReceipt> lines,
  ) {
    if (assignment.receiptIds == null ||
        lines.length > maxLegacyReceiptLinesForCashCheck) {
      throw StateError(
        'This legacy assignment needs a verified receipt total before changing its cash records.',
      );
    }
  }

  Future<void> markPurchased(Requisition header, AppUser actor) async {
    _requireOfficer(actor);
    if (header.status != RequisitionStatus.approved) {
      throw StateError('Only approved requisitions can be marked purchased.');
    }
    final all = await loadAssignments(header);
    if (all.isEmpty) {
      throw StateError('Assign at least one consolidator first.');
    }
    RequisitionAssignment? proof;
    for (final assignment in all) {
      final firstId = assignment.receiptIds?.firstOrNull;
      if (assignment.status == AssignmentStatus.issued &&
          assignment.amountIssued != null &&
          (assignment.closedWithoutDryPurchase ||
              (firstId != null &&
                  await getReceipt(header.id, assignment.id, firstId) !=
                      null))) {
        proof = assignment;
        break;
      }
    }
    if (proof == null) {
      throw StateError(
        'Record a cash advance and a receipt or close a rejected dried-bean purchase first.',
      );
    }
    final revision = header.revision + 1;
    final batch = _firestore.batch();
    batch.update(requisitions.doc(header.id), {
      'status': 'purchased',
      'revision': revision,
      'purchaseProofAssignmentId': proof.id,
    });
    _log(batch, header.id, header.requisitionNo, actor, 'purchase', revision);
    return batch.commit();
  }

  Future<void> reconcile(
    Requisition header,
    RequisitionAssignment assignment,
    AppUser actor, {
    required int amountReturned,
    required String reconciledByName,
    String? overrideReason,
  }) async {
    if (header.status != RequisitionStatus.purchased ||
        assignment.status != AssignmentStatus.issued) {
      throw StateError(
        'Mark purchasing done and issue cash before reconciliation.',
      );
    }
    if (amountReturned < 0 ||
        amountReturned > maxCashCentavos ||
        reconciledByName.trim().isEmpty) {
      throw ArgumentError('Check the amount returned and reconciler name.');
    }
    final current = await assignments(header.id).doc(assignment.id).get();
    final currentAssignment = current.data();
    if (currentAssignment == null ||
        currentAssignment.status != AssignmentStatus.issued ||
        currentAssignment.amountIssued == null ||
        currentAssignment.receiptIds == null ||
        !listEquals(currentAssignment.receiptIds, assignment.receiptIds)) {
      throw StateError(
        'Receipts changed. Reload the assignment and reconcile again.',
      );
    }
    final all = await loadAssignments(header);
    if (all.isEmpty || !all.any((a) => a.id == assignment.id)) {
      throw StateError('The assignment list is incomplete.');
    }
    final lines = await loadReceipts(header.id, currentAssignment);
    if (lines.isEmpty && !currentAssignment.closedWithoutDryPurchase) {
      throw StateError('Record at least one receipt line first.');
    }
    if (currentAssignment.receiptTotalCentavos == null) {
      _requireCheckableLegacyReceipts(currentAssignment, lines);
    } else if (BigInt.from(currentAssignment.receiptTotalCentavos!) !=
        receiptTotal(lines)) {
      throw StateError(
        'The stored receipt total does not match the persisted receipt lines.',
      );
    }
    final difference = cashDifference(
      currentAssignment.amountIssued!,
      lines,
      amountReturned,
    );
    final reason = overrideReason?.trim();
    if (difference != BigInt.zero &&
        (!actor.role.canReviewRequisitions ||
            reason == null ||
            reason.isEmpty ||
            reason.length > 500)) {
      throw StateError(
        'A manager or admin must record a reason for a cash difference.',
      );
    }
    final batch = _firestore.batch();
    batch.update(assignments(header.id).doc(assignment.id), {
      'status': 'reconciled',
      'cashDifferenceCentavos': difference.toInt(),
      if (difference != BigInt.zero) 'cashOverrideBy': actor.uid,
      if (difference != BigInt.zero) 'cashOverrideReason': reason,
      'amountReturned': amountReturned,
      'reconciledByName': reconciledByName.trim(),
      'reconciledRecordedBy': actor.uid,
      'reconciledAt': Timestamp.now(),
      'reconciledReceiptIds': currentAssignment.receiptIds,
    });
    final revision = header.revision + 1;
    final last = all.every(
      (a) => a.id == assignment.id || a.status == AssignmentStatus.reconciled,
    );
    batch.update(requisitions.doc(header.id), {
      'revision': revision,
      'openAssignmentCount': header.openAssignmentCount - 1,
      'lastAssignmentId': assignment.id,
      if (last) 'status': 'reconciled',
    });
    _log(batch, header.id, header.requisitionNo, actor, 'reconcile', revision);
    if (last) {
      _notify(
        batch,
        userId: header.preparedBy,
        title: 'Requisition reconciled',
        message: '${header.requisitionNo} has been fully reconciled.',
        requisitionId: header.id,
      );
    }
    return batch.commit();
  }

  CollectionReference<PurchaseReceiving> receivings(
    String requisitionId,
    String assignmentId,
    String receiptId,
  ) => receipts(requisitionId, assignmentId)
      .doc(receiptId)
      .collection('receivings')
      .withConverter<PurchaseReceiving>(
        fromFirestore: PurchaseReceiving.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Stream<List<PurchaseReceiving>> watchReceivings(
    String requisitionId,
    String assignmentId,
    String receiptId,
  ) => receivings(requisitionId, assignmentId, receiptId)
      .orderBy('receivedAt', descending: true)
      .snapshots()
      .map((page) => page.docs.map((doc) => doc.data()).toList());

  String newReceivingId() => requisitions.doc().id;

  // These two absence checks are enforced again in the atomic server write.
  // A device can queue a delivery for a cached receipt without caching every guard.
  Future<T?> _receivingGuard<T>(Future<T?> read) async {
    try {
      return await read;
    } on FirebaseException catch (error) {
      if (error.code != 'unavailable') rethrow;
      return null;
    }
  }

  Future<String?> recordReceiving({
    required Requisition header,
    required RequisitionAssignment assignment,
    required AssignmentReceipt receipt,
    required String receivingId,
    required int quantity,
    required String note,
    required AppUser actor,
    String? fermentationBatchId,
    String? boxNumber,
    int? durationHours,
    String? batchCode,
    String? storageLocation,
  }) async {
    if (header.status != RequisitionStatus.purchased &&
        header.status != RequisitionStatus.reconciled) {
      throw StateError('Mark purchasing done before receiving.');
    }
    if (assignment.status != AssignmentStatus.issued &&
        assignment.status != AssignmentStatus.reconciled) {
      throw StateError('Issue cash before receiving.');
    }
    if (quantity <= 0 || note.trim().length > 500 || receivingId.isEmpty) {
      throw ArgumentError('Check the delivery quantity and note.');
    }
    final inventory = InventoryRepository(_firestore);
    final receiptRef = receipts(header.id, assignment.id).doc(receipt.id);
    final receivingRef = receivings(
      header.id,
      assignment.id,
      receipt.id,
    ).doc(receivingId);
    final current = await receiptRef.get();
    final saved = current.data();
    final previous = (await _receivingGuard(receivingRef.get()))?.data();
    if (previous != null) {
      if (previous.quantity != quantity ||
          previous.recordedBy != actor.uid ||
          previous.note != note.trim() ||
          previous.storageLocation != storageLocation?.trim()) {
        throw StateError('This delivery reference has already been used.');
      }
      if (previous.beanType != 'wet') {
        if (previous.fermentationBatchId != fermentationBatchId) {
          throw StateError('This delivery reference has already been used.');
        }
        return null;
      }
      final previousBatchId = previous.fermentationBatchId;
      final previousBatch = previousBatchId == null
          ? null
          : await inventory.getFermentationBatch(previousBatchId);
      if (previousBatch == null ||
          fermentationBatchId != null ||
          previousBatch.boxNumber != boxNumber?.trim() ||
          previousBatch.durationHours != durationHours ||
          previousBatch.batchCode != batchCode) {
        throw StateError('This delivery reference has already been used.');
      }
      return previousBatchId;
    }
    if (saved == null ||
        saved.itemId != receipt.itemId ||
        saved.isFullyReceived) {
      throw StateError(
        'Receipt line is missing or delivery is already complete.',
      );
    }
    final item = saved.isWetBeans
        ? null
        : await inventory.getInventoryItem(saved.itemId);
    final isDry =
        item?.category == InventoryCategory.bean &&
        item?.variant == InventoryVariant.dried &&
        item?.unit == InventoryUnit.g;
    final rack = storageLocation?.trim();
    if ((isDry && (rack == null || rack.isEmpty || rack.length > 120)) ||
        (!isDry && rack != null)) {
      throw ArgumentError(
        'Record a storage rack of up to 120 characters for dried beans.',
      );
    }
    if ((isDry || saved.isWetBeans) && fermentationBatchId != null) {
      throw ArgumentError(
        'This delivery cannot be linked to an existing fermentation batch.',
      );
    }
    final isBean = saved.isWetBeans || isDry;
    if (!isBean && quantity > saved.remainingQuantity) {
      throw StateError('Delivery exceeds the remaining receipt quantity.');
    }
    if (saved.isWetBeans &&
        (boxNumber == null ||
            fermentationBoxNumber(boxNumber) == null ||
            ![120, 144, 168].contains(durationHours) ||
            batchCode == null ||
            batchCode.isEmpty)) {
      throw ArgumentError('Choose a fermentation box and 5, 6, or 7 days.');
    }
    if (saved.isWetBeans &&
        (assignment.supplierId.isEmpty ||
            assignment.supplierName.trim().isEmpty)) {
      throw ArgumentError('A supplier is required for bean deliveries.');
    }
    final legacy = await _receivingGuard(
      inventory.getStockMovement('purchase_${assignment.id}_${receipt.id}'),
    );
    if (saved.isWetBeans) {
      final active = await _receivingGuard(
        inventory.fermentationBatches
            .where('status', isEqualTo: FermentationStatus.fermenting.wireValue)
            .get(),
      );
      if (active?.docs.any(
            (doc) =>
                fermentationBoxNumber(doc.data().boxNumber) ==
                fermentationBoxNumber(boxNumber),
          ) ==
          true) {
        throw StateError('This fermentation box is in use.');
      }
    }
    if (legacy != null) {
      throw StateError('This legacy purchase was already added to stock.');
    }
    final now = Timestamp.now();
    final purchaseWeight = isBean ? saved.remainingQuantity : null;
    final variance = purchaseWeight == null ? null : quantity - purchaseWeight;
    final varianceType = variance == null
        ? null
        : PurchaseReceiving.classifyVariance(variance, wet: saved.isWetBeans);
    final newBatch = saved.isWetBeans
        ? inventory.fermentationBatches.doc(receivingId)
        : null;
    final receiptPath = receiptRef.path;
    final event = PurchaseReceiving(
      id: receivingId,
      quantity: quantity,
      recordedBy: actor.uid,
      receivedAt: now,
      note: note.trim(),
      fermentationBatchId: newBatch?.id ?? fermentationBatchId,
      beanType: saved.isWetBeans
          ? 'wet'
          : isDry
          ? 'dry'
          : null,
      supplierId: saved.isWetBeans ? assignment.supplierId : null,
      purchaseWeightG: purchaseWeight,
      varianceG: variance,
      varianceType: varianceType,
      discrepancyStatus: varianceType == null
          ? null
          : varianceType == 'match'
          ? 'none'
          : 'open',
      discrepancyNote: varianceType != null && varianceType != 'match'
          ? note.trim()
          : null,
      storageLocation: rack,
      storageBatchId: isDry ? receivingId : null,
    );
    final batch = _firestore.batch();
    if (newBatch != null) {
      batch.set(
        newBatch,
        FermentationBatch(
          id: newBatch.id,
          userId: actor.uid,
          supplier: assignment.supplierName,
          purchaseRef: saved.receiptNo,
          receiptPath: receiptPath,
          purchaseWeightG: purchaseWeight,
          varianceG: variance,
          boxNumber: boxNumber!.trim(),
          wetWeightG: quantity,
          startedAt: now,
          durationHours: durationHours!,
          endsAt: Timestamp.fromDate(
            now.toDate().add(Duration(hours: durationHours)),
          ),
          status: FermentationStatus.fermenting,
          batchCode: batchCode,
        ),
      );
    }
    if (fermentationBatchId != null) {
      if (item?.category != InventoryCategory.bean) {
        throw StateError('Only bean purchases can enter fermentation.');
      }
      final fermentation = await InventoryRepository(_firestore)
          .getFermentationBatch(fermentationBatchId);
      if (fermentation == null ||
          fermentation.status != FermentationStatus.fermenting ||
          fermentation.receiptPath != null) {
        throw StateError('Select an unlinked active fermentation batch.');
      }
      batch.update(
        InventoryRepository(_firestore).fermentationBatches
            .doc(fermentationBatchId),
        {
          'receiptPath':
              'requisitions/${header.id}/assignments/${assignment.id}/receipts/${receipt.id}',
        },
      );
    }
    if (isDry) {
      batch.set(_firestore.collection('storageBatches').doc(receivingId), {
        'batchCode': 'DR-$receivingId',
        'receiptPath': receiptPath,
        'receivingId': receivingId,
        'weightG': quantity,
        'storageLocation': rack,
        'receivedAt': now,
        'status': 'stored',
        'stockMovementId': 'purchase_${assignment.id}_$receivingId',
        'discrepancyG': variance,
        'recordedBy': actor.uid,
      });
    }
    batch.set(receivingRef, event);
    batch.update(receiptRef, {
      'receivedQuantity': FieldValue.increment(quantity),
      'lastReceivingId': receivingId,
    });
    if (fermentationBatchId == null && newBatch == null) {
      InventoryRepository(_firestore).addPurchasedStockToBatch(
        batch,
        header.id,
        assignment.id,
        saved,
        receivingId,
        quantity,
        actor.uid,
        storageBatchId: event.storageBatchId,
      );
    }
    ActivityLogService(_firestore).addToBatch(
      batch,
      userId: actor.uid,
      action: 'receive_purchase',
      entityType: 'inventoryItem',
      entityId: receipt.itemId,
      description:
          'Received $quantity of ${receipt.itemName} for ${header.requisitionNo}.',
    );
    await batch.commit();
    return newBatch?.id;
  }

  Future<void> resolveReceivingDiscrepancy({
    required DocumentReference<Map<String, dynamic>> receiving,
    required AppUser actor,
  }) async {
    final batch = _firestore.batch();
    batch.update(receiving, {
      'discrepancyStatus': 'resolved',
      'resolvedBy': actor.uid,
      'resolvedAt': FieldValue.serverTimestamp(),
    });
    ActivityLogService(_firestore).addToBatch(
      batch,
      userId: actor.uid,
      action: 'resolve_discrepancy',
      entityType: 'purchaseReceiving',
      entityId: receiving.id,
      description: 'Resolved delivery discrepancy ${receiving.id}.',
    );
    await batch.commit();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>>
  watchOpenReceivingDiscrepancies() => _firestore
      .collectionGroup('receivings')
      .where('discrepancyStatus', isEqualTo: 'open')
      .orderBy('receivedAt', descending: true)
      .snapshots();

  Future<void> closeBeanDelivery({
    required Requisition header,
    required RequisitionAssignment assignment,
    required AssignmentReceipt receipt,
    required String note,
    required AppUser actor,
  }) async {
    final item = receipt.isWetBeans
        ? null
        : await InventoryRepository(_firestore)
              .getInventoryItem(receipt.itemId);
    final isDry =
        item?.category == InventoryCategory.bean &&
        item?.variant == InventoryVariant.dried &&
        item?.unit == InventoryUnit.g;
    if ((!receipt.isWetBeans && !isDry) ||
        (header.status != RequisitionStatus.purchased &&
            header.status != RequisitionStatus.reconciled) ||
        (assignment.status != AssignmentStatus.issued &&
            assignment.status != AssignmentStatus.reconciled) ||
        receipt.isFullyReceived ||
        receipt.receivedQuantity <= 0 ||
        note.trim().isEmpty ||
        note.trim().length > 500) {
      throw ArgumentError(
        'Record an arrival and explain the shortage before closing.',
      );
    }
    final current = await receipts(
      header.id,
      assignment.id,
    ).doc(receipt.id).get();
    final saved = current.data();
    if (saved == null ||
        saved.receivedQuantity != receipt.receivedQuantity ||
        saved.isFullyReceived) {
      throw StateError('Delivery changed. Reload before closing.');
    }
    await receipts(header.id, assignment.id).doc(receipt.id).update({
      'deliveryClosed': true,
      'deliveryCloseNote': note.trim(),
      'deliveryClosedBy': actor.uid,
      'deliveryClosedAt': Timestamp.now(),
    });
  }

  CollectionReference<Scan> get scans => _firestore
      .collection('scans')
      .withConverter<Scan>(
        fromFirestore: Scan.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<Scan?> getScan(String scanId) async {
    final snapshot = await scans.doc(scanId).get();
    return snapshot.data();
  }

  Stream<Scan?> watchScan(String scanId) =>
      scans.doc(scanId).snapshots().map((snapshot) => snapshot.data());
}
