import 'package:cloud_firestore/cloud_firestore.dart';

class AssignmentReceipt {
  const AssignmentReceipt({
    required this.id,
    required this.receiptNo,
    required this.itemId,
    required this.itemName,
    required this.quantity,
    required this.unitPrice,
    this.pricingUnit,
    this.kind,
    this.quoteId,
    this.pickupInspectionId,
    this.receivedQuantity = 0,
    this.deliveryClosed = false,
    this.deliveryCloseNote,
    this.deliveryClosedBy,
    this.deliveryClosedAt,
    this.lastReceivingId,
  });

  final String id;
  final String receiptNo;
  final String itemId;
  final String itemName;
  final int quantity;
  final int unitPrice;
  final String? pricingUnit;
  final String? kind;
  final String? quoteId;

  /// Latest inspection in the linked chain used to price a dried-bean receipt.
  final String? pickupInspectionId;
  bool get isWetBeans => kind == 'wetBeans';
  final int receivedQuantity;
  final bool deliveryClosed;
  final String? deliveryCloseNote;
  final String? deliveryClosedBy;
  final Timestamp? deliveryClosedAt;
  final String? lastReceivingId;

  int get remainingQuantity => (quantity - receivedQuantity).clamp(0, quantity);
  bool get isFullyReceived => deliveryClosed || remainingQuantity == 0;
  String get arrivalStatus => deliveryClosed && remainingQuantity > 0
      ? 'Arrival closed short'
      : remainingQuantity == 0
      ? 'Arrival complete'
      : receivedQuantity > 0
      ? 'Partially arrived'
      : 'Awaiting arrival';

  AssignmentReceipt withReceivedQuantity(int value) => AssignmentReceipt(
    id: id,
    receiptNo: receiptNo,
    itemId: itemId,
    itemName: itemName,
    quantity: quantity,
    unitPrice: unitPrice,
    pricingUnit: pricingUnit,
    kind: kind,
    quoteId: quoteId,
    pickupInspectionId: pickupInspectionId,
    receivedQuantity: value,
    deliveryClosed: deliveryClosed,
    deliveryCloseNote: deliveryCloseNote,
    deliveryClosedBy: deliveryClosedBy,
    deliveryClosedAt: deliveryClosedAt,
    lastReceivingId: lastReceivingId,
  );

  factory AssignmentReceipt.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> snapshot, [
    SnapshotOptions? options,
  ]) {
    final data = snapshot.data()!;
    return AssignmentReceipt(
      id: snapshot.id,
      receiptNo: data['receiptNo'] as String,
      itemId: data['itemId'] as String,
      itemName: data['itemName'] as String,
      quantity: data['quantity'] as int,
      unitPrice: data['unitPrice'] as int,
      pricingUnit: data['pricingUnit'] as String?,
      kind: data['kind'] as String?,
      quoteId: data['quoteId'] as String?,
      pickupInspectionId: data['pickupInspectionId'] as String?,
      receivedQuantity: data['receivedQuantity'] as int? ?? 0,
      deliveryClosed: data['deliveryClosed'] as bool? ?? false,
      deliveryCloseNote: data['deliveryCloseNote'] as String?,
      deliveryClosedBy: data['deliveryClosedBy'] as String?,
      deliveryClosedAt: data['deliveryClosedAt'] as Timestamp?,
      lastReceivingId: data['lastReceivingId'] as String?,
    );
  }

  Map<String, dynamic> toFirestore() => {
    'receiptNo': receiptNo,
    'itemId': itemId,
    'itemName': itemName,
    'quantity': quantity,
    'unitPrice': unitPrice,
    if (pricingUnit != null) 'pricingUnit': pricingUnit,
    if (kind != null) 'kind': kind,
    if (quoteId != null) 'quoteId': quoteId,
    if (pickupInspectionId != null) 'pickupInspectionId': pickupInspectionId,
    if (receivedQuantity != 0) 'receivedQuantity': receivedQuantity,
    if (deliveryClosed) 'deliveryClosed': true,
    if (deliveryCloseNote != null) 'deliveryCloseNote': deliveryCloseNote,
    if (deliveryClosedBy != null) 'deliveryClosedBy': deliveryClosedBy,
    if (deliveryClosedAt != null) 'deliveryClosedAt': deliveryClosedAt,
    if (lastReceivingId != null) 'lastReceivingId': lastReceivingId,
  };
}
