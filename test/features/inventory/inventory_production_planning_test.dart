import 'package:cacao_app_prototype/features/inventory/production_planning.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/stock_movement.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  StockMovement movement(
    String id,
    int day,
    int quantity,
    StockMovementType type,
  ) => StockMovement(
    id: id,
    itemId: 'beans',
    itemName: 'Beans',
    userId: 'staff',
    type: type,
    quantity: quantity,
    reason: 'Test',
    createdAt: Timestamp.fromDate(DateTime.utc(2026, 12, day)),
  );

  test('FIFO takes oldest remaining beans and preserves supplier labels', () {
    final lots = allocateFifoLots(
      itemId: 'beans',
      currentQuantityG: 6500,
      takeG: 4000,
      suppliers: const {'first': 'Juan', 'second': 'Maria'},
      movements: [
        movement('second', 3, 5000, StockMovementType.stockIn),
        movement('used', 4, 1000, StockMovementType.stockOut),
        movement('first', 1, 2500, StockMovementType.stockIn),
      ],
    );
    expect(lots.map((lot) => lot.quantityG), [1500, 2500]);
    expect(lots.map((lot) => lot.supplier), ['Juan', 'Maria']);
  });

  test('opening balance is an explicit earlier lot', () {
    final lots = allocateFifoLots(
      itemId: 'beans',
      currentQuantityG: 5000,
      takeG: 3000,
      movements: [],
    );
    expect(lots.single.id, 'opening_beans');
    expect(lots.single.quantityG, 3000);
  });

  test('finish preview blocks weight mismatch and packaging shortage', () {
    InventoryItem item(
      String id,
      InventoryCategory category,
      InventoryVariant variant,
      int quantity, {
      InventoryVariant? product,
    }) => InventoryItem(
      id: id,
      name: id,
      category: category,
      variant: variant,
      productVariant: product,
      sizeG: 120,
      unit: InventoryUnit.pcs,
      quantityOnHand: quantity,
      reorderLevel: 2,
    );
    final items = [
      item(
        'tablea',
        InventoryCategory.tablea,
        InventoryVariant.regularTablea,
        0,
      ),
      item('pouch', InventoryCategory.packaging, InventoryVariant.pouch, 2),
      item(
        'sticker',
        InventoryCategory.packaging,
        InventoryVariant.sticker,
        10,
        product: InventoryVariant.regularTablea,
      ),
    ];
    final plan = planProductionFinish(
      beanVariant: 'dried',
      items: items,
      count120: 3,
      count75: 0,
    );
    expect(plan.shortage, isTrue);
    expect(plan.canFinish(1000), isFalse);
    final enough = planProductionFinish(
      beanVariant: 'dried',
      items: items,
      count120: 2,
      count75: 0,
    );
    expect(enough.canFinish(200), isFalse);
    expect(enough.canFinish(300), isTrue);
  });
}
