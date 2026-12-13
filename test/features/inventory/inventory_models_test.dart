import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/models/fermentation_batch.dart';
import 'package:cacao_app_prototype/models/stock_movement.dart';
import 'package:cacao_app_prototype/models/stock_count.dart';
import 'package:cacao_app_prototype/models/production_run.dart';
import 'package:cacao_app_prototype/models/drying_run.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';

// The converter only needs the document key and data map.
// ignore: subtype_of_sealed_class
class LocalSnapshot extends Fake
    implements DocumentSnapshot<Map<String, dynamic>> {
  LocalSnapshot(this.id, this.fields);
  @override
  final String id;
  final Map<String, dynamic> fields;
  @override
  Map<String, dynamic> data() => fields;
}

void main() {
  final now = Timestamp.fromDate(DateTime(2026, 12, 10));
  test('legacy fermentation batch has a readable fallback and ready state', () {
    final batch = FermentationBatch.fromFirestore(
      LocalSnapshot('batch1234', {
        'userId': 'staff',
        'wetWeightG': 5000,
        'startedAt': now,
        'durationHours': 1,
        'endsAt': now,
        'status': 'fermenting',
      }),
    );
    expect(batch.displayCode, contains('1234'));
    expect(batch.stageAt(DateTime(2026, 12, 11)), 'Ready');
    expect(batch.isDemo, false);
  });

  test('movement round trips the traceability fields', () {
    final model = StockMovement(
      id: 'move',
      itemId: 'beans',
      itemName: 'Beans',
      userId: 'staff',
      type: StockMovementType.stockIn,
      quantity: 4000,
      reason: 'Fermentation batch batch1234',
      createdAt: now,
      batchCode: 'FB-261210-A1',
      fermentationBatchId: 'batch1234',
      isDemo: true,
    );
    final read = StockMovement.fromFirestore(
      LocalSnapshot('move', model.toFirestore()),
    );
    expect(read.batchCode, 'FB-261210-A1');
    expect(read.fermentationBatchId, 'batch1234');
    expect(read.isDemo, true);
  });

  test(
    'approved workflow models round trip and calculate weight differences',
    () {
      final count = StockCount(
        id: 'count',
        itemId: 'beans',
        userId: 'staff',
        countedAt: now,
        systemQuantity: 5000,
        countedQuantity: 4500,
        isDemo: true,
      );
      final countRead = StockCount.fromFirestore(
        LocalSnapshot('count', count.toFirestore()),
      );
      expect(countRead.difference, -500);
      expect(countRead.isDemo, true);
      expect(countRead.investigationNote, isNull);
      final investigated = StockCount(
        id: 'count-with-note',
        itemId: 'dried',
        userId: 'staff',
        countedAt: now,
        systemQuantity: 1000,
        countedQuantity: 900,
        investigationNote: '100 g spilled during transfer.',
      );
      expect(
        StockCount.fromFirestore(
          LocalSnapshot('count-with-note', investigated.toFirestore()),
        ).investigationNote,
        '100 g spilled during transfer.',
      );

      final production = ProductionRun(
        id: 'run',
        userId: 'staff',
        createdAt: now,
        driedBeanItemId: 'dried',
        driedBeanWeightG: 8000,
        pouchItemId: 'pouch',
        pouchCount: 20,
        stickerItemId: 'sticker',
        stickerCount: 20,
        tableaItemId: 'tablea',
        tableaCount: 20,
        movementIds: ['a', 'b'],
      );
      expect(
        ProductionRun.fromFirestore(
          LocalSnapshot('run', production.toFirestore()),
        ).movementIds,
        ['a', 'b'],
      );
      final startedRun = ProductionRun(
        id: 'FT-2026-12-11-01',
        userId: 'staff',
        createdAt: now,
        driedBeanItemId: 'ft',
        driedBeanWeightG: 3000,
        pouchItemId: '',
        pouchCount: 0,
        stickerItemId: '',
        stickerCount: 0,
        tableaItemId: '',
        tableaCount: 0,
        movementIds: const ['beans'],
        status: 'in_progress',
        batchCode: 'FT-2026-12-11-01',
        beanVariant: 'fermented',
        sourceLots: [
          SourceLot(
            id: 'lot1',
            receivedAt: now,
            supplier: 'Juan',
            quantityG: 3000,
          ),
        ],
      );
      final restoredRun = ProductionRun.fromFirestore(
        LocalSnapshot(startedRun.id, startedRun.toFirestore()),
      );
      expect(restoredRun.status, 'in_progress');
      expect(restoredRun.sourceLots.single.supplier, 'Juan');
      expect(restoredRun.batchCode, 'FT-2026-12-11-01');

      final drying = DryingRun(
        id: 'dry',
        userId: 'staff',
        status: DryingStatus.done,
        startedAt: now,
        fermentedItemId: 'fermented',
        inputWeightG: 5000,
        completedAt: now,
        driedItemId: 'dried',
        outputWeightG: 4000,
        movementIds: ['out', 'in'],
      );
      final dryingRead = DryingRun.fromFirestore(
        LocalSnapshot('dry', drying.toFirestore()),
      );
      expect(dryingRead.weightLossG, 1000);
      expect(dryingRead.status, DryingStatus.done);
    },
  );
}
