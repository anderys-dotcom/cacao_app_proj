import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PinRecord {
  PinRecord({
    required this.uid,
    required this.salt,
    required this.hash,
    required this.length,
    required this.authTime,
    required this.highestTime,
    this.attempts = 0,
    this.bootCount,
    this.elapsedSeconds,
  });
  final String uid, salt, hash;
  final int length, authTime, highestTime, attempts;
  final int? bootCount, elapsedSeconds;

  PinRecord copyWith({
    int? authTime,
    int? highestTime,
    int? attempts,
    int? bootCount,
    int? elapsedSeconds,
  }) => PinRecord(
    uid: uid,
    salt: salt,
    hash: hash,
    length: length,
    authTime: authTime ?? this.authTime,
    highestTime: highestTime ?? this.highestTime,
    attempts: attempts ?? this.attempts,
    bootCount: bootCount ?? this.bootCount,
    elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
  );
  Map<String, dynamic> toJson() => {
    'version': 1,
    'uid': uid,
    'salt': salt,
    'hash': hash,
    'length': length,
    'authTime': authTime,
    'highestTime': highestTime,
    'attempts': attempts,
    'bootCount': bootCount,
    'elapsedSeconds': elapsedSeconds,
  };
  static PinRecord fromJson(Map<String, dynamic> data) {
    if (data['version'] != 1 ||
        data['length'] != 4 && data['length'] != 6 ||
        data['attempts'] is! int ||
        data['authTime'] is! int ||
        data['highestTime'] is! int) {
      throw const FormatException('Invalid PIN record');
    }
    final record = PinRecord(
      uid: data['uid'] as String,
      salt: data['salt'] as String,
      hash: data['hash'] as String,
      length: data['length'] as int,
      authTime: data['authTime'] as int,
      highestTime: data['highestTime'] as int,
      attempts: data['attempts'] as int,
      bootCount: data['bootCount'] as int?,
      elapsedSeconds: data['elapsedSeconds'] as int?,
    );
    if (base64Decode(record.salt).length != 16 ||
        base64Decode(record.hash).length != 32) {
      throw const FormatException('Invalid PIN verifier');
    }
    return record;
  }
}

Future<List<int>> _derivePin(List<Object> args) async {
  final algorithm = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: 600000,
    bits: 256,
  );
  final key = await algorithm.deriveKey(
    secretKey: SecretKey(utf8.encode(args[0] as String)),
    nonce: args[1] as List<int>,
  );
  return key.extractBytes();
}

class PinService {
  PinService({FlutterSecureStorage? storage})
    : storage = storage ?? const FlutterSecureStorage();
  static const key = 'staff_pin_v1';
  final FlutterSecureStorage storage;

  String _keyFor(String uid) => '${key}_$uid';

  Future<PinRecord?> readFor(String uid) async {
    final value = await storage.read(key: _keyFor(uid));
    if (value != null) {
      return PinRecord.fromJson(jsonDecode(value) as Map<String, dynamic>);
    }
    final legacy = await read();
    if (legacy?.uid != uid) return null;
    await storage.write(key: _keyFor(uid), value: jsonEncode(legacy!.toJson()));
    return legacy;
  }

  Future<PinRecord?> read() async {
    final value = await storage.read(key: key);
    return value == null
        ? null
        : PinRecord.fromJson(jsonDecode(value) as Map<String, dynamic>);
  }

  Future<void> save(PinRecord record) async {
    final value = jsonEncode(record.toJson());
    await storage.write(key: _keyFor(record.uid), value: value);
  }

  Future<void> clear() => storage.delete(key: key);
  Future<void> clearFor(String uid) => storage.delete(key: _keyFor(uid));

  Future<PinRecord> create(String uid, String pin, int authTime) async {
    final record = await createVerifier(uid, pin, authTime);
    await save(record);
    return record;
  }

  Future<PinRecord> createVerifier(String uid, String pin, int authTime) async {
    if ((pin.length != 4 && pin.length != 6) ||
        !RegExp(r'^\d+$').hasMatch(pin)) {
      throw const FormatException('Use 4 or 6 digits');
    }
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    final hash = await Isolate.run(() => _derivePin([pin, salt]));
    final record = PinRecord(
      uid: uid,
      salt: base64Encode(salt),
      hash: base64Encode(hash),
      length: pin.length,
      authTime: authTime,
      highestTime: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
    );
    return record;
  }

  Future<bool> verify(PinRecord record, String pin) async {
    if (pin.length != record.length || !RegExp(r'^\d+$').hasMatch(pin)) {
      return false;
    }
    final hash = await Isolate.run(
      () => _derivePin([pin, base64Decode(record.salt)]),
    );
    final expected = base64Decode(record.hash);
    var difference = 0;
    for (var i = 0; i < expected.length; i++) {
      difference |= expected[i] ^ hash[i];
    }
    return difference == 0;
  }
}
