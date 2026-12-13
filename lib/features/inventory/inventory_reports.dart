import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:excel_community/excel_community.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum InventoryReportKind { monthlyCount, stockSummary, receivingDiscrepancies }

class InventoryReport {
  const InventoryReport(
    this.title,
    this.period,
    this.headers,
    this.rows, {
    this.signature = false,
  });
  final String title;
  final String period;
  final List<String> headers;
  final List<List<Object?>> rows;
  final bool signature;
}

String reportDay(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

DateTime manilaDayEndUtc(DateTime date) => DateTime.utc(
  date.year,
  date.month,
  date.day + 1,
).subtract(const Duration(hours: 8));

class InventoryReportLoader {
  const InventoryReportLoader(this.db);
  final FirebaseFirestore db;

  Future<Object> _costValue(
    String itemId,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> movements,
  ) async {
    final lots = <({int grams, int? centavosPerUnit, int divisor})>[];
    final receiptPrices = <String, ({int price, int divisor})?>{};
    for (final movement in movements) {
      final data = movement.data();
      if (data['itemId'] != itemId) continue;
      final quantity = data['quantity'] as int? ?? 0;
      if (data['type'] == 'in') {
        final path = data['receiptPath'] as String?;
        if (path != null && !receiptPrices.containsKey(path)) {
          final receipt = await db
              .doc(path)
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 20));
          final price = receipt.data()?['unitPrice'] as int?;
          receiptPrices[path] = price == null
              ? null
              : (
                  price: price,
                  divisor: receipt.data()?['pricingUnit'] == 'kg' ? 1000 : 1,
                );
        }
        final cost = path == null ? null : receiptPrices[path];
        lots.add((
          grams: quantity,
          centavosPerUnit: cost?.price,
          divisor: cost?.divisor ?? 1,
        ));
      } else {
        var remaining = quantity;
        while (remaining > 0 && lots.isNotEmpty) {
          final first = lots.first;
          final taken = remaining < first.grams ? remaining : first.grams;
          remaining -= taken;
          if (taken == first.grams) {
            lots.removeAt(0);
          } else {
            lots[0] = (
              grams: first.grams - taken,
              centavosPerUnit: first.centavosPerUnit,
              divisor: first.divisor,
            );
          }
        }
        if (remaining > 0) return 'Cost unavailable';
      }
    }
    if (lots.any((lot) => lot.centavosPerUnit == null)) {
      return 'Cost unavailable';
    }
    final cents = lots.fold<double>(
      0,
      (total, lot) => total + lot.grams * lot.centavosPerUnit! / lot.divisor,
    );
    return double.parse((cents / 100).toStringAsFixed(2));
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _all(
    Query<Map<String, dynamic>> query,
  ) async {
    final result = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    QueryDocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      final page =
          await (cursor == null
                  ? query.limit(100)
                  : query.startAfterDocument(cursor).limit(100))
              .get(const GetOptions(source: Source.server))
              .timeout(const Duration(seconds: 20));
      result.addAll(page.docs);
      if (page.docs.length < 100) return result;
      cursor = page.docs.last;
    }
  }

  Future<InventoryReport> load(
    InventoryReportKind kind,
    DateTime start,
    DateTime end,
  ) async {
    if (end.isBefore(start)) throw ArgumentError('Choose a valid date range.');
    final items = await _all(
      db.collection('inventoryItems').orderBy(FieldPath.documentId),
    );
    final names = {
      for (final doc in items) doc.id: doc.data()['name'] as String? ?? doc.id,
    };
    if (kind == InventoryReportKind.monthlyCount) {
      final monthStart = DateTime.utc(
        start.year,
        start.month,
      ).subtract(const Duration(hours: 8));
      final monthEnd = DateTime.utc(
        start.year,
        start.month + 1,
      ).subtract(const Duration(hours: 8));
      final counts = await _all(
        db
            .collection('stockCounts')
            .where(
              'countedAt',
              isGreaterThanOrEqualTo: Timestamp.fromDate(monthStart),
            )
            .where('countedAt', isLessThan: Timestamp.fromDate(monthEnd))
            .orderBy('countedAt'),
      );
      final rows = <List<Object?>>[];
      var totalExpectedG = 0,
          totalCountedG = 0,
          totalExpectedPcs = 0,
          totalCountedPcs = 0;
      final units = {
        for (final doc in items) doc.id: doc.data()['unit'] as String? ?? 'pcs',
      };
      for (final count in counts) {
        final data = count.data();
        final id = data['itemId'] as String;
        final unit = units[id] ?? 'pcs';
        final expected = data['systemQuantity'] as int;
        final counted = data['countedQuantity'] as int;
        if (unit == 'g') {
          totalExpectedG += expected;
          totalCountedG += counted;
        } else {
          totalExpectedPcs += expected;
          totalCountedPcs += counted;
        }
        rows.add([
          names[id] ?? id,
          unit == 'g' ? expected / 1000 : expected,
          unit == 'g' ? counted / 1000 : counted,
          unit == 'g' ? (counted - expected) / 1000 : counted - expected,
          unit == 'g' ? 'kg' : 'pcs',
          data['investigationNote'] ?? '',
          data['userId'] ?? '',
          (data['countedAt'] as Timestamp)
              .toDate()
              .toLocal()
              .toString()
              .substring(0, 16),
        ]);
      }
      if (rows.isNotEmpty) {
        rows.add([
          'Total kg',
          totalExpectedG / 1000,
          totalCountedG / 1000,
          (totalCountedG - totalExpectedG) / 1000,
          'kg',
          '',
          '',
          '',
        ]);
        rows.add([
          'Total pcs',
          totalExpectedPcs,
          totalCountedPcs,
          totalCountedPcs - totalExpectedPcs,
          'pcs',
          '',
          '',
          '',
        ]);
      }
      return InventoryReport(
        'Monthly count report',
        '${start.year}-${start.month.toString().padLeft(2, '0')}',
        [
          'Item',
          'Expected',
          'Counted',
          'Difference',
          'Unit',
          'Reason',
          'Counted by',
          'When',
        ],
        rows,
        signature: true,
      );
    }
    if (kind == InventoryReportKind.stockSummary) {
      final cutoff = manilaDayEndUtc(end);
      final movements = await _all(
        db
            .collection('stockMovements')
            .where('createdAt', isLessThan: Timestamp.fromDate(cutoff))
            .orderBy('createdAt'),
      );
      final balances = <String, int>{};
      final movementsByItem =
          <String, List<QueryDocumentSnapshot<Map<String, dynamic>>>>{};
      for (final movement in movements) {
        final data = movement.data();
        final id = data['itemId'] as String?;
        if (id == null) continue;
        movementsByItem.putIfAbsent(id, () => []).add(movement);
        final quantity = data['quantity'] as int? ?? 0;
        balances[id] =
            (balances[id] ?? 0) + (data['type'] == 'in' ? quantity : -quantity);
      }
      final rows = <List<Object?>>[];
      for (final category in ['bean', 'tablea', 'packaging']) {
        for (final item in items.where(
          (doc) => doc.data()['category'] == category,
        )) {
          final data = item.data();
          final balance = balances[item.id];
          final unit = data['unit'] as String? ?? 'pcs';
          final reorder = data['reorderLevel'] as int? ?? 0;
          rows.add([
            category == 'bean'
                ? 'Beans'
                : category == 'tablea'
                ? 'Tablea'
                : 'Packaging',
            names[item.id],
            balance == null
                ? 'History unavailable'
                : unit == 'g'
                ? balance / 1000
                : balance,
            unit == 'g' ? 'kg' : 'pcs',
            balance == null
                ? 'Unknown'
                : balance <= 0
                ? 'Out'
                : balance <= reorder
                ? 'Low'
                : 'OK',
            balance == null
                ? 'Cost unavailable'
                : await _costValue(item.id, movementsByItem[item.id] ?? const []),
          ]);
        }
      }
      return InventoryReport('Stock summary', 'As of ${reportDay(end)}', [
        'Group',
        'Item',
        'Quantity',
        'Unit',
        'Status',
        'Cost value',
      ], rows);
    }
    final requisitions = await _all(
      db.collection('requisitions').orderBy(FieldPath.documentId),
    );
    final rows = <List<Object?>>[];
    for (final req in requisitions) {
      final assignments = await _all(
        req.reference.collection('assignments').orderBy(FieldPath.documentId),
      );
      for (final assignment in assignments) {
        final receipts = await _all(
          assignment.reference
              .collection('receipts')
              .orderBy(FieldPath.documentId),
        );
        for (final receipt in receipts) {
          final data = receipt.data();
          final arrivals = await _all(
            receipt.reference
                .collection('receivings')
                .orderBy(FieldPath.documentId),
          );
          final selected = arrivals.where((doc) {
            final at = (doc.data()['receivedAt'] as Timestamp).toDate();
            return !at.isBefore(
                  DateTime.utc(
                    start.year,
                    start.month,
                    start.day,
                  ).subtract(const Duration(hours: 8)),
                ) &&
                at.isBefore(manilaDayEndUtc(end));
          }).toList();
          if (selected.isEmpty) continue;
          final purchased = data['quantity'] as int? ?? 0;
          final received = selected.fold<int>(
            0,
            (total, doc) => total + (doc.data()['quantity'] as int? ?? 0),
          );
          if (purchased == received) continue;
          final unit = data['pricingUnit'] == 'kg' ? 'kg' : 'pcs';
          final factor = unit == 'kg' ? 1000 : 1;
          rows.add([
            reportDay(
              (selected.first.data()['receivedAt'] as Timestamp)
                  .toDate()
                  .toLocal(),
            ),
            assignment.data()['dryItemId'] != null
                ? ''
                : assignment.data()['supplierName'] ?? 'Supplier unknown',
            data['itemName'] ?? '',
            purchased / factor,
            received / factor,
            (received - purchased) / factor,
            purchased == 0 ? 0 : ((received - purchased) / purchased * 100),
            unit,
            selected.map((doc) => doc.data()['note'] ?? '').join('; '),
          ]);
        }
      }
    }
    return InventoryReport(
      'Receiving discrepancies',
      '${reportDay(start)} to ${reportDay(end)}',
      [
        'Date',
        'Supplier',
        'Item',
        'Purchased',
        'Received',
        'Difference',
        'Difference %',
        'Unit',
        'Note',
      ],
      rows,
    );
  }
}

Future<Uint8List> inventoryReportPdf(
  InventoryReport report,
  String businessName,
) async {
  final normal = pw.Font.ttf(
    await rootBundle.load('assets/pdf/roboto-regular.ttf'),
  );
  final bold = pw.Font.ttf(await rootBundle.load('assets/pdf/roboto-bold.ttf'));
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: normal, bold: bold),
  );
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      build: (_) => [
        pw.Text(businessName, style: pw.TextStyle(font: bold, fontSize: 16)),
        pw.Text(report.title, style: pw.TextStyle(font: bold, fontSize: 14)),
        pw.Text(report.period),
        pw.Text('Generated ${DateTime.now().toLocal()}'),
        pw.SizedBox(height: 12),
        pw.TableHelper.fromTextArray(
          headers: report.headers,
          data: report.rows
              .map(
                (row) => [
                  for (var i = 0; i < row.length; i++)
                    report.headers[i] == 'Cost value' && row[i] is num
                        ? '₱${(row[i] as num).toStringAsFixed(2)}'
                        : row[i] is double
                        ? (row[i] as double).toStringAsFixed(2)
                        : row[i]?.toString() ?? '',
                ],
              )
              .toList(),
          headerStyle: pw.TextStyle(font: bold),
          cellStyle: const pw.TextStyle(fontSize: 8),
        ),
        if (report.signature) ...[
          pw.SizedBox(height: 30),
          pw.Text('Counted by: __________________________'),
        ],
      ],
    ),
  );
  return doc.save();
}

Uint8List inventoryReportExcel(InventoryReport report) {
  final book = Excel.createExcel();
  final sheet =
      book[report.title.length > 31
          ? report.title.substring(0, 31)
          : report.title];
  book.delete('Sheet1');
  sheet.frozenRows = 1;
  sheet.appendRow(report.headers.map(TextCellValue.new).toList());
  for (var col = 0; col < report.headers.length; col++) {
    sheet.setColumnWidth(
      col,
      col == 0 || col == report.headers.length - 1 ? 30 : 18,
    );
    sheet
        .cell(CellIndex.indexByColumnRow(columnIndex: col, rowIndex: 0))
        .cellStyle = CellStyle(
      bold: true,
    );
  }
  for (final row in report.rows) {
    sheet.appendRow(
      row
          .map<CellValue>(
            (value) => value is int
                ? IntCellValue(value)
                : value is double
                ? DoubleCellValue(value)
                : TextCellValue(value?.toString() ?? ''),
          )
          .toList(),
    );
    final rowIndex = sheet.maxRows - 1;
    for (var col = 0; col < row.length; col++) {
      if (row[col] is! num) continue;
      sheet
          .cell(
            CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
          )
          .cellStyle = CellStyle(
        numberFormat: NumFormat.custom(
          formatCode: report.headers[col] == 'Cost value'
              ? '"₱"#,##0.00'
              : report.headers[col] == 'Difference %'
              ? '0.0'
              : '0.00',
        ),
      );
    }
  }
  return Uint8List.fromList(book.encode()!);
}
