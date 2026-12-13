import 'package:cacao_app_prototype/features/inventory/wet_locations.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('old and new box labels map to the same physical location', () {
    expect(fermentationBoxNumber('1'), '1');
    expect(fermentationBoxNumber('Box 1'), '1');
    expect(fermentationBoxNumber('Fermentation Box 2'), '2');
    expect(fermentationBoxLabel('Box 1'), 'Fermentation Box 1');
    expect(fermentationBoxLabel('EX-box2'), 'Fermentation Box 2');
    expect(fermentationBoxLabel('Box 3'), 'Fermentation Box 3');
    expect(fermentationBoxLabel('unrecognized'), 'Fermentation box');
    expect(fermentationBoxNumber('EX-box1'), isNull);
  });
}
