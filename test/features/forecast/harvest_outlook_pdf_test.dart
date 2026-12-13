import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/features/forecast/presentation/harvest_outlook_pdf.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('exports a populated outlook', () async {
    final bytes = await harvestOutlookPdf(
      referenceMonth: 'December 2026',
      months: const [
        HarvestPdfMonth(
          month: 'January 2027',
          supplyG: 92000,
          confidence: 'High',
          edited: true,
          demandG: 105000,
        ),
        HarvestPdfMonth(
          month: 'February 2027',
          supplyG: 75000,
          confidence: 'Medium',
          edited: false,
        ),
        HarvestPdfMonth(
          month: 'March 2027',
          supplyG: null,
          confidence: 'Low',
          edited: false,
        ),
      ],
    );
    expect(bytes, isNotEmpty);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
