import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/fermentation_batch.dart';
import '../models/inventory_item.dart';
import '../models/stock_movement.dart';
import '../models/stock_count.dart';
import '../models/production_run.dart';
import '../models/requisition.dart';
import '../models/drying_run.dart';
import '../models/assignment_receipt.dart';
import '../models/firestore_enums.dart';
import 'activity_log_service.dart';
import 'alerts_repository.dart';
import '../features/inventory/product_match.dart';
import '../features/inventory/wet_locations.dart';
import '../features/inventory/production_planning.dart';
import '../features/inventory/today_tasks.dart';

class InventoryRepository {
  const InventoryRepository(this._firestore);

  final FirebaseFirestore _firestore;

  void addPurchasedStockToBatch(
    WriteBatch batch,
    String requisitionId,
    String assignmentId,
    AssignmentReceipt receipt,
    String receivingId,
    int quantity,
    String userId, {
    String? storageBatchId,
  }) {
    final now = Timestamp.now();
    if (quantity <= 0) throw ArgumentError('Quantity must be positive.');
    final receiptPath =
        'requisitions/$requisitionId/assignments/$assignmentId/receipts/${receipt.id}';
    final movement = stockMovements.doc(
      'purchase_${assignmentId}_$receivingId',
    );
    batch.set(
      movement,
      StockMovement(
        id: movement.id,
        itemId: receipt.itemId,
        itemName: receipt.itemName,
        userId: userId,
        type: StockMovementType.stockIn,
        quantity: quantity,
        reason: 'Received purchase receipt ${receipt.receiptNo}',
        receiptPath: receiptPath,
        receivingId: receivingId,
        storageBatchId: storageBatchId,
        createdAt: now,
      ),
    );
    batch.update(inventoryItems.doc(receipt.itemId), {
      'quantityOnHand': FieldValue.increment(quantity),
      'lastMovementId': movement.id,
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> watchDryStorage() => _firestore
      .collection('storageBatches')
      .orderBy('receivedAt', descending: true)
      .limit(100)
      .snapshots();

  Stream<List<InventoryItem>> watchCatalog() => inventoryItems
      .orderBy('name')
      .limit(50)
      .snapshots()
      .asyncMap((snapshot) async {
        final items = snapshot.docs.map((doc) => doc.data()).toList();
        if (snapshot.docs.length < 50) return items;
        var cursor = snapshot.docs.last;
        while (true) {
          final page = await inventoryItems
              .orderBy('name')
              .startAfterDocument(cursor)
              .limit(50)
              .get();
          items.addAll(page.docs.map((doc) => doc.data()));
          if (page.docs.length < 50) return items;
          cursor = page.docs.last;
        }
      });

  Stream<InventoryItem?> watchItem(String id) =>
      inventoryItems.doc(id).snapshots().map((snapshot) => snapshot.data());

  Stream<({InventoryItem? item, bool pending})> watchItemState(String id) =>
      inventoryItems
          .doc(id)
          .snapshots(includeMetadataChanges: true)
          .map(
            (snapshot) => (
              item: snapshot.data(),
              pending: snapshot.metadata.hasPendingWrites,
            ),
          );

  Stream<List<StockMovement>> watchItemMovements(String id) => stockMovements
      .where('itemId', isEqualTo: id)
      .orderBy('createdAt', descending: true)
      .limit(5)
      .snapshots()
      .map((snapshot) {
        final entries = snapshot.docs.map((doc) => doc.data()).toList();
        entries.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return entries;
      });

  Future<List<StockMovement>> loadItemMovements(
    String itemId, {
    StockMovementType? type,
    StockMovement? after,
  }) async {
    Query<StockMovement> query = stockMovements.where(
      'itemId',
      isEqualTo: itemId,
    );
    if (type != null) query = query.where('type', isEqualTo: type.wireValue);
    query = query
        .orderBy('createdAt', descending: true)
        .orderBy(FieldPath.documentId, descending: true)
        .limit(20);
    if (after != null) query = query.startAfter([after.createdAt, after.id]);
    final page = await query.get();
    return page.docs.map((doc) => doc.data()).toList();
  }

  Future<List<StockMovement>> loadAllItemMovements(String itemId) async {
    final snapshot = await stockMovements
        .where('itemId', isEqualTo: itemId)
        .get();
    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  Stream<List<FermentationBatch>> watchAllBatches() => fermentationBatches
      .orderBy('startedAt', descending: true)
      .limit(50)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Stream<List<FermentationBatch>> watchActiveBatches({int limit = 50}) =>
      fermentationBatches
          .where('status', isEqualTo: FermentationStatus.fermenting.wireValue)
          .limit(limit)
          .snapshots()
          .asyncMap((snapshot) async {
            final batches = snapshot.docs.map((doc) => doc.data()).toList();
            if (snapshot.docs.length < limit) {
              batches.sort((a, b) => a.endsAt.compareTo(b.endsAt));
              return batches;
            }
            var cursor = snapshot.docs.last;
            while (true) {
              final page = await fermentationBatches
                  .where(
                    'status',
                    isEqualTo: FermentationStatus.fermenting.wireValue,
                  )
                  .startAfterDocument(cursor)
                  .limit(limit)
                  .get();
              batches.addAll(page.docs.map((doc) => doc.data()));
              if (page.docs.length < limit) {
                batches.sort((a, b) => a.endsAt.compareTo(b.endsAt));
                return batches;
              }
              cursor = page.docs.last;
            }
          });

  Future<List<FermentationBatch>> loadBatches({bool activeOnly = false}) async {
    final result = <FermentationBatch>[];
    QueryDocumentSnapshot<FermentationBatch>? cursor;
    do {
      Query<FermentationBatch> query = activeOnly
          ? fermentationBatches
                .where(
                  'status',
                  isEqualTo: FermentationStatus.fermenting.wireValue,
                )
                .limit(50)
          : fermentationBatches
                .orderBy('startedAt', descending: true)
                .limit(50);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get();
      result.addAll(page.docs.map((doc) => doc.data()));
      if (page.docs.length < 50) {
        if (activeOnly) result.sort((a, b) => a.endsAt.compareTo(b.endsAt));
        return result;
      }
      cursor = page.docs.last;
    } while (true);
  }

  Stream<({FermentationBatch? batch, bool pending})> watchBatchState(
    String id,
  ) => fermentationBatches
      .doc(id)
      .snapshots(includeMetadataChanges: true)
      .map(
        (snapshot) => (
          batch: snapshot.data(),
          pending: snapshot.metadata.hasPendingWrites,
        ),
      );

  Future<void> createItem(InventoryItem item, {String? userId}) async {
    if (item.id.trim().isEmpty ||
        item.quantityOnHand != 0 ||
        item.reorderLevel < 0) {
      throw ArgumentError('Enter an item code and a valid reorder point.');
    }
    await _firestore.runTransaction((transaction) async {
      final reference = inventoryItems.doc(item.id);
      if ((await transaction.get(reference)).exists) {
        throw StateError('This item code is already in use.');
      }
      transaction.set(reference, item);
      if (userId != null && userId.isNotEmpty) {
        ActivityLogService(_firestore).addToTransaction(
          transaction,
          userId: userId,
          action: 'create',
          entityType: 'inventoryItem',
          entityId: item.id,
          description: 'Added inventory item ${item.name} (${item.id}).',
        );
      }
    });
  }

  /// Add the standard dried-bean stock definition once, without changing stock.
  Future<void> ensureDriedBeansItem({required String userId}) async {
    final existing = await inventoryItems
        .where('variant', isEqualTo: InventoryVariant.dried.wireValue)
        .get(const GetOptions(source: Source.server));
    if (existing.docs.any((doc) {
      final item = doc.data();
      return item.category == InventoryCategory.bean &&
          item.unit == InventoryUnit.g &&
          !item.isDemo;
    })) {
      return;
    }
    try {
      await createItem(
        const InventoryItem(
          id: 'operational_dried_beans',
          name: 'Dried cacao beans',
          category: InventoryCategory.bean,
          variant: InventoryVariant.dried,
          unit: InventoryUnit.g,
          quantityOnHand: 0,
          reorderLevel: 0,
        ),
        userId: userId,
      );
    } on StateError {
      // Another administrator may have created the same standard item.
      final item = await getInventoryItem('operational_dried_beans');
      if (item == null ||
          item.category != InventoryCategory.bean ||
          item.variant != InventoryVariant.dried ||
          item.unit != InventoryUnit.g) {
        rethrow;
      }
    }
  }

  Future<void> updateReorderLevel(
    String id,
    int level, {
    String? itemName,
    String? userId,
  }) async {
    if (level < 0) throw ArgumentError('Reorder point cannot be negative.');
    final batch = _firestore.batch();
    batch.update(inventoryItems.doc(id), {'reorderLevel': level});
    if (userId != null && userId.isNotEmpty) {
      ActivityLogService(_firestore).addToBatch(
        batch,
        userId: userId,
        action: 'update',
        entityType: 'inventoryItem',
        entityId: id,
        description: 'Updated reorder point for ${itemName ?? id} to $level.',
      );
    }
    await batch.commit();
  }

  Future<String> recordMovement({
    required InventoryItem item,
    required String userId,
    required StockMovementType type,
    required int quantity,
    required String reason,
  }) async {
    if (quantity <= 0 || reason.trim().isEmpty) {
      throw ArgumentError('Enter a positive quantity and reason.');
    }
    if (type == StockMovementType.stockOut && item.quantityOnHand < quantity) {
      throw StateError('Insufficient stock. Refresh the item and try again.');
    }
    final movement = stockMovements.doc();
    final delta = type == StockMovementType.stockIn ? quantity : -quantity;
    final newQuantity = item.quantityOnHand + delta;
    final now = Timestamp.now();
    final batch = _firestore.batch();
    batch.set(
      movement,
      StockMovement(
        id: movement.id,
        itemId: item.id,
        itemName: item.name,
        userId: userId,
        type: type,
        quantity: quantity,
        reason: reason.trim(),
        createdAt: now,
      ),
    );
    batch.update(inventoryItems.doc(item.id), {
      'quantityOnHand': FieldValue.increment(delta),
      'lastMovementId': movement.id,
    });
    ActivityLogService(_firestore).addToBatch(
      batch,
      userId: userId,
      action: type == StockMovementType.stockIn ? 'stock_in' : 'stock_out',
      entityType: 'inventoryItem',
      entityId: item.id,
      description:
          '${type == StockMovementType.stockIn ? 'Received' : 'Dispatched'} ${_formatQty(quantity, item.unit)} of ${item.name} (${reason.trim()}).',
      createdAt: now,
    );
    if (newQuantity <= item.reorderLevel) {
      AlertsRepository(_firestore).addToBatch(
        batch,
        userId: userId,
        type: AlertType.lowStock,
        title: newQuantity == 0
            ? 'Out of stock: ${item.name}'
            : 'Low stock: ${item.name}',
        message:
            '${item.name} is at ${_formatQty(newQuantity, item.unit)} (reorder level ${_formatQty(item.reorderLevel, item.unit)}).',
        targetType: 'inventoryItem',
        targetId: item.id,
        createdAt: now,
      );
    }
    await batch.commit();
    return movement.id;
  }

  Future<void> reverseMovement(String movementId, String userId) async {
    final original = await getStockMovement(movementId);
    if (original == null) throw StateError('Movement no longer exists.');
    if (original.userId != userId ||
        original.reversalOf != null ||
        original.receiptPath != null ||
        original.fermentationBatchId != null) {
      throw StateError('This movement cannot be undone.');
    }
    final item = await getInventoryItem(original.itemId);
    if (item == null) throw StateError('Item no longer exists.');
    final reverseType = original.type == StockMovementType.stockIn
        ? StockMovementType.stockOut
        : StockMovementType.stockIn;
    if (reverseType == StockMovementType.stockOut &&
        item.quantityOnHand < original.quantity) {
      throw StateError('Undo would take stock below zero.');
    }
    final id = 'undo_$movementId';
    final delta = reverseType == StockMovementType.stockIn
        ? original.quantity
        : -original.quantity;
    final now = Timestamp.now();
    final write = _firestore.batch();
    write.set(
      stockMovements.doc(id),
      StockMovement(
        id: id,
        itemId: item.id,
        itemName: item.name,
        userId: userId,
        type: reverseType,
        quantity: original.quantity,
        reason: 'Undo of movement',
        reversalOf: movementId,
        createdAt: now,
      ),
    );
    write.update(inventoryItems.doc(item.id), {
      'quantityOnHand': FieldValue.increment(delta),
      'lastMovementId': id,
    });
    ActivityLogService(_firestore).addToBatch(
      write,
      userId: userId,
      action: 'undo',
      entityType: 'inventoryItem',
      entityId: item.id,
      description:
          'Reversed ${_formatQty(original.quantity, item.unit)} of ${item.name}.',
      createdAt: now,
    );
    await write.commit();
  }

  Future<void> reconcileCount({
    required InventoryItem item,
    required String userId,
    required int countedQuantity,
    String? investigationNote,
  }) async {
    if (countedQuantity < 0) throw ArgumentError('Count cannot be negative.');
    final delta = countedQuantity - item.quantityOnHand;
    final note = investigationNote?.trim();
    if (delta != 0 && (note == null || note.isEmpty || note.length > 500)) {
      throw ArgumentError(
        'Explain the count difference in 500 characters or fewer.',
      );
    }
    final countRef = stockCounts.doc();
    final movementId = 'count_${countRef.id}';
    final now = Timestamp.now();
    final write = _firestore.batch();
    write.set(
      countRef,
      StockCount(
        id: countRef.id,
        itemId: item.id,
        userId: userId,
        countedAt: now,
        systemQuantity: item.quantityOnHand,
        countedQuantity: countedQuantity,
        investigationNote: delta == 0 ? null : note,
        adjustmentMovementId: delta == 0 ? null : movementId,
      ),
    );
    if (delta != 0) {
      write.set(
        stockMovements.doc(movementId),
        StockMovement(
          id: movementId,
          itemId: item.id,
          itemName: item.name,
          userId: userId,
          type: delta > 0
              ? StockMovementType.stockIn
              : StockMovementType.stockOut,
          quantity: delta.abs(),
          reason: 'Stock count adjustment',
          stockCountId: countRef.id,
          createdAt: now,
        ),
      );
      write.update(inventoryItems.doc(item.id), {
        'quantityOnHand': FieldValue.increment(delta),
        'lastMovementId': movementId,
      });
      ActivityLogService(_firestore).addToBatch(
        write,
        userId: userId,
        action: 'count',
        entityType: 'stockCount',
        entityId: countRef.id,
        description:
            'Counted ${item.name}: ${_formatQty(countedQuantity, item.unit)}.',
        createdAt: now,
      );
    }
    await write.commit();
  }

  Future<List<SourceLot>> previewProductionLots(
    InventoryItem beans,
    int takeG,
  ) async {
    final movements = await loadAllItemMovements(beans.id);
    return remainingItemLots(beans, movements, takeG: takeG);
  }

  Future<List<SourceLot>> remainingItemLots(
    InventoryItem item,
    List<StockMovement> movements, {
    int? takeG,
  }) async {
    if (item.quantityOnHand <= 0) return const [];
    final suppliers = <String, String>{};
    final lookups = <String, Future<String?>>{};
    final stockIns = movements
        .where((m) => m.type == StockMovementType.stockIn)
        .toList();
    Future<String?> supplierFor(StockMovement movement) {
      Future<String?> lookup() async {
        if (movement.dryingRunId != null) {
          return (await getDryingRun(movement.dryingRunId!))?.supplier;
        }
        if (movement.fermentationBatchId != null) {
          return (await getFermentationBatch(movement.fermentationBatchId!))
              ?.supplier;
        }
        if (movement.receiptPath != null) {
          final parts = movement.receiptPath!.split('/');
          if (parts.length >= 4) {
            final assignment = await _firestore
                .doc(parts.take(4).join('/'))
                .get();
            return assignment.data()?['supplierName'] as String?;
          }
        }
        return null;
      }

      final key = movement.dryingRunId != null
          ? 'dry:${movement.dryingRunId}'
          : movement.fermentationBatchId != null
          ? 'fermentation:${movement.fermentationBatchId}'
          : 'receipt:${movement.receiptPath}';
      return lookups.putIfAbsent(key, lookup);
    }

    for (var offset = 0; offset < stockIns.length; offset += 8) {
      final end = offset + 8 < stockIns.length ? offset + 8 : stockIns.length;
      final group = stockIns.sublist(offset, end);
      final values = await Future.wait(
        group.map((movement) async {
          try {
            return await supplierFor(movement);
          } catch (error) {
            debugPrint('Inventory lot supplier lookup failed: $error');
            return null;
          }
        }),
      );
      for (var index = 0; index < group.length; index++) {
        if (values[index] != null) {
          suppliers[group[index].id] = values[index]!;
        }
      }
    }
    return allocateFifoLots(
      itemId: item.id,
      currentQuantityG: item.quantityOnHand,
      takeG: takeG ?? item.quantityOnHand,
      movements: movements,
      suppliers: suppliers,
    );
  }

  Future<String> suggestProductionCode(
    InventoryVariant variant,
    DateTime now,
  ) async {
    if (variant != InventoryVariant.fermented &&
        variant != InventoryVariant.dried) {
      throw ArgumentError('Choose fermented or dried beans.');
    }
    final day = manilaTime(now);
    final prefix = variant == InventoryVariant.fermented ? 'FT' : 'TB';
    final date =
        '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
    final start = DateTime.utc(
      day.year,
      day.month,
      day.day,
    ).subtract(const Duration(hours: 8));
    final end = start.add(const Duration(days: 1));
    final snapshot = await productionRuns
        .where('createdAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('createdAt', isLessThan: Timestamp.fromDate(end))
        .get();
    var largest = 0;
    for (final doc in snapshot.docs) {
      final code = doc.data().batchCode;
      if (code != null && code.startsWith('$prefix-$date-')) {
        final number =
            int.tryParse(code.substring('$prefix-$date-'.length)) ?? 0;
        if (number > largest) largest = number;
      }
    }
    return '$prefix-$date-${(largest + 1).toString().padLeft(2, '0')}';
  }

  Future<String> startProductionRun({
    required String userId,
    required InventoryItem beans,
    required int takeG,
    required String batchCode,
    String? requisitionId,
  }) async {
    if (requisitionId != null) {
      final linked = await _firestore
          .collection('requisitions')
          .doc(requisitionId)
          .get();
      if (!linked.exists ||
          ['cancelled', 'denied'].contains(linked.data()?['status'])) {
        throw StateError('Choose an active requisition.');
      }
    }
    if (beans.category != InventoryCategory.bean ||
        beans.unit != InventoryUnit.g ||
        ![
          InventoryVariant.fermented,
          InventoryVariant.dried,
        ].contains(beans.variant) ||
        takeG <= 0 ||
        takeG > beans.quantityOnHand) {
      throw ArgumentError('Choose beans and a weight within the rack balance.');
    }
    final current = await getInventoryItem(beans.id);
    if (current == null || current.quantityOnHand < takeG) {
      throw StateError(
        'The rack balance changed. Check the amount and try again.',
      );
    }
    final lots = await previewProductionLots(current, takeG);
    final now = DateTime.now();
    final code = batchCode;
    final runRef = productionRuns.doc(code);
    final movementId = '${runRef.id}_beans';
    final stamp = Timestamp.fromDate(now);
    final write = _firestore.batch();
    write.set(
      runRef,
      ProductionRun(
        id: runRef.id,
        userId: userId,
        createdAt: stamp,
        driedBeanItemId: beans.id,
        driedBeanWeightG: takeG,
        pouchItemId: '',
        pouchCount: 0,
        stickerItemId: '',
        stickerCount: 0,
        tableaItemId: '',
        tableaCount: 0,
        movementIds: [movementId],
        status: 'in_progress',
        batchCode: code,
        beanVariant: beans.variant.wireValue,
        sourceLots: lots,
        requisitionId: requisitionId?.trim().isEmpty == true
            ? null
            : requisitionId?.trim(),
      ),
    );
    write.set(
      stockMovements.doc(movementId),
      StockMovement(
        id: movementId,
        itemId: beans.id,
        itemName: beans.name,
        userId: userId,
        type: StockMovementType.stockOut,
        quantity: takeG,
        reason: 'Production run ${runRef.id}',
        productionRunId: runRef.id,
        createdAt: stamp,
      ),
    );
    write.update(inventoryItems.doc(beans.id), {
      'quantityOnHand': FieldValue.increment(-takeG),
      'lastMovementId': movementId,
    });
    ActivityLogService(_firestore).addToBatch(
      write,
      userId: userId,
      action: 'start',
      entityType: 'productionRun',
      entityId: runRef.id,
      description:
          'Started production run $code with ${_formatQty(takeG, InventoryUnit.g)} beans.',
      createdAt: stamp,
    );
    final remaining = current.quantityOnHand - takeG;
    if (remaining <= current.reorderLevel) {
      AlertsRepository(_firestore).addToBatch(
        write,
        userId: userId,
        type: AlertType.lowStock,
        title: remaining == 0
            ? 'Out of stock: ${current.name}'
            : 'Low stock: ${current.name}',
        message:
            '${current.name} is at ${_formatQty(remaining, current.unit)}.',
        targetType: 'inventoryItem',
        targetId: current.id,
        createdAt: stamp,
      );
    }
    await write.commit();
    return code;
  }

  Future<void> finishProductionRun({
    required ProductionRun run,
    required String userId,
    required Map<int, ProductionOutput> outputs,
    required List<InventoryItem> catalog,
  }) async {
    if (run.status != 'in_progress' ||
        run.userId != userId ||
        outputs.keys.any((size) => size != 120 && size != 75)) {
      throw ArgumentError('Choose an active production run.');
    }
    final count120 = outputs[120]?.count ?? 0;
    final count75 = outputs[75]?.count ?? 0;
    if (count120 < 0 ||
        count75 < 0 ||
        count120 + count75 == 0 ||
        expectedFinishedWeightG(count120, count75) > run.driedBeanWeightG) {
      throw ArgumentError('Finished packs weigh more than the beans taken.');
    }
    InventoryItem? find(String id) =>
        catalog.where((item) => item.id == id).firstOrNull;
    final usedIds = <String>{};
    for (final size in [120, 75]) {
      final output = outputs[size];
      if (output == null || output.count == 0) continue;
      final tablea = find(output.tableaItemId);
      final pouch = find(output.pouchItemId);
      final sticker = find(output.stickerItemId);
      if (tablea == null ||
          pouch == null ||
          sticker == null ||
          tablea.sizeG != size ||
          pouch.sizeG != size ||
          sticker.sizeG != size ||
          tablea.variant.wireValue !=
              (run.beanVariant == 'fermented'
                  ? 'fermented_tablea'
                  : 'regular_tablea') ||
          productionMismatch(
                tablea: tablea,
                pouches: pouch,
                stickers: sticker,
                tableaCount: output.count,
                pouchCount: output.count,
                stickerCount: output.count,
              ) !=
              null ||
          pouch.quantityOnHand < output.count ||
          sticker.quantityOnHand < output.count ||
          !usedIds.add(tablea.id) ||
          !usedIds.add(pouch.id) ||
          !usedIds.add(sticker.id)) {
        throw ArgumentError('Check the product and packaging for each size.');
      }
    }
    final now = Timestamp.now();
    final ids = <String>['${run.id}_beans'];
    final write = _firestore.batch();
    for (final size in [120, 75]) {
      final output = outputs[size];
      if (output == null || output.count == 0) continue;
      for (final (suffix, itemId, type) in [
        ('pouch', output.pouchItemId, StockMovementType.stockOut),
        ('sticker', output.stickerItemId, StockMovementType.stockOut),
        ('tablea', output.tableaItemId, StockMovementType.stockIn),
      ]) {
        final item = find(itemId)!;
        final movementId = '${run.id}_$suffix$size';
        ids.add(movementId);
        write.set(
          stockMovements.doc(movementId),
          StockMovement(
            id: movementId,
            itemId: item.id,
            itemName: item.name,
            userId: userId,
            type: type,
            quantity: output.count,
            reason: 'Production run ${run.id}',
            productionRunId: run.id,
            createdAt: now,
          ),
        );
        write.update(inventoryItems.doc(item.id), {
          'quantityOnHand': FieldValue.increment(
            type == StockMovementType.stockIn ? output.count : -output.count,
          ),
          'lastMovementId': movementId,
        });
        final remaining =
            item.quantityOnHand +
            (type == StockMovementType.stockIn ? output.count : -output.count);
        if (remaining <= item.reorderLevel) {
          AlertsRepository(_firestore).addToBatch(
            write,
            userId: userId,
            type: AlertType.lowStock,
            title: remaining == 0
                ? 'Out of stock: ${item.name}'
                : 'Low stock: ${item.name}',
            message: '${item.name} is at ${_formatQty(remaining, item.unit)}.',
            targetType: 'inventoryItem',
            targetId: item.id,
            createdAt: now,
          );
        }
      }
    }
    write.update(productionRuns.doc(run.id), {
      'status': 'done',
      'finishedAt': now,
      'outputs': {
        '120':
            (outputs[120] ??
                    const ProductionOutput(
                      count: 0,
                      tableaItemId: '',
                      pouchItemId: '',
                      stickerItemId: '',
                    ))
                .toMap(),
        '75':
            (outputs[75] ??
                    const ProductionOutput(
                      count: 0,
                      tableaItemId: '',
                      pouchItemId: '',
                      stickerItemId: '',
                    ))
                .toMap(),
      },
      'pouchCount': count120 + count75,
      'stickerCount': count120 + count75,
      'tableaCount': count120 + count75,
      'movementIds': ids,
    });
    ActivityLogService(_firestore).addToBatch(
      write,
      userId: userId,
      action: 'complete',
      entityType: 'productionRun',
      entityId: run.id,
      description:
          'Finished production run ${run.batchCode ?? run.id}: ${count120 + count75} packs.',
      createdAt: now,
    );
    await write.commit();
  }

  Future<String> moveBatchToDrying({
    required FermentationBatch source,
    required InventoryItem destination,
    required String rackNumber,
    required int afterFermentationG,
    required String userId,
  }) async {
    if (source.status != FermentationStatus.fermenting ||
        afterFermentationG <= 0 ||
        afterFermentationG > source.wetWeightG ||
        !['1', '2'].contains(rackNumber) ||
        destination.category != InventoryCategory.bean ||
        destination.variant != InventoryVariant.fermented ||
        destination.unit != InventoryUnit.g) {
      throw ArgumentError(
        'Choose an available drying rack and a valid weight.',
      );
    }
    final active = await dryingRuns.where('status', isEqualTo: 'drying').get();
    if (active.docs.any((doc) => doc.data().rackNumber == rackNumber)) {
      throw StateError('Sun Drying Rack $rackNumber is in use.');
    }
    final runRef = dryingRuns.doc();
    final now = Timestamp.now();
    final due = Timestamp.fromDate(now.toDate().add(const Duration(days: 7)));
    final write = _firestore.batch();
    write.update(fermentationBatches.doc(source.id), {
      'status': FermentationStatus.done.wireValue,
      'finalWeightG': afterFermentationG,
      'completedAt': now,
      'dryingRunId': runRef.id,
    });
    write.set(
      runRef,
      DryingRun(
        id: runRef.id,
        userId: userId,
        status: DryingStatus.drying,
        startedAt: now,
        dueAt: due,
        sourceBatchId: source.id,
        rackNumber: rackNumber,
        supplier: source.supplier,
        wetWeightG: source.wetWeightG,
        fermentedItemId: destination.id,
        inputWeightG: afterFermentationG,
      ),
    );
    ActivityLogService(_firestore).addToBatch(
      write,
      userId: userId,
      action: 'move',
      entityType: 'fermentationBatch',
      entityId: source.id,
      description:
          'Moved beans from Fermentation Box ${source.boxNumber ?? '—'} to Sun Drying Rack $rackNumber.',
      createdAt: now,
    );
    await write.commit();
    if (userId == source.userId) {
      try {
        await AlertsRepository(_firestore)
            .clearDueFermentationAlert(source)
            .timeout(const Duration(seconds: 3));
      } catch (error) {
        debugPrint('Inventory old fermentation alert could not clear: $error');
      }
    }
    return runRef.id;
  }

  Future<void> moveDryingToRack({
    required DryingRun run,
    required InventoryItem destination,
    required int afterDryingG,
    required String userId,
  }) async {
    if (run.sourceBatchId == null ||
        run.status != DryingStatus.drying ||
        destination.id != run.fermentedItemId ||
        destination.category != InventoryCategory.bean ||
        destination.variant != InventoryVariant.fermented ||
        destination.unit != InventoryUnit.g ||
        afterDryingG <= 0 ||
        afterDryingG > run.inputWeightG) {
      throw ArgumentError('Enter a valid weight for Fermented Beans Rack.');
    }
    final now = Timestamp.now();
    final movementId = '${run.id}_output';
    final write = _firestore.batch();
    write.update(dryingRuns.doc(run.id), {
      'status': DryingStatus.done.wireValue,
      'completedAt': now,
      'outputWeightG': afterDryingG,
      'movementIds': [movementId],
    });
    write.set(
      stockMovements.doc(movementId),
      StockMovement(
        id: movementId,
        itemId: destination.id,
        itemName: destination.name,
        userId: userId,
        type: StockMovementType.stockIn,
        quantity: afterDryingG,
        reason: 'Drying run ${run.id}',
        dryingRunId: run.id,
        createdAt: now,
      ),
    );
    write.update(inventoryItems.doc(destination.id), {
      'quantityOnHand': FieldValue.increment(afterDryingG),
      'lastMovementId': movementId,
    });
    ActivityLogService(_firestore).addToBatch(
      write,
      userId: userId,
      action: 'complete',
      entityType: 'dryingRun',
      entityId: run.id,
      description:
          'Moved ${_formatQty(afterDryingG, InventoryUnit.g)} to Fermented Beans Rack.',
      createdAt: now,
    );
    await write.commit();
    if (userId == run.userId) {
      try {
        await AlertsRepository(_firestore)
            .clearDueDryingAlert(run)
            .timeout(const Duration(seconds: 3));
      } catch (error) {
        debugPrint('Inventory old drying alert could not clear: $error');
      }
    }
  }

  Future<void> extendDrying({
    required DryingRun run,
    required int extraDays,
    required String note,
  }) async {
    if (run.sourceBatchId == null ||
        run.status != DryingStatus.drying ||
        extraDays < 1 ||
        extraDays > 7 ||
        note.trim().isEmpty ||
        note.trim().length > 250) {
      throw ArgumentError('Choose 1 to 7 extra days and add a rain note.');
    }
    final due =
        run.dueAt?.toDate() ??
        run.startedAt.toDate().add(const Duration(days: 7));
    await dryingRuns.doc(run.id).update({
      'dueAt': Timestamp.fromDate(due.add(Duration(days: extraDays))),
      'rainExtensionDays': run.rainExtensionDays + extraDays,
      'rainNote': note.trim(),
    });
  }

  Future<void> completeDryingRun({
    required DryingRun run,
    required InventoryItem fermented,
    required InventoryItem dried,
    required int outputG,
    required String userId,
  }) async {
    if (run.sourceBatchId != null ||
        run.status != DryingStatus.drying ||
        run.fermentedItemId != fermented.id ||
        fermented.variant != InventoryVariant.fermented ||
        dried.variant != InventoryVariant.dried ||
        fermented.unit != InventoryUnit.g ||
        dried.unit != InventoryUnit.g ||
        fermented.id == dried.id ||
        outputG <= 0 ||
        outputG > run.inputWeightG ||
        fermented.quantityOnHand < run.inputWeightG) {
      throw ArgumentError(
        'Select valid beans and weights within available stock.',
      );
    }
    final ids = ['${run.id}_input', '${run.id}_output'];
    final now = Timestamp.now();
    final write = _firestore.batch();
    write.update(dryingRuns.doc(run.id), {
      'status': DryingStatus.done.wireValue,
      'completedAt': now,
      'driedItemId': dried.id,
      'outputWeightG': outputG,
      'movementIds': ids,
    });
    for (final (index, item, amount, type) in [
      (0, fermented, run.inputWeightG, StockMovementType.stockOut),
      (1, dried, outputG, StockMovementType.stockIn),
    ]) {
      write.set(
        stockMovements.doc(ids[index]),
        StockMovement(
          id: ids[index],
          itemId: item.id,
          itemName: item.name,
          userId: userId,
          type: type,
          quantity: amount,
          reason: 'Drying run ${run.id}',
          dryingRunId: run.id,
          createdAt: now,
        ),
      );
      write.update(inventoryItems.doc(item.id), {
        'quantityOnHand': FieldValue.increment(
          type == StockMovementType.stockIn ? amount : -amount,
        ),
        'lastMovementId': ids[index],
      });
    }
    ActivityLogService(_firestore).addToBatch(
      write,
      userId: userId,
      action: 'complete',
      entityType: 'dryingRun',
      entityId: run.id,
      description:
          'Dried ${_formatQty(run.inputWeightG, InventoryUnit.g)} into ${_formatQty(outputG, InventoryUnit.g)}.',
      createdAt: now,
    );
    await write.commit();
  }

  Future<void> startBatch({
    required String userId,
    required String supplier,
    required String purchaseRef,
    required String boxNumber,
    required int purchaseWeightG,
    required int wetWeightG,
    required int durationHours,
    required String batchCode,
    required DateTime startedAt,
    Future<void> Function(String id, DateTime endsAt)? scheduleNotification,
    Future<void> Function(String id)? cancelNotification,
  }) async {
    if (fermentationBoxNumber(boxNumber) == null) {
      throw ArgumentError('Choose Fermentation Box 1 or 2.');
    }
    final occupied = await fermentationBatches
        .where('status', isEqualTo: FermentationStatus.fermenting.wireValue)
        .get();
    if (occupied.docs.any(
      (doc) =>
          fermentationBoxNumber(doc.data().boxNumber) ==
          fermentationBoxNumber(boxNumber),
    )) {
      throw StateError('Fermentation Box $boxNumber is in use.');
    }
    final invalidDetails = [
      supplier,
      purchaseRef,
      boxNumber,
    ].any((value) => value.trim().isEmpty || value.trim().length > 120);
    if (invalidDetails ||
        purchaseWeightG <= 0 ||
        wetWeightG <= 0 ||
        durationHours <= 0) {
      throw ArgumentError('Enter positive values.');
    }
    final now = startedAt;
    final createdAt = Timestamp.fromDate(now);
    final reference = fermentationBatches.doc();
    final batch = _firestore.batch();
    batch.set(
      reference,
      FermentationBatch(
        id: reference.id,
        userId: userId,
        supplier: supplier.trim(),
        purchaseRef: purchaseRef.trim(),
        boxNumber: boxNumber.trim(),
        purchaseWeightG: purchaseWeightG,
        varianceG: wetWeightG - purchaseWeightG,
        wetWeightG: wetWeightG,
        startedAt: createdAt,
        durationHours: durationHours,
        endsAt: Timestamp.fromDate(now.add(Duration(hours: durationHours))),
        status: FermentationStatus.fermenting,
        batchCode: batchCode,
      ),
    );
    ActivityLogService(_firestore).addToBatch(
      batch,
      userId: userId,
      action: 'create',
      entityType: 'fermentationBatch',
      entityId: reference.id,
      description:
          'Started $batchCode, Fermenting, ${_formatQty(wetWeightG, InventoryUnit.g)}, ${now.toLocal().toString().substring(0, 10)}.',
      createdAt: createdAt,
    );
    if (scheduleNotification != null) {
      await scheduleNotification(
        reference.id,
        now.add(Duration(hours: durationHours)),
      );
    }
    try {
      await batch.commit();
    } catch (_) {
      await cancelNotification?.call(reference.id);
      rethrow;
    }
  }

  static String _formatQty(int value, InventoryUnit unit) =>
      unit == InventoryUnit.g
      ? '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 2)} kg'
      : '$value pcs';

  CollectionReference<InventoryItem> get inventoryItems => _firestore
      .collection('inventoryItems')
      .withConverter<InventoryItem>(
        fromFirestore: InventoryItem.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<InventoryItem?> getInventoryItem(String inventoryItemId) async {
    final snapshot = await inventoryItems.doc(inventoryItemId).get();
    return snapshot.data();
  }

  Stream<List<InventoryItem>> watchInventoryItems({int limit = 50}) =>
      inventoryItems
          .orderBy('name')
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  /// Firestore cannot compare two fields in this query. Read bounded pages and
  /// retain the source flag so offline results can be labelled accurately.
  Future<({List<InventoryItem> items, bool cached})> loadCatalog() async {
    final result = <String, InventoryItem>{};
    QueryDocumentSnapshot<InventoryItem>? cursor;
    var cached = false;
    do {
      var query = inventoryItems
          .orderBy('name')
          .orderBy(FieldPath.documentId)
          .limit(50);
      if (cursor != null) query = query.startAfterDocument(cursor);
      final page = await query.get();
      cached |= page.metadata.isFromCache;
      for (final doc in page.docs) {
        result[doc.id] = doc.data();
      }
      if (page.docs.length < 50) break;
      cursor = page.docs.last;
    } while (true);
    return (items: result.values.toList(), cached: cached);
  }

  CollectionReference<StockMovement> get stockMovements => _firestore
      .collection('stockMovements')
      .withConverter<StockMovement>(
        fromFirestore: StockMovement.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<StockMovement?> getStockMovement(String stockMovementId) async {
    final snapshot = await stockMovements.doc(stockMovementId).get();
    return snapshot.data();
  }

  Stream<List<StockMovement>> watchReceiptMovements(String receiptPath) =>
      stockMovements
          .where('receiptPath', isEqualTo: receiptPath)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Stream<List<StockMovement>> watchStockMovements({int limit = 50}) =>
      stockMovements
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  CollectionReference<FermentationBatch> get fermentationBatches => _firestore
      .collection('fermentationBatches')
      .withConverter<FermentationBatch>(
        fromFirestore: FermentationBatch.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<FermentationBatch?> getFermentationBatch(
    String fermentationBatchId,
  ) async {
    final snapshot = await fermentationBatches.doc(fermentationBatchId).get();
    return snapshot.data();
  }

  Stream<List<FermentationBatch>> watchFermentationBatches({int limit = 50}) =>
      fermentationBatches
          .orderBy('startedAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  CollectionReference<StockCount> get stockCounts => _firestore
      .collection('stockCounts')
      .withConverter(
        fromFirestore: StockCount.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );
  CollectionReference<ProductionRun> get productionRuns => _firestore
      .collection('productionRuns')
      .withConverter(
        fromFirestore: ProductionRun.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );
  CollectionReference<DryingRun> get dryingRuns => _firestore
      .collection('dryingRuns')
      .withConverter(
        fromFirestore: DryingRun.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<StockCount?> getStockCount(String id) async =>
      (await stockCounts.doc(id).get()).data();
  Future<ProductionRun?> getProductionRun(String id) async =>
      (await productionRuns.doc(id).get()).data();
  Future<DryingRun?> getDryingRun(String id) async =>
      (await dryingRuns.doc(id).get()).data();
  Stream<List<StockCount>> watchStockCounts({int limit = 50}) => stockCounts
      .orderBy('countedAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => d.data()).toList());

  Stream<List<StockCount>> watchMonthlyCounts(DateTime month) {
    final start = DateTime.utc(
      month.year,
      month.month,
    ).subtract(const Duration(hours: 8));
    final end = DateTime.utc(
      month.year,
      month.month + 1,
    ).subtract(const Duration(hours: 8));
    return stockCounts
        .where('countedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('countedAt', isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());
  }

  Stream<List<StockCount>> watchCountsSince(DateTime start) => stockCounts
      .where('countedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Stream<List<ProductionRun>> watchProductionRuns({int limit = 50}) =>
      productionRuns
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((s) => s.docs.map((d) => d.data()).toList());
  Stream<List<ProductionRun>> watchActiveProductionRuns() => productionRuns
      .where('status', isEqualTo: 'in_progress')
      .snapshots()
      .map((s) => s.docs.map((d) => d.data()).toList());
  Stream<List<Requisition>> watchRecentRequisitions() => _firestore
      .collection('requisitions')
      .withConverter<Requisition>(
        fromFirestore: Requisition.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      )
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map(
        (s) => s.docs
            .map((d) => d.data())
            .where(
              (r) =>
                  r.status != RequisitionStatus.cancelled &&
                  r.status != RequisitionStatus.denied,
            )
            .toList(),
      );
  Stream<List<DryingRun>> watchDryingRuns({int limit = 50}) => dryingRuns
      .orderBy('startedAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((s) => s.docs.map((d) => d.data()).toList());
}
