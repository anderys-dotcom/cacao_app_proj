import 'package:cacao_app_prototype/data/forecasting_repository.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/forecast.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

const _month = '2027-01';
const _path = 'forecasts/$_month';
final _timestamp = Timestamp.fromDate(DateTime.utc(2026, 12));

Map<String, dynamic> _existingForecast() => {
  'calculatedSupplyG': 840000,
  'predictedSupplyG': 840000,
  'source': 'calculated',
  'expectedDemandG': 1050000,
  'actualSupplyG': 0,
  'seasonType': 'lean',
  'generatedAt': _timestamp,
  'legacyNote': 'Keep fields outside the Dart model, too.',
};

const _manualEdit = {
  'predictedSupplyG': 960000,
  'source': 'manual',
  'adjustedBy': 'manager-uid',
  'adjustmentNote': 'Confirmed with suppliers.',
  'seasonType': 'peak',
};

void main() {
  late _TestFirestore firestore;
  late ForecastingRepository repository;

  setUp(() {
    firestore = _TestFirestore();
    repository = ForecastingRepository(
      firestore,
      auth: _TestAuth(_TestUser('admin-uid')),
    );
  });

  Future<ForecastBaselineUpdate> update(int? grams) =>
      repository.updateExistingForecastBaseline(
        periodMonth: _month,
        calculatedSupplyG: grams,
      );

  Future<ForecastBaselineUpdate> save(int? grams) => repository
      .saveCalculatedForecast(periodMonth: _month, calculatedSupplyG: grams);

  test('reads legacy demand and season without changing their wire values', () {
    final forecast = Forecast.fromFirestore(
      _TestSnapshot(_month, _existingForecast()),
    );
    expect(forecast.periodMonth, _month);
    expect(forecast.expectedDemandG, 1050000);
    expect(forecast.seasonType, SeasonType.lean);
    expect(forecast.toFirestore()['expectedDemandG'], 1050000);
    expect(forecast.toFirestore()['seasonType'], 'lean');
  });

  test('reads absent and null demand and season as unknown', () {
    final absent = _existingForecast()
      ..remove('expectedDemandG')
      ..remove('seasonType');
    for (final data in [
      absent,
      {...absent, 'expectedDemandG': null, 'seasonType': null},
    ]) {
      final forecast = Forecast.fromFirestore(_TestSnapshot(_month, data));
      expect(forecast.expectedDemandG, isNull);
      expect(forecast.seasonType, isNull);
      expect(forecast.toFirestore()['expectedDemandG'], isNull);
      expect(forecast.toFirestore()['seasonType'], isNull);
    }
  });

  test('creates one document per month, with zero accepted and missing history skipped', () async {
    expect(await save(null), ForecastBaselineUpdate.missingBaseline);
    expect(firestore.documents, isEmpty);
    expect(firestore.reads, isEmpty);

    expect(await save(0), ForecastBaselineUpdate.created);
    expect(await save(0), ForecastBaselineUpdate.unchanged);
    expect(firestore.documents.keys, [_path]);
    expect(firestore.creates, [_path]);
    expect(firestore.committedPatches, isEmpty);
    expect(firestore.documents[_path], {
      'calculatedSupplyG': 0,
      'predictedSupplyG': 0,
      'source': 'calculated',
      'generatedAt': _timestamp,
    });
    expect(await save(900000), ForecastBaselineUpdate.updated);
    expect(firestore.creates, [_path]);
    expect(firestore.documents[_path]!['generatedAt'], _timestamp);
  });

  test('records a manual zero with the signed-in UID and preserves it on recalculation', () async {
    final original = _existingForecast();
    firestore.documents[_path] = {...original};
    await repository.setManualForecastPrediction(
      periodMonth: _month,
      predictedSupplyG: 0,
      adjustmentNote: 'Confirmed by staff.',
    );
    expect(firestore.documents[_path], {
      ...original,
      'predictedSupplyG': 0,
      'source': 'manual',
      'adjustedBy': 'admin-uid',
      'adjustmentNote': 'Confirmed by staff.',
    });

    expect(await save(900000), ForecastBaselineUpdate.updated);
    expect(firestore.committedPatches.last, {'calculatedSupplyG': 900000});
    expect(firestore.documents[_path]!['predictedSupplyG'], 0);
  });

  test(
    'manual prediction requires a session and an existing forecast',
    () async {
      final signedOut = ForecastingRepository(firestore, auth: _TestAuth(null));
      await expectLater(
        signedOut.setManualForecastPrediction(
          periodMonth: _month,
          predictedSupplyG: 0,
        ),
        throwsStateError,
      );
      expect(firestore.reads, isEmpty);
      await expectLater(
        repository.setManualForecastPrediction(
          periodMonth: _month,
          predictedSupplyG: 0,
        ),
        throwsStateError,
      );
      expect(firestore.documents, isEmpty);
    },
  );

  test(
    'reuses the forecast when another writer creates it during a retry',
    () async {
      final concurrent = {..._existingForecast(), ..._manualEdit};
      firestore.editBeforeRetry = () =>
          firestore.documents[_path] = {...concurrent};
      expect(await save(900000), ForecastBaselineUpdate.updated);
      expect(firestore.creates, isEmpty);
      expect(firestore.documents[_path], {
        ...concurrent,
        'calculatedSupplyG': 900000,
      });
    },
  );

  test('updates only the two supply fields on a calculated forecast', () async {
    final original = _existingForecast();
    firestore.documents[_path] = {...original};

    expect(await update(900000), ForecastBaselineUpdate.updated);
    expect(firestore.committedPatches, [
      {'calculatedSupplyG': 900000, 'predictedSupplyG': 900000},
    ]);
    expect(firestore.documents[_path], {
      ...original,
      'calculatedSupplyG': 900000,
      'predictedSupplyG': 900000,
    });

    expect(await update(900000), ForecastBaselineUpdate.unchanged);
    expect(firestore.committedPatches, hasLength(1));
  });

  test(
    'only changes prediction when the baseline is already current',
    () async {
      firestore.documents[_path] = {
        ..._existingForecast(),
        'calculatedSupplyG': 900000,
      };

      expect(await update(900000), ForecastBaselineUpdate.updated);
      expect(firestore.committedPatches, [
        {'predictedSupplyG': 900000},
      ]);
    },
  );

  test(
    'preserves a manual forecast and skips a repeat with the same baseline',
    () async {
      final original = {..._existingForecast(), ..._manualEdit};
      firestore.documents[_path] = {...original};

      expect(await update(900000), ForecastBaselineUpdate.updated);
      expect(firestore.documents[_path], {
        ...original,
        'calculatedSupplyG': 900000,
      });
      expect(await update(900000), ForecastBaselineUpdate.unchanged);
      expect(firestore.committedPatches, [
        {'calculatedSupplyG': 900000},
      ]);
    },
  );

  test('reports a missing document without creating it', () async {
    expect(await update(900000), ForecastBaselineUpdate.missingDocument);
    expect(firestore.reads, [_path]);
    expect(firestore.documents, isEmpty);
    expect(firestore.committedPatches, isEmpty);
  });

  test('skips a missing baseline but writes a measured zero', () async {
    final original = _existingForecast()..remove('calculatedSupplyG');
    firestore.documents[_path] = {...original};

    expect(await update(null), ForecastBaselineUpdate.missingBaseline);
    expect(firestore.reads, isEmpty);
    expect(firestore.documents[_path], original);

    expect(await update(0), ForecastBaselineUpdate.updated);
    expect(firestore.committedPatches, [
      {'calculatedSupplyG': 0, 'predictedSupplyG': 0},
    ]);
  });

  test(
    'rebuilds the patch when a retry sees a concurrent manual edit',
    () async {
      final original = _existingForecast();
      firestore.documents[_path] = {...original};
      firestore.editBeforeRetry = () =>
          firestore.documents[_path]!.addAll(_manualEdit);

      expect(await update(900000), ForecastBaselineUpdate.updated);
      expect(firestore.reads, [_path, _path]);
      expect(firestore.attemptedPatches, [
        {'calculatedSupplyG': 900000, 'predictedSupplyG': 900000},
        {'calculatedSupplyG': 900000},
      ]);
      expect(firestore.committedPatches, [
        {'calculatedSupplyG': 900000},
      ]);
      expect(firestore.documents[_path], {
        ...original,
        ..._manualEdit,
        'calculatedSupplyG': 900000,
      });
    },
  );
}

class _TestFirestore extends Fake implements FirebaseFirestore {
  final documents = <String, Map<String, dynamic>>{};
  final reads = <String>[];
  final attemptedPatches = <Map<String, dynamic>>[];
  final committedPatches = <Map<String, dynamic>>[];
  final creates = <String>[];
  void Function()? editBeforeRetry;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      _TestCollection(path, (snapshot) => snapshot.data()!);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    var attempt = _TestTransaction(this);
    var result = await transactionHandler(attempt);
    if (editBeforeRetry case final edit?) {
      editBeforeRetry = null;
      edit();
      attempt = _TestTransaction(this);
      result = await transactionHandler(attempt);
    }
    if (attempt.write case (final path, final patch)) {
      documents[path]!.addAll(patch);
      committedPatches.add(patch);
    }
    if (attempt.create case (final path, final data)) {
      expect(documents.containsKey(path), isFalse);
      expect(data['generatedAt'], isA<FieldValue>());
      documents[path] = {...data, 'generatedAt': _timestamp};
      creates.add(path);
    }
    return result;
  }
}

class _TestTransaction extends Fake implements Transaction {
  _TestTransaction(this.firestore);

  final _TestFirestore firestore;
  (String, Map<String, dynamic>)? write;
  (String, Map<String, dynamic>)? create;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) async {
    final reference = documentReference as _TestDocument<T>;
    firestore.reads.add(reference.path);
    final data = firestore.documents[reference.path];
    return _TestSnapshot(
      reference.id,
      data == null ? null : reference.decode(_TestSnapshot(reference.id, data)),
    );
  }

  @override
  Transaction update(DocumentReference reference, Map<Object, Object?> data) {
    final patch = Map<String, dynamic>.from(data);
    firestore.attemptedPatches.add(patch);
    write = (reference.path, patch);
    return this;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> reference,
    T data, [
    SetOptions? options,
  ]) {
    create = (reference.path, data as Map<String, dynamic>);
    return this;
  }
}

class _TestAuth extends Fake implements FirebaseAuth {
  _TestAuth(this.currentUser);

  @override
  final User? currentUser;
}

class _TestUser extends Fake implements User {
  _TestUser(this.uid);

  @override
  final String uid;
}

// These local doubles model only the Firestore interfaces used by the repository.
// ignore: subtype_of_sealed_class
class _TestCollection<T extends Object?> extends Fake
    implements CollectionReference<T> {
  _TestCollection(this.path, this.decode);

  @override
  final String path;
  final T Function(DocumentSnapshot<Map<String, dynamic>>) decode;

  @override
  CollectionReference<R> withConverter<R extends Object?>({
    required FromFirestore<R> fromFirestore,
    required ToFirestore<R> toFirestore,
  }) => _TestCollection(path, (snapshot) => fromFirestore(snapshot, null));

  @override
  DocumentReference<T> doc([String? path]) =>
      _TestDocument('${this.path}/$path', decode);
}

// ignore: subtype_of_sealed_class
class _TestDocument<T extends Object?> extends Fake
    implements DocumentReference<T> {
  _TestDocument(this.path, this.decode);

  @override
  final String path;
  final T Function(DocumentSnapshot<Map<String, dynamic>>) decode;

  @override
  String get id => path.split('/').last;
}

// ignore: subtype_of_sealed_class
class _TestSnapshot<T extends Object?> extends Fake
    implements DocumentSnapshot<T> {
  _TestSnapshot(this.id, this.value);

  @override
  final String id;
  final T? value;

  @override
  T? data() => value;
}
