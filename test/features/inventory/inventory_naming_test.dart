import 'package:cacao_app_prototype/features/inventory/presentation/inventory_screen.dart';
import 'package:cacao_app_prototype/features/inventory/wet_locations.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/stock_movement.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('legacy fermentation codes stay out of officer-facing labels', () {
    final movement = StockMovement(
      id: 'movement-1',
      itemId: 'beans',
      itemName: 'Beans',
      userId: 'officer',
      type: StockMovementType.stockIn,
      quantity: 5000,
      reason: 'Fermentation batch EX-box2',
      fermentationBatchId: 'box2',
      batchCode: 'EX-box2',
      createdAt: Timestamp.fromDate(DateTime.utc(2026, 12, 11)),
    );
    expect(
      inventoryMovementLabel(movement, null),
      'Fermentation stock movement',
    );
    expect(fermentationBoxLabel('EX-box2'), 'Fermentation Box 2');
  });
}
