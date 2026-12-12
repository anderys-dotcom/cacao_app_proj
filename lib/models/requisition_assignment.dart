import 'package:cloud_firestore/cloud_firestore.dart';

import 'firestore_enums.dart';

class RequisitionAssignment {
  const RequisitionAssignment({
    required this.id,
    required this.consolidatorId,
    required this.consolidatorName,
    required this.supplierId,
    required this.supplierName,
    required this.assignedAt,
    required this.status,
    this.receiptIds,
    this.reconciledReceiptIds,
    this.amountIssued,
    this.issuedByName,
    this.issuedRecordedBy,
    this.acknowledgmentReceiptNo,
    this.issuedAt,
    this.amountReturned,
    this.reconciledByName,
    this.reconciledRecordedBy,
    this.reconciledAt,
    this.receiptTotalCentavos,
    this.cashDifferenceCentavos,
    this.cashOverrideBy,
    this.cashOverrideReason,
    this.dryLineId,
    this.dryItemId,
    this.agreedQuoteId,
    this.agreedPricePerKg,
    this.agreedQuantityG,
    this.latestPickupInspectionId,
    this.dryPaymentInspectionId,
    this.wetPickupInspectionId,
  });

  final String id;
  final String consolidatorId;
  final String consolidatorName;
  final String supplierId;
  final String supplierName;
  final Timestamp assignedAt;
  final AssignmentStatus status;
  final List<String>? receiptIds;
  final List<String>? reconciledReceiptIds;
  final int? amountIssued;
  final String? issuedByName;
  final String? issuedRecordedBy;
  final String? acknowledgmentReceiptNo;
  final Timestamp? issuedAt;
  final int? amountReturned;
  final String? reconciledByName;
  final String? reconciledRecordedBy;
  final Timestamp? reconciledAt;
  final int? receiptTotalCentavos;
  final int? cashDifferenceCentavos;
  final String? cashOverrideBy;
  final String? cashOverrideReason;
  final String? dryLineId;
  final String? dryItemId;
  final String? agreedQuoteId;
  final int? agreedPricePerKg;
  final int? agreedQuantityG;
  final String? latestPickupInspectionId;
  final String? dryPaymentInspectionId;
  final String? wetPickupInspectionId;

  bool get isDryPurchase => dryItemId != null;
  bool get closedWithoutDryPurchase =>
      isDryPurchase &&
      dryPaymentInspectionId != null &&
      receiptIds?.isEmpty == true &&
      receiptTotalCentavos == 0;
  bool get canRecordPickupInspection =>
      isDryPurchase &&
      agreedQuoteId != null &&
      dryPaymentInspectionId == null &&
      status != AssignmentStatus.reconciled;

  factory RequisitionAssignment.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot, [
    SnapshotOptions? options,
  ]) {
    final data = snapshot.data()!;
    return RequisitionAssignment(
      id: snapshot.id,
      consolidatorId: data['consolidatorId'] as String,
      consolidatorName: data['consolidatorName'] as String,
      supplierId: data['supplierId'] as String? ?? '',
      supplierName: data['supplierName'] as String? ?? '',
      assignedAt: data['assignedAt'] as Timestamp,
      status: AssignmentStatus.values.byWireValue(data['status'] as String),
      receiptIds: (data['receiptIds'] as List?)?.cast<String>(),
      reconciledReceiptIds: (data['reconciledReceiptIds'] as List?)
          ?.cast<String>(),
      amountIssued: data['amountIssued'] as int?,
      issuedByName: data['issuedByName'] as String?,
      issuedRecordedBy: data['issuedRecordedBy'] as String?,
      acknowledgmentReceiptNo: data['acknowledgmentReceiptNo'] as String?,
      issuedAt: data['issuedAt'] as Timestamp?,
      amountReturned: data['amountReturned'] as int?,
      reconciledByName: data['reconciledByName'] as String?,
      reconciledRecordedBy: data['reconciledRecordedBy'] as String?,
      reconciledAt: data['reconciledAt'] as Timestamp?,
      receiptTotalCentavos: data['receiptTotalCentavos'] as int?,
      cashDifferenceCentavos: data['cashDifferenceCentavos'] as int?,
      cashOverrideBy: data['cashOverrideBy'] as String?,
      cashOverrideReason: data['cashOverrideReason'] as String?,
      dryLineId: data['dryLineId'] as String?,
      dryItemId: data['dryItemId'] as String?,
      agreedQuoteId: data['agreedQuoteId'] as String?,
      agreedPricePerKg: data['agreedPricePerKg'] as int?,
      agreedQuantityG: data['agreedQuantityG'] as int?,
      latestPickupInspectionId: data['latestPickupInspectionId'] as String?,
      dryPaymentInspectionId: data['dryPaymentInspectionId'] as String?,
      wetPickupInspectionId: data['wetPickupInspectionId'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'consolidatorId': consolidatorId,
    'consolidatorName': consolidatorName,
    if (supplierId.isNotEmpty) 'supplierId': supplierId,
    if (supplierName.isNotEmpty) 'supplierName': supplierName,
    'assignedAt': assignedAt,
    'status': status.wireValue,
    if (receiptIds != null) 'receiptIds': receiptIds,
    if (reconciledReceiptIds != null)
      'reconciledReceiptIds': reconciledReceiptIds,
    'amountIssued': amountIssued,
    'issuedByName': issuedByName,
    'issuedRecordedBy': issuedRecordedBy,
    'acknowledgmentReceiptNo': acknowledgmentReceiptNo,
    'issuedAt': issuedAt,
    'amountReturned': amountReturned,
    'reconciledByName': reconciledByName,
    'reconciledRecordedBy': reconciledRecordedBy,
    'reconciledAt': reconciledAt,
    if (receiptTotalCentavos != null)
      'receiptTotalCentavos': receiptTotalCentavos,
    if (cashDifferenceCentavos != null)
      'cashDifferenceCentavos': cashDifferenceCentavos,
    if (cashOverrideBy != null) 'cashOverrideBy': cashOverrideBy,
    if (cashOverrideReason != null) 'cashOverrideReason': cashOverrideReason,
    if (dryLineId != null) 'dryLineId': dryLineId,
    if (dryItemId != null) 'dryItemId': dryItemId,
    if (agreedQuoteId != null) 'agreedQuoteId': agreedQuoteId,
    if (agreedPricePerKg != null) 'agreedPricePerKg': agreedPricePerKg,
    if (agreedQuantityG != null) 'agreedQuantityG': agreedQuantityG,
    if (latestPickupInspectionId != null)
      'latestPickupInspectionId': latestPickupInspectionId,
    if (dryPaymentInspectionId != null)
      'dryPaymentInspectionId': dryPaymentInspectionId,
    if (wetPickupInspectionId != null)
      'wetPickupInspectionId': wetPickupInspectionId,
  };
}
