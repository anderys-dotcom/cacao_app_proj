import 'package:cacao_app_prototype/features/inventory/inventory_detail_data.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/stock_movement.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

StockMovement movement(
  String id,
  DateTime at,
  StockMovementType type,
  int quantity, {
  String? stockCountId,
}) => StockMovement(
  id: id,
  itemId: 'beans',
  itemName: 'Beans',
  userId: 'officer',
  type: type,
  quantity: quantity,
  reason: 'Stock movement',
  stockCountId: stockCountId,
  createdAt: Timestamp.fromDate(at),
);

void main() {
  test('30-day balances use Manila dates and reverse from live stock', () {
    final trend = buildStockTrend(
      currentQuantity: 4200,
      now: DateTime.utc(2026, 12, 11, 2),
      movements: [
        movement(
          'in',
          DateTime.utc(2026, 12, 10, 17),
          StockMovementType.stockIn,
          2000,
        ),
        movement(
          'out',
          DateTime.utc(2026, 12, 11, 1),
          StockMovementType.stockOut,
          800,
        ),
      ],
    );
    expect(trend.days, hasLength(30));
    expect(trend.days.last.day, DateTime.utc(2026, 12, 11));
    expect(trend.days.last.quantity, 4200);
    expect(trend.days[28].quantity, 3000);
    expect(trend.usedThisWeek, 800);
  });

  test('count correction is excluded from weekly usage', () {
    final trend = buildStockTrend(
      currentQuantity: 900,
      now: DateTime.utc(2026, 12, 11),
      movements: [
        movement(
          'count',
          DateTime.utc(2026, 12, 10),
          StockMovementType.stockOut,
          100,
          stockCountId: 'count1',
        ),
      ],
    );
    expect(trend.usedThisWeek, 0);
    expect(trend.days.last.quantity, 900);
  });
}
