import 'dart:convert';

import 'package:cacao_app_prototype/core/security/pin_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _Storage extends Fake implements FlutterSecureStorage {
  final values = <String, String>{};

  @override
  Future<String?> read({
    required String key,
    dynamic iOptions,
    dynamic aOptions,
    dynamic lOptions,
    dynamic webOptions,
    dynamic mOptions,
    dynamic wOptions,
  }) async => values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    dynamic iOptions,
    dynamic aOptions,
    dynamic lOptions,
    dynamic webOptions,
    dynamic mOptions,
    dynamic wOptions,
  }) async {
    if (value != null) values[key] = value;
  }

  @override
  Future<void> delete({
    required String key,
    dynamic iOptions,
    dynamic aOptions,
    dynamic lOptions,
    dynamic webOptions,
    dynamic mOptions,
    dynamic wOptions,
  }) async {
    values.remove(key);
  }
}

PinRecord _record(String uid) => PinRecord(
  uid: uid,
  salt: base64Encode(List<int>.filled(16, 0)),
  hash: base64Encode(List<int>.filled(32, 0)),
  length: 4,
  authTime: 1,
  highestTime: 1,
);

void main() {
  test(
    'PINs remain scoped to their account after another account signs in',
    () async {
      final pins = PinService(storage: _Storage());
      await pins.save(_record('staff-a'));
      await pins.save(_record('staff-b'));

      expect((await pins.readFor('staff-a'))?.uid, 'staff-a');
      expect((await pins.readFor('staff-b'))?.uid, 'staff-b');
      expect(await pins.readFor('staff-c'), isNull);
    },
  );

  test(
    'the existing single PIN record migrates to its owning account',
    () async {
      final storage = _Storage();
      storage.values[PinService.key] = jsonEncode(_record('staff-a').toJson());
      final pins = PinService(storage: storage);

      expect((await pins.readFor('staff-a'))?.uid, 'staff-a');
      await pins.clear();
      expect((await pins.readFor('staff-a'))?.uid, 'staff-a');
      expect(await pins.readFor('staff-b'), isNull);
    },
  );
}
