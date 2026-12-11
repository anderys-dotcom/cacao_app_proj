import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../data/forecasting_repository.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/harvest_record.dart';
import '../domain/harvest_forecast_calculator.dart';

/// Available only on a debug build connected to the isolated Firebase emulator.
class HarvestHistoryTools {
  HarvestHistoryTools(this.firestore, this.auth)
    : repository = ForecastingRepository(firestore, auth: auth);

  final FirebaseFirestore firestore;
  final FirebaseAuth auth;
  final ForecastingRepository repository;
  static const _storage = FlutterSecureStorage();
  String get _manifestKey =>
      'harvest_seed_${firestore.app.options.projectId}_${auth.currentUser!.uid}';

  void _check() {
    if (!kDebugMode ||
        !firestore.app.options.projectId.startsWith('demo-cacao-')) {
      throw StateError('Harvest history tools require a debug emulator build.');
    }
    if (auth.currentUser == null) {
      throw StateError('Sign in as emulator staff.');
    }
  }

  static const _baseKg = [
    108.0,
    92.0,
    64.0,
    34.0,
    30.0,
    48.0,
    79.0,
    85.0,
    58.0,
    68.0,
    111.0,
    119.0,
  ];

  static List<HarvestRecord> records(String uid) {
    final result = <HarvestRecord>[];
    for (var year = 2024; year <= 2026; year++) {
      for (var month = 1; month <= (year == 2026 ? 11 : 12); month++) {
        final random = math.Random(3917 + year * 17 + month * 97);
        final noise = .88 + random.nextDouble() * .24;
        final kg =
            ((_baseKg[month - 1] * math.pow(1.075, year - 2024) * noise * 10)
                        .round() /
                    10)
                .clamp(25.0, 129.9);
        final stamp = DateTime.utc(
          year,
          month + 1,
          1 + random.nextInt(4),
          1 + random.nextInt(8),
          random.nextInt(60),
        );
        result.add(
          HarvestRecord(
            id: 'seed_${year}_${month.toString().padLeft(2, '0')}',
            periodMonth: '$year-${month.toString().padLeft(2, '0')}',
            supplierId: null,
            weightG: (kg * 1000).round(),
            recordedBy: uid,
            recordedAt: Timestamp.fromDate(stamp),
          ),
        );
      }
    }
    return result;
  }

  Future<List<HarvestForecast>> seedHarvestHistory() async {
    _check();
    final uid = auth.currentUser!.uid;
    final expected = records(uid);
    final existing = await repository.getHarvestHistory();
    if (existing.any((record) => !record.id.startsWith('seed_'))) {
      throw StateError('Use an empty emulator harvest dataset.');
    }
    final manifest = await _storage.read(key: _manifestKey);
    if (manifest == null) {
      if (existing.isNotEmpty) {
        throw StateError(
          'Existing harvest records were not loaded by this device.',
        );
      }
      for (final month in const ['2027-01', '2027-02', '2027-03']) {
        if (await repository.getForecast(month) != null) {
          throw StateError('Use an empty emulator forecast dataset.');
        }
      }
      await _storage.write(key: _manifestKey, value: '2024-01/2026-11');
    } else if (manifest != '2024-01/2026-11') {
      throw StateError('Unrecognized harvest history marker.');
    }
    for (final record in expected) {
      await repository.createHarvestRecord(record);
    }
    final calculations = calculateHarvestForecast(
      history: expected.map(
        (r) => (periodMonth: r.periodMonth, weightG: r.weightG),
      ),
      referenceMonth: '2026-12',
    );
    for (final forecast in calculations) {
      await repository.saveCalculatedForecast(
        periodMonth: forecast.periodMonth,
        calculatedSupplyG: forecast.calculatedSupplyG,
      );
    }
    final january = calculations[0].calculatedSupplyG!;
    final february = calculations[1].calculatedSupplyG!;
    await repository.setManualForecastPrediction(
      periodMonth: '2027-01',
      predictedSupplyG: january + 5500,
      adjustmentNote: 'Updated after the latest harvest review.',
    );
    await repository.setManualForecastPrediction(
      periodMonth: '2027-02',
      predictedSupplyG: february - 3500,
      adjustmentNote: 'Adjusted for current field conditions.',
    );
    await repository.setPlanningDemand(
      '2027-01',
      january + 25500,
      SeasonType.normal,
    );
    await repository.setPlanningDemand(
      '2027-02',
      february - 13500,
      SeasonType.normal,
    );
    return calculations;
  }

  Future<void> purgeHarvestHistory() async {
    _check();
    if (await _storage.read(key: _manifestKey) != '2024-01/2026-11') {
      throw StateError('No harvest history was loaded by this device.');
    }
    final expected = records(auth.currentUser!.uid);
    for (final record in expected) {
      final current = await repository.getHarvestRecord(record.id);
      if (current != null &&
          (current.periodMonth != record.periodMonth ||
              current.weightG != record.weightG ||
              current.recordedBy != record.recordedBy ||
              current.recordedAt != record.recordedAt)) {
        throw StateError('A loaded harvest has changed.');
      }
    }
    final calculations = calculateHarvestForecast(
      history: expected.map(
        (r) => (periodMonth: r.periodMonth, weightG: r.weightG),
      ),
      referenceMonth: '2026-12',
    );
    for (final (index, calculation) in calculations.indexed) {
      final forecast = await repository.getForecast(calculation.periodMonth);
      if (forecast == null) continue;
      final expectedSupply =
          calculation.calculatedSupplyG! +
          (index == 0
              ? 5500
              : index == 1
              ? -3500
              : 0);
      final isCalculatedStep =
          forecast.source == ForecastSource.calculated &&
          forecast.predictedSupplyG == calculation.calculatedSupplyG &&
          forecast.expectedDemandG == null;
      final isEditedStep =
          index < 2 &&
          forecast.source == ForecastSource.manual &&
          forecast.predictedSupplyG == expectedSupply &&
          (forecast.expectedDemandG == null ||
              forecast.expectedDemandG ==
                  (index == 0
                      ? calculation.calculatedSupplyG! + 25500
                      : calculation.calculatedSupplyG! - 13500));
      if (forecast.calculatedSupplyG != calculation.calculatedSupplyG ||
          !(isCalculatedStep || isEditedStep)) {
        throw StateError('A loaded forecast has changed.');
      }
    }
    final ids = expected.map((r) => r.id);
    await repository.purgeSeededHistory(
      recordIds: ids,
      forecastMonths: const ['2027-01', '2027-02', '2027-03'],
    );
    await _storage.delete(key: _manifestKey);
  }
}
