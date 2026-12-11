import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class HarvestPdfMonth {
  const HarvestPdfMonth({
    required this.month,
    required this.supplyG,
    required this.confidence,
    required this.edited,
    this.demandG,
  });
  final String month;
  final int? supplyG;
  final int? demandG;
  final String confidence;
  final bool edited;
}

Future<Uint8List> harvestOutlookPdf({
  required String referenceMonth,
  required List<HarvestPdfMonth> months,
}) async {
  final regular = pw.Font.ttf(
    await rootBundle.load('assets/pdf/roboto-regular.ttf'),
  );
  final bold = pw.Font.ttf(await rootBundle.load('assets/pdf/roboto-bold.ttf'));
  final brown = PdfColor.fromHex('#392315');
  final cream = PdfColor.fromHex('#FFF8EC');
  final gold = PdfColor.fromHex('#94620A');
  final green = PdfColor.fromHex('#386747');
  final maxG = months.fold<int>(1, (highest, m) {
    final supply = m.supplyG ?? 0;
    final demand = m.demandG ?? 0;
    return [highest, supply, demand].reduce((a, b) => a > b ? a : b);
  });
  String weight(int? grams) =>
      grams == null ? '—' : '${(grams / 1000).toStringAsFixed(1)} kg';
  final doc = pw.Document(
    title: 'Harvest Outlook',
    theme: pw.ThemeData.withFont(base: regular, bold: bold),
  );
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(24),
            decoration: pw.BoxDecoration(
              color: brown,
              borderRadius: pw.BorderRadius.circular(14),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Harvest Outlook',
                  style: pw.TextStyle(
                    font: bold,
                    fontSize: 28,
                    color: PdfColors.white,
                  ),
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  'As of $referenceMonth',
                  style: const pw.TextStyle(
                    color: PdfColors.white,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 22),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Month',
              'Predicted supply',
              'Confidence',
              'Demand',
              'Status',
            ],
            headerStyle: pw.TextStyle(font: bold, color: PdfColors.white),
            headerDecoration: pw.BoxDecoration(color: brown),
            oddRowDecoration: pw.BoxDecoration(color: cream),
            cellPadding: const pw.EdgeInsets.all(8),
            data: [
              for (final m in months)
                [
                  m.month,
                  weight(m.supplyG),
                  m.confidence,
                  weight(m.demandG),
                  m.edited ? 'Edited' : 'Calculated',
                ],
            ],
          ),
          pw.SizedBox(height: 24),
          pw.Text(
            'Predicted supply and purchasing demand',
            style: pw.TextStyle(font: bold, fontSize: 16, color: brown),
          ),
          pw.SizedBox(height: 14),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              for (final m in months)
                pw.Expanded(
                  child: pw.Column(
                    children: [
                      pw.Text(
                        weight(m.supplyG),
                        style: pw.TextStyle(
                          color: gold,
                          font: bold,
                          fontSize: 10,
                        ),
                      ),
                      pw.SizedBox(height: 6),
                      pw.Row(
                        mainAxisAlignment: pw.MainAxisAlignment.center,
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Container(
                            width: 24,
                            height: 110 * (m.supplyG ?? 0) / maxG,
                            color: m.confidence == 'Low'
                                ? gold.shade(.5)
                                : gold,
                          ),
                          if (m.demandG != null) ...[
                            pw.SizedBox(width: 4),
                            pw.Container(
                              width: 12,
                              height: 110 * m.demandG! / maxG,
                              color: green,
                            ),
                          ],
                        ],
                      ),
                      pw.SizedBox(height: 8),
                      pw.Text(m.month),
                    ],
                  ),
                ),
            ],
          ),
          pw.SizedBox(height: 12),
          pw.Text(
            'Brown: predicted supply    Green: purchasing demand',
            style: const pw.TextStyle(fontSize: 10),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}
