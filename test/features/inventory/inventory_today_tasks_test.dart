import 'package:cacao_app_prototype/features/inventory/today_tasks.dart';
import 'package:cacao_app_prototype/models/drying_run.dart';
import 'package:cacao_app_prototype/models/fermentation_batch.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/stock_count.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const beans = InventoryItem(
    id: 'ft',
    name: 'Fermented beans',
    category: InventoryCategory.bean,
    variant: InventoryVariant.fermented,
    unit: InventoryUnit.g,
    quantityOnHand: 3200,
    reorderLevel: 1000,
  );

  StockCount count(DateTime at) => StockCount(
    id: 'count',
    itemId: 'ft',
    userId: 'officer',
    countedAt: Timestamp.fromDate(at),
    systemQuantity: 3200,
    countedQuantity: 3200,
  );

  test('Manila Monday produces reorder and ready-bean tasks', () {
    final tasks = deriveTodayTasks(
      now: DateTime.utc(2026, 12, 14, 2),
      items: const [beans],
      batches: const [],
      drying: const [],
      counts: [count(DateTime.utc(2026, 11, 30, 5))],
    );
    expect(tasks.map((t) => t.kind), contains(TodayTaskKind.reorder));
    expect(tasks.map((t) => t.kind), contains(TodayTaskKind.readyFermented));
    expect(tasks.map((t) => t.kind), isNot(contains(TodayTaskKind.count)));
    expect(manilaDayKey(DateTime.utc(2026, 12, 13, 17)), '2026-12-14');
  });

  test('last day and overdue month count appear until all items counted', () {
    final monthEnd = DateTime.utc(2026, 12, 31, 2);
    final prior = count(DateTime.utc(2026, 11, 30, 5));
    List<TodayTask> tasks(DateTime now, List<StockCount> counts) =>
        deriveTodayTasks(
          now: now,
          items: const [beans],
          batches: const [],
          drying: const [],
          counts: counts,
        );
    expect(
      tasks(monthEnd, [prior]).map((t) => t.kind),
      contains(TodayTaskKind.count),
    );
    expect(
      tasks(monthEnd, [
        prior,
        count(DateTime.utc(2026, 12, 30, 4)),
      ]).map((t) => t.kind),
      isNot(contains(TodayTaskKind.count)),
    );
    expect(
      tasks(DateTime.utc(2027, 1, 2, 2), [prior]).map((t) => t.label),
      contains('Finish the overdue monthly count'),
    );
    expect(
      tasks(DateTime.utc(2027, 1, 2, 2), [
        prior,
        count(DateTime.utc(2027, 1, 2, 1)),
      ]).map((t) => t.kind),
      isNot(contains(TodayTaskKind.count)),
    );
  });

  test('only active moves due on Manila day appear', () {
    final now = DateTime.utc(2026, 12, 11, 2);
    final batch = FermentationBatch(
      id: 'box1',
      userId: 'officer',
      wetWeightG: 6400,
      startedAt: Timestamp.fromDate(now.subtract(const Duration(days: 7))),
      durationHours: 168,
      endsAt: Timestamp.fromDate(now),
      status: FermentationStatus.fermenting,
      boxNumber: '1',
    );
    final run = DryingRun(
      id: 'rack1',
      userId: 'officer',
      status: DryingStatus.drying,
      startedAt: Timestamp.fromDate(now.subtract(const Duration(days: 7))),
      fermentedItemId: 'ft',
      inputWeightG: 5900,
    );
    final tasks = deriveTodayTasks(
      now: now,
      items: const [],
      batches: [batch],
      drying: [run],
      counts: const [],
    );
    expect(
      tasks.map((t) => t.kind),
      containsAll([TodayTaskKind.fermentation, TodayTaskKind.drying]),
    );
    expect(tasks.first.label, 'Move Fermentation Box 1 to sun drying');
    expect(
      deriveTodayTasks(
        now: now.add(const Duration(days: 1)),
        items: const [],
        batches: [batch],
        drying: [run],
        counts: const [],
      ),
      isEmpty,
    );
  });
}
