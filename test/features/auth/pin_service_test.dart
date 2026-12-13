import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/core/security/pin_service.dart';

class MemoryPinService extends PinService {
  PinRecord? saved;
  @override Future<void> save(PinRecord record) async { saved = record; }
  @override Future<PinRecord?> read() async => saved;
  @override Future<void> clear() async { saved = null; }
}

void main() {
  test('PINs retain leading zeroes and use a salted verifier', () async {
    final service = MemoryPinService();
    final four = await service.create('staff-a', '0123', 1000);
    expect(four.hash, isNot('0123'));
    expect(await service.verify(four, '0123'), isTrue);
    expect(await service.verify(four, '123'), isFalse);
    expect(await service.verify(four, '0124'), isFalse);
    final six = await service.create('staff-a', '001234', 1000);
    expect(six.salt, isNot(four.salt));
    expect(await service.verify(six, '001234'), isTrue);
    expect(await service.verify(six, '0123'), isFalse);
    expect(() => PinRecord.fromJson({...six.toJson(), 'length': 5}), throwsFormatException);
  });
}
