import 'package:cacao_app_prototype/features/inventory/product_match.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:flutter_test/flutter_test.dart';

InventoryItem item(
  String id,
  InventoryCategory category,
  InventoryVariant variant, {
  int? size,
  InventoryVariant? product,
}) => InventoryItem(
  id: id,
  name: id,
  category: category,
  variant: variant,
  sizeG: size,
  productVariant: product,
  unit: InventoryUnit.pcs,
  quantityOnHand: 100,
  reorderLevel: 10,
);

void main() {
  final product = item(
    'product',
    InventoryCategory.tablea,
    InventoryVariant.fermentedTablea,
    size: 75,
  );
  final pouch = item(
    'pouch',
    InventoryCategory.packaging,
    InventoryVariant.pouch,
    size: 75,
  );
  final sticker = item(
    'sticker',
    InventoryCategory.packaging,
    InventoryVariant.sticker,
    size: 75,
    product: InventoryVariant.fermentedTablea,
  );

  String? check({
    InventoryItem? tablea,
    InventoryItem? pouches,
    InventoryItem? stickers,
    int pieces = 10,
    int wraps = 10,
    int labels = 10,
  }) => productionMismatch(
    tablea: tablea ?? product,
    pouches: pouches ?? pouch,
    stickers: stickers ?? sticker,
    tableaCount: pieces,
    pouchCount: wraps,
    stickerCount: labels,
  );

  test('matched sized materials use one pouch and sticker per piece', () {
    expect(check(), isNull);
    expect(check(wraps: 9), contains('one pouch'));
    expect(check(labels: 11), contains('one pouch'));
  });

  test('rejects wrong size and product sticker', () {
    expect(
      check(
        pouches: item(
          'other',
          InventoryCategory.packaging,
          InventoryVariant.pouch,
          size: 120,
        ),
      ),
      contains('size'),
    );
    expect(
      check(
        stickers: item(
          'other',
          InventoryCategory.packaging,
          InventoryVariant.sticker,
          size: 75,
          product: InventoryVariant.regularTablea,
        ),
      ),
      contains('sticker'),
    );
  });

  test('legacy unsized catalog remains usable', () {
    expect(
      check(
        tablea: item(
          'old-product',
          InventoryCategory.tablea,
          InventoryVariant.regularTablea,
        ),
        pouches: item(
          'old-pouch',
          InventoryCategory.packaging,
          InventoryVariant.pouch,
        ),
        stickers: item(
          'old-sticker',
          InventoryCategory.packaging,
          InventoryVariant.sticker,
        ),
      ),
      isNull,
    );
  });
}
