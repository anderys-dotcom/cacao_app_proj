import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../models/app_alert.dart';
import '../models/fermentation_batch.dart';
import '../models/drying_run.dart';
import '../models/firestore_enums.dart';

class AlertsRepository {
  AlertsRepository(this._firestore);

  final FirebaseFirestore _firestore;
  final Set<String> _checkedDueBatches = <String>{};

  void clearSession() => _checkedDueBatches.clear();

  Future<void> clearDueDryingAlert(DryingRun run) async {
    final id = 'drying_due_${run.id}_${run.userId}';
    _checkedDueBatches.remove(id);
    final reference = alerts.doc(id);
    if ((await reference.get()).exists) await reference.delete();
  }

  Future<void> clearDueFermentationAlert(FermentationBatch batch) async {
    final id = 'batch_due_${batch.id}_${batch.userId}';
    _checkedDueBatches.remove(id);
    final reference = alerts.doc(id);
    if ((await reference.get()).exists) await reference.delete();
  }

  CollectionReference<AppAlert> get alerts => _firestore
      .collection('alerts')
      .withConverter<AppAlert>(
        fromFirestore: AppAlert.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Stream<List<AppAlert>> watchAlerts(String userId, {int limit = 50}) => alerts
      .where('userId', isEqualTo: userId)
      .orderBy('createdAt', descending: true)
      .limit(limit)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  AppAlert buildAlert({
    String? id,
    required String userId,
    required AlertType type,
    required String title,
    required String message,
    String? targetType,
    String? targetId,
    Timestamp? createdAt,
  }) {
    final ref = id == null ? alerts.doc() : alerts.doc(id);
    return AppAlert(
      id: ref.id,
      userId: userId,
      type: type,
      title: title,
      message: message,
      targetType: targetType,
      targetId: targetId,
      isRead: false,
      createdAt: createdAt ?? Timestamp.now(),
    );
  }

  void addToBatch(
    WriteBatch batch, {
    String? id,
    required String userId,
    required AlertType type,
    required String title,
    required String message,
    String? targetType,
    String? targetId,
    Timestamp? createdAt,
  }) {
    final alert = buildAlert(
      id: id,
      userId: userId,
      type: type,
      title: title,
      message: message,
      targetType: targetType,
      targetId: targetId,
      createdAt: createdAt,
    );
    batch.set(alerts.doc(alert.id), alert);
  }

  Future<void> createAlert({
    String? id,
    required String userId,
    required AlertType type,
    required String title,
    required String message,
    String? targetType,
    String? targetId,
  }) async {
    final alert = buildAlert(
      id: id,
      userId: userId,
      type: type,
      title: title,
      message: message,
      targetType: targetType,
      targetId: targetId,
    );
    await alerts.doc(alert.id).set(alert);
  }

  Future<void> markAsRead(String alertId) async {
    await alerts.doc(alertId).update({'isRead': true});
  }

  Future<void> markAllAsRead(String userId) async {
    final unread = await alerts
        .where('userId', isEqualTo: userId)
        .where('isRead', isEqualTo: false)
        .limit(100)
        .get();
    if (unread.docs.isEmpty) return;
    final batch = _firestore.batch();
    for (final doc in unread.docs) {
      batch.update(doc.reference, {'isRead': true});
    }
    await batch.commit();
  }

  Future<void> deleteAlert(String alertId) async {
    await alerts.doc(alertId).delete();
  }

  /// Generates a one-time alert per due fermentation batch owned by [userId].
  Future<void> syncDueFermentationAlerts({
    required String userId,
    required List<FermentationBatch> batches,
    DateTime? now,
    bool Function()? isActive,
  }) async {
    final currentTime = now ?? DateTime.now();
    Set<String>? existingTargetIds;
    for (final batch in batches) {
      if (isActive?.call() == false) return;
      if (batch.status != FermentationStatus.fermenting) {
        continue;
      }
      if (batch.endsAt.toDate().isAfter(currentTime)) continue;
      final alertId = 'batch_due_${batch.id}_$userId';
      if (!_checkedDueBatches.add(alertId)) continue;
      try {
        existingTargetIds ??= (await alerts.where('userId', isEqualTo: userId).get())
            .docs
            .where((doc) =>
                doc.data().type == AlertType.fermentation &&
                doc.data().targetType == 'fermentationBatch')
            .map((doc) => doc.data().targetId)
            .whereType<String>()
            .toSet();
        if (isActive?.call() == false) {
          _checkedDueBatches.remove(alertId);
          return;
        }
        if (existingTargetIds.contains(batch.id)) {
          continue;
        }
        final existing = await alerts.doc(alertId).get();
        if (isActive?.call() == false) {
          _checkedDueBatches.remove(alertId);
          return;
        }
        if (existing.exists) continue;
        await createAlert(
          id: alertId,
          userId: userId,
          type: AlertType.fermentation,
          title: 'Fermentation batch ready',
          message:
              '${batch.displayCode}, Ready, ${(batch.wetWeightG / 1000).toStringAsFixed(1)} kg, started ${batch.startedAt.toDate().toLocal().toString().substring(0, 10)}.',
          targetType: 'fermentationBatch',
          targetId: batch.id,
        );
        existingTargetIds.add(batch.id);
      } catch (error, stackTrace) {
        _checkedDueBatches.remove(alertId);
        debugPrint(
          'Inventory due alert $alertId failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stackTrace',
        );
      }
    }
  }

  Future<void> syncDueDryingAlerts({
    required String userId,
    required List<DryingRun> runs,
    DateTime? now,
  }) async {
    final current = now ?? DateTime.now();
    for (final run in runs) {
      if (run.sourceBatchId == null ||
          run.userId != userId ||
          run.status != DryingStatus.drying ||
          (run.dueAt?.toDate() ??
                  run.startedAt.toDate().add(const Duration(days: 7)))
              .isAfter(current)) {
        continue;
      }
      final id = 'drying_due_${run.id}_$userId';
      if (!_checkedDueBatches.add(id)) continue;
      try {
        if ((await alerts.doc(id).get()).exists) continue;
        await createAlert(
          id: id,
          userId: userId,
          type: AlertType.fermentation,
          title: 'Sun drying ready',
          message:
              'Sun Drying Rack ${run.rackNumber ?? '—'} is ready to move to Fermented Beans Rack.',
          targetType: 'dryingRun',
          targetId: run.id,
        );
      } catch (error, stack) {
        _checkedDueBatches.remove(id);
        debugPrint(
          'Inventory drying due alert failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stack',
        );
      }
    }
  }
}
