import 'package:cacao_app_prototype/core/weights.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_values.dart';
import 'package:cacao_app_prototype/models/assignment_receipt.dart';
import 'package:cacao_app_prototype/models/requisition_item.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'kilograms convert to grams and price per kg rounds once to centavos',
    () {
      expect(parseKgToGrams('1.25'), 1250);
      const item = RequisitionItem(
        id: 'line',
        itemId: wetBeansItemId,
        itemName: wetBeansName,
        quantityRequested: 1250,
        estimatedUnitPrice: 10005,
        pricingUnit: 'kg',
        kind: 'wetBeans',
      );
      expect(lineAmount(item), BigInt.from(12506));
      expect(
        quantityLabel(item.quantityRequested, item.pricingUnit),
        '1.25 kg',
      );
      expect(pricedAmount(1, 500, 'kg'), BigInt.one);
      expect(item.toFirestore()['pricingUnit'], 'kg');
    },
  );

  test(
    'receipt totals use purchased weight, even when delivery exceeds it',
    () {
      const receipt = AssignmentReceipt(
        id: 'r',
        receiptNo: 'OR-1',
        itemId: wetBeansItemId,
        itemName: wetBeansName,
        quantity: 5000,
        unitPrice: 12000,
        pricingUnit: 'kg',
        kind: 'wetBeans',
        receivedQuantity: 5500,
      );
      expect(receiptAmount(receipt), BigInt.from(60000));
      expect(receipt.remainingQuantity, 0);
      expect(receipt.isFullyReceived, isTrue);
      expect(cashDifference(70000, [receipt], 10000), BigInt.zero);
    },
  );

  test('legacy gram price preserves the original amount', () {
    const old = RequisitionItem(
      id: 'old',
      itemId: 'beans',
      itemName: 'Beans',
      quantityRequested: 1250,
      estimatedUnitPrice: 10,
    );
    expect(lineAmount(old), BigInt.from(12500));
  });
}
