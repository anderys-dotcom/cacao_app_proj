import 'package:cacao_app_prototype/features/inventory/presentation/inventory_workflows_screen.dart';
import 'package:cacao_app_prototype/models/stock_count.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

StockCount count(String id, String item, DateTime date) => StockCount(
  id: id,
  itemId: item,
  userId: 'staff',
  countedAt: Timestamp.fromDate(date),
  systemQuantity: 100,
  countedQuantity: 100,
);

void main() {
  test('month checklist counts each item once and excludes another month', () {
    final counts = [
      count('a', 'beans', DateTime(2026, 12, 1)),
      count('b', 'beans', DateTime(2026, 12, 9)),
      count('c', 'pouches', DateTime(2026, 12, 10)),
      count('d', 'stickers', DateTime(2026, 11, 30)),
    ];
    expect(countedItemsForMonth(counts, DateTime(2026, 12)), {
      'beans',
      'pouches',
    });
  });
}
