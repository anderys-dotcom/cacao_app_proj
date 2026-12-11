import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/firestore_enums.dart';
import '../models/forecast.dart';
import '../models/harvest_record.dart';
import '../models/stockpile_alert.dart';
import 'activity_log_service.dart';

enum ForecastBaselineUpdate {
  created,
  updated,
  unchanged,
  missingBaseline,
  missingDocument,
}

class ForecastingRepository {
  const ForecastingRepository(this._firestore, {this._auth});

  final FirebaseFirestore _firestore;
  final FirebaseAuth? _auth;

  CollectionReference<HarvestRecord> get harvestRecords => _firestore
      .collection('harvestRecords')
      .withConverter<HarvestRecord>(
        fromFirestore: HarvestRecord.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  /// Saves a new observation. Reuse the same record when retrying a save.
  Future<void> createHarvestRecord(HarvestRecord record) async {
    if (record.id.trim().isEmpty || record.id.contains('/')) {
      throw ArgumentError.value(record.id, 'id', 'Expected a document ID.');
    }
    if (!RegExp(r'^[0-9]{4}-(0[1-9]|1[0-2])$').hasMatch(record.periodMonth)) {
      throw ArgumentError.value(
        record.periodMonth,
        'periodMonth',
        'Use YYYY-MM.',
      );
    }
    if (record.weightG < 0) {
      throw ArgumentError.value(
        record.weightG,
        'weightG',
        'Use zero or more grams.',
      );
    }
    if (record.recordedBy.trim().isEmpty) {
      throw ArgumentError.value(
        record.recordedBy,
        'recordedBy',
        'Expected a staff UID.',
      );
    }
    final supplierId = record.supplierId;
    if (supplierId != null && supplierId.trim().isEmpty) {
      throw ArgumentError.value(
        supplierId,
        'supplierId',
        'Expected a supplier ID.',
      );
    }

    final reference = harvestRecords.doc(record.id);
    await _firestore.runTransaction((transaction) async {
      final existing = (await transaction.get(reference)).data();
      if (existing == null) {
        transaction.set(reference, record);
        ActivityLogService(_firestore).addToTransaction(
          transaction,
          id: record.id.startsWith('seed_') ? 'harvest_${record.id}' : null,
          userId: record.recordedBy,
          action: 'create',
          entityType: 'harvestRecord',
          entityId: record.id,
          description:
              'Recorded harvest for ${record.periodMonth} (${(record.weightG / 1000).toStringAsFixed(1)} kg).',
          createdAt: record.recordedAt,
        );
        return;
      }
      if (existing.periodMonth != record.periodMonth ||
          existing.weightG != record.weightG ||
          existing.supplierId != supplierId ||
          existing.recordedBy != record.recordedBy ||
          existing.recordedAt != record.recordedAt) {
        throw StateError(
          'A different harvest record already uses ${record.id}.',
        );
      }
    });
  }

  Future<HarvestRecord?> getHarvestRecord(String harvestRecordId) async {
    final snapshot = await harvestRecords.doc(harvestRecordId).get();
    return snapshot.data();
  }

  /// Reads the full server history so a partial cache cannot skew forecasts.
  Future<List<HarvestRecord>> getHarvestHistory() async {
    final snapshot = await harvestRecords.get(
      const GetOptions(source: Source.server),
    );
    final uid = (_auth ?? FirebaseAuth.instanceFor(app: _firestore.app))
        .currentUser
        ?.uid;
    if (uid != null) {
      await const FlutterSecureStorage().write(
        key: 'harvest_ids_${_firestore.app.options.projectId}_$uid',
        value: jsonEncode(snapshot.docs.map((doc) => doc.id).toList()),
      );
    }
    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  /// Uses the persistent Firestore cache when the device is disconnected.
  Future<List<HarvestRecord>> getCachedHarvestHistory() async {
    final snapshot = await harvestRecords.get(
      const GetOptions(source: Source.cache),
    );
    final uid = (_auth ?? FirebaseAuth.instanceFor(app: _firestore.app))
        .currentUser
        ?.uid;
    final key = 'harvest_ids_${_firestore.app.options.projectId}_$uid';
    final saved = uid == null
        ? null
        : await const FlutterSecureStorage().read(key: key);
    if (saved == null) {
      throw StateError('Connect to load complete harvest history.');
    }
    final ids = (jsonDecode(saved) as List<dynamic>).cast<String>().toSet();
    if (!snapshot.docs.map((doc) => doc.id).toSet().containsAll(ids)) {
      throw StateError('Connect to load complete harvest history.');
    }
    return snapshot.docs.map((doc) => doc.data()).toList();
  }

  Future<void> purgeSeededHistory({
    required Iterable<String> recordIds,
    required Iterable<String> forecastMonths,
  }) async {
    final batch = _firestore.batch();
    for (final id in recordIds) {
      if (!RegExp(r'^seed_[0-9]{4}_(0[1-9]|1[0-2])$').hasMatch(id)) {
        throw ArgumentError.value(id, 'recordIds');
      }
      batch.delete(harvestRecords.doc(id));
      batch.delete(_firestore.collection('activityLogs').doc('harvest_$id'));
    }
    for (final month in forecastMonths) {
      _validateForecastMonth(month);
      batch.delete(forecasts.doc(month));
    }
    await batch.commit();
  }

  Stream<List<HarvestRecord>> watchHarvestRecords({int limit = 50}) =>
      harvestRecords
          .orderBy('periodMonth', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  CollectionReference<Map<String, dynamic>> get _forecastDocuments =>
      _firestore.collection('forecasts');

  CollectionReference<Forecast> get forecasts =>
      _forecastDocuments.withConverter<Forecast>(
        fromFirestore: Forecast.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<Forecast?> getForecast(String periodMonth) async {
    final snapshot = await forecasts.doc(periodMonth).get();
    return snapshot.data();
  }

  /// Applies a baseline to an existing month without changing staff data.
  /// A missing baseline takes precedence and requires no Firestore read.
  Future<ForecastBaselineUpdate> updateExistingForecastBaseline({
    required String periodMonth,
    required int? calculatedSupplyG,
  }) => _persistForecastBaseline(
    periodMonth: periodMonth,
    calculatedSupplyG: calculatedSupplyG,
    createIfMissing: false,
  );

  /// Creates or recalculates the forecast for one calendar month.
  Future<ForecastBaselineUpdate> saveCalculatedForecast({
    required String periodMonth,
    required int? calculatedSupplyG,
  }) => _persistForecastBaseline(
    periodMonth: periodMonth,
    calculatedSupplyG: calculatedSupplyG,
    createIfMissing: true,
  );

  Future<ForecastBaselineUpdate> _persistForecastBaseline({
    required String periodMonth,
    required int? calculatedSupplyG,
    required bool createIfMissing,
  }) async {
    _validateForecastMonth(periodMonth);
    if (calculatedSupplyG == null) {
      return ForecastBaselineUpdate.missingBaseline;
    }
    if (calculatedSupplyG < 0) {
      throw ArgumentError.value(
        calculatedSupplyG,
        'calculatedSupplyG',
        'Use zero or more grams.',
      );
    }

    final reference = forecasts.doc(periodMonth);
    return _firestore.runTransaction((transaction) async {
      final existing = (await transaction.get(reference)).data();
      if (existing == null) {
        if (!createIfMissing) return ForecastBaselineUpdate.missingDocument;
        transaction.set(_forecastDocuments.doc(periodMonth), {
          'calculatedSupplyG': calculatedSupplyG,
          'predictedSupplyG': calculatedSupplyG,
          'source': ForecastSource.calculated.wireValue,
          'generatedAt': FieldValue.serverTimestamp(),
        });
        return ForecastBaselineUpdate.created;
      }

      final patch = <String, int>{
        if (existing.calculatedSupplyG != calculatedSupplyG)
          'calculatedSupplyG': calculatedSupplyG,
        if (existing.source == ForecastSource.calculated &&
            existing.predictedSupplyG != calculatedSupplyG)
          'predictedSupplyG': calculatedSupplyG,
      };
      if (patch.isEmpty) return ForecastBaselineUpdate.unchanged;

      transaction.update(reference, patch);
      return ForecastBaselineUpdate.updated;
    });
  }

  /// Sets a manual prediction on an existing forecast. Rules authorize the admin.
  /// A null note clears the note from the previous adjustment.
  Future<void> setManualForecastPrediction({
    required String periodMonth,
    required int predictedSupplyG,
    String? adjustmentNote,
  }) async {
    _validateForecastMonth(periodMonth);
    if (predictedSupplyG < 0) {
      throw ArgumentError.value(
        predictedSupplyG,
        'predictedSupplyG',
        'Use zero or more grams.',
      );
    }
    if (adjustmentNote != null && adjustmentNote.length > 250) {
      throw ArgumentError(
        'The adjustment note must be at most 250 characters.',
      );
    }
    final uid = (_auth ?? FirebaseAuth.instanceFor(app: _firestore.app))
        .currentUser
        ?.uid;
    if (uid == null) throw StateError('Sign in to set a manual prediction.');

    final reference = forecasts.doc(periodMonth);
    await _firestore.runTransaction((transaction) async {
      final existing = (await transaction.get(reference)).data();
      if (existing == null) {
        throw StateError('No forecast exists for $periodMonth.');
      }

      transaction.update(reference, {
        'predictedSupplyG': predictedSupplyG,
        'source': ForecastSource.manual.wireValue,
        'adjustedBy': uid,
        'adjustmentNote': adjustmentNote,
      });
    });
  }

  static void _validateForecastMonth(String periodMonth) {
    if (periodMonth.length != 7 ||
        periodMonth.startsWith('0000') ||
        !RegExp(r'^[0-9]{4}-(0[1-9]|1[0-2])$').hasMatch(periodMonth)) {
      throw ArgumentError.value(periodMonth, 'periodMonth', 'Use YYYY-MM.');
    }
  }

  Stream<List<Forecast>> watchForecasts({int limit = 50}) => forecasts
      .orderBy(FieldPath.documentId, descending: true)
      .limit(limit)
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  CollectionReference<StockpileAlert> get stockpileAlerts => _firestore
      .collection('stockpileAlerts')
      .withConverter<StockpileAlert>(
        fromFirestore: StockpileAlert.fromFirestore,
        toFirestore: (value, _) => value.toFirestore(),
      );

  Future<StockpileAlert?> getStockpileAlert(String forecastId) async {
    final snapshot = await stockpileAlerts.doc(forecastId).get();
    return snapshot.data();
  }

  Stream<List<StockpileAlert>> watchRequisitionAlerts(String requisitionId) =>
      stockpileAlerts
          .where('requisitionId', isEqualTo: requisitionId)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Stream<List<StockpileAlert>> watchStockpileAlerts({int limit = 50}) =>
      stockpileAlerts
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots()
          .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  Future<void> setPlanningDemand(
    String month,
    int demandG,
    SeasonType season,
  ) async {
    if (!RegExp(r'^[1-9][0-9]{3}-(0[1-9]|1[0-2])$').hasMatch(month) ||
        demandG <= 0) {
      throw ArgumentError('Choose a forecast month and a positive demand.');
    }
    await forecasts.doc(month).update({
      'expectedDemandG': demandG,
      'seasonType': season.wireValue,
    });
  }

  Future<void> refreshStockpileAlerts(DateTime manilaTime) async {
    final month =
        '${manilaTime.year}-${manilaTime.month.toString().padLeft(2, '0')}';
    final candidates = await forecasts
        .where('seasonType', isEqualTo: SeasonType.lean.wireValue)
        .get();
    for (final candidate in candidates.docs) {
      if (candidate.id.compareTo(month) < 0 ||
          candidate.data().shortfallG <= 0) {
        continue;
      }
      final alert = _firestore.collection('stockpileAlerts').doc(candidate.id);
      await _firestore.runTransaction((transaction) async {
        if ((await transaction.get(alert)).exists) return;
        final forecast = (await transaction.get(candidate.reference)).data();
        if (forecast == null || forecast.shortfallG <= 0) return;
        transaction.set(alert, {
          'message': 'Lean-season supply shortfall for ${candidate.id}',
          'shortfallG': forecast.shortfallG,
          'status': StockpileAlertStatus.active.wireValue,
          'createdAt': FieldValue.serverTimestamp(),
        });
      });
    }
  }

  Future<void> updateStockpileAlert(StockpileAlert alert, String staffId) =>
      stockpileAlerts.doc(alert.forecastId).update(switch (alert.status) {
        StockpileAlertStatus.active => {
          'status': StockpileAlertStatus.acknowledged.wireValue,
          'acknowledgedBy': staffId,
          'acknowledgedAt': FieldValue.serverTimestamp(),
        },
        StockpileAlertStatus.acknowledged => {
          'status': StockpileAlertStatus.resolved.wireValue,
          'resolvedBy': staffId,
          'resolvedAt': FieldValue.serverTimestamp(),
        },
        StockpileAlertStatus.resolved => throw StateError('Alert is resolved.'),
      });
}
