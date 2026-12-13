import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_pdf.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cacao_app_prototype/models/requisition_item.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final lines = List.generate(
    83,
    (i) => RequisitionItem(
      id: 'line$i',
      itemId: 'item$i',
      itemName: 'Cacao lot ${i + 1}',
      quantityRequested: 2,
      estimatedUnitPrice: 1234,
    ),
  );
  final header = Requisition(
    id: 'r',
    requisitionNo: 'REQ-ABCD2345-20261209-0001',
    triggerType: RequisitionTriggerType.urgentRequest,
    preparedBy: 'u',
    preparedByName: 'Ana Cruz',
    status: RequisitionStatus.draft,
    notes: 'Collect before Friday.',
    createdAt: Timestamp.fromDate(DateTime(2026, 12, 9)),
    itemIds: lines.map((l) => l.id).toList(),
  );

  test('incomplete cache cannot produce a partial form', () async {
    await expectLater(
      requisitionPdf(SavedRequisition(header, lines.take(50).toList())),
      throwsStateError,
    );
  });
  test(
    '83 lines produce a multipage PDF with an embedded TrueType font',
    () async {
      final bytes = await requisitionPdf(SavedRequisition(header, lines));
      final document = latin1.decode(bytes);
      expect(document, startsWith('%PDF-'));
      expect(
        RegExp(r'/Type\s*/Page\b').allMatches(document).length,
        greaterThan(1),
      );
      expect(document, contains('/FontFile2'));
      final export = Platform.environment['REQUISITION_PDF_TEST_OUTPUT'];
      if (export != null) await File(export).writeAsBytes(bytes);
    },
  );
}
