import 'package:cacao_app_prototype/models/assignment_receipt.dart';
import 'package:cacao_app_prototype/models/purchase_receiving.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('wet and dry variance preserve their distinct one-gram behavior', () {
    expect(PurchaseReceiving.classifyVariance(-1, wet: true), 'shortage');
    expect(PurchaseReceiving.classifyVariance(0, wet: false), 'match');
    expect(PurchaseReceiving.classifyVariance(1, wet: true), 'match');
    expect(PurchaseReceiving.classifyVariance(1, wet: false), 'excess');
    expect(PurchaseReceiving.classifyVariance(2, wet: true), 'excess');
  });

  test('partial receiving leaves the correct quantity outstanding', () {
    const receipt = AssignmentReceipt(
      id: 'r1',
      receiptNo: 'OR-123',
      itemId: 'beans',
      itemName: 'Cacao beans',
      quantity: 5000,
      unitPrice: 10,
      receivedQuantity: 3000,
      lastReceivingId: 'delivery-1',
    );
    expect(receipt.remainingQuantity, 2000);
    expect(receipt.isFullyReceived, isFalse);
    expect(receipt.toFirestore()['receivedQuantity'], 3000);
    expect(receipt.toFirestore()['lastReceivingId'], 'delivery-1');
  });
}
