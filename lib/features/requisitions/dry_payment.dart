import 'dart:math' as math;

import '../../models/inspection.dart';
import '../../models/pickup_inspection.dart';
import '../../models/requisition_assignment.dart';
import 'requisition_values.dart';

class DryPayment {
  const DryPayment._(
    this.inspections,
    this.acceptedWeightG,
    this.payableWeightG,
    this.unitPrice,
    this.replacementPending,
  );

  /// Original pickup first, latest replacement last.
  final List<Inspection> inspections;
  final int acceptedWeightG;
  final int payableWeightG;
  final int unitPrice;
  final bool replacementPending;

  String get inspectionId => inspections.last.id;
  BigInt get amount => pricedAmount(payableWeightG, unitPrice, 'kg');

  static DryPayment? fromHistory(
    String requisitionId,
    RequisitionAssignment assignment,
    Iterable<Inspection> history,
  ) {
    final tip = assignment.latestPickupInspectionId;
    final quoteWeight = assignment.agreedQuantityG;
    final price = assignment.agreedPricePerKg;
    final quoteId = assignment.agreedQuoteId;
    if (!assignment.isDryPurchase ||
        tip == null ||
        quoteId == null ||
        quoteWeight == null ||
        quoteWeight <= 0 ||
        price == null ||
        price <= 0) {
      return null;
    }
    final byId = {for (final inspection in history) inspection.id: inspection};
    final newestFirst = <Inspection>[];
    var accepted = 0;
    String? nextId = tip;
    while (nextId != null) {
      // Removing each ID also detects a repeated link.
      final inspection = byId.remove(nextId);
      final pickup = inspection?.pickup;
      if (inspection == null ||
          pickup == null ||
          pickup.requisitionId != requisitionId ||
          pickup.assignmentId != assignment.id ||
          pickup.quoteId != quoteId ||
          (assignment.supplierId.isNotEmpty && inspection.supplierId != assignment.supplierId)) {
        return null;
      }
      accepted += eligibleDryWeight(pickup.result);
      newestFirst.add(inspection);
      nextId = pickup.previousInspectionId;
    }
    final original = newestFirst.last;
    if (original.pickup!.reinspectionOf != null) return null;
    for (var index = 0; index < newestFirst.length - 1; index++) {
      final child = newestFirst[index];
      final previous = newestFirst[index + 1];
      if (child.pickup!.reinspectionOf != original.id ||
          !previous.pickup!.result.replacementRequired ||
          child.totalWeightG > previous.pickup!.result.rejectedWeightG) {
        return null;
      }
    }
    return DryPayment._(
      List.unmodifiable(newestFirst.reversed),
      accepted,
      math.min(accepted, quoteWeight),
      price,
      newestFirst.first.pickup!.result.replacementRequired,
    );
  }
}

int eligibleDryWeight(PickupInspectionResult result) =>
    switch (result.outcome) {
      PickupOutcome.accepted ||
      PickupOutcome.partiallyAccepted => result.acceptedWeightG,
      PickupOutcome.rejected => 0,
    };
