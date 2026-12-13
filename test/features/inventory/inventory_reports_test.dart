import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/features/inventory/inventory_reports.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Excel report has a frozen header and numeric quantities', () {
    const report = InventoryReport('Monthly count report', '2026-12',
      ['Item', 'Expected', 'Counted'], [
        ['Fermented beans', 6.25, 6.0],
      ], signature: true);
    final bytes = inventoryReportExcel(report);
    expect(bytes, isNotEmpty);
    final reopened = Excel.decodeBytes(bytes);
    final sheet = reopened['Monthly count report'];
    expect(sheet.frozenRows, 1);
    expect(sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).value,
      TextCellValue('Item'));
    expect(sheet.cell(CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: 1)).value,
      DoubleCellValue(6.25));
  });

  test('Manila as-of cutoff is exclusive midnight on the following day', () {
    expect(manilaDayEndUtc(DateTime(2026, 12, 11)),
      DateTime.utc(2026, 12, 11, 16));
  });

  testWidgets('PDF report produces a printable document', (tester) async {
    const report = InventoryReport('Stock summary', 'As of 2026-12-11',
      ['Item', 'Quantity'], [['Fermented beans', 6.25]]);
    final bytes = await inventoryReportPdf(report, 'San Pedro Cacao Co-op');
    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  testWidgets('PDF report also handles an empty period', (tester) async {
    const report = InventoryReport('Receiving discrepancies', '2026-12-01 to 2026-12-11',
      ['Date', 'Supplier', 'Difference'], []);
    final bytes = await inventoryReportPdf(report, 'San Pedro Cacao Co-op');
    expect(bytes.length, greaterThan(500));
  });
}
