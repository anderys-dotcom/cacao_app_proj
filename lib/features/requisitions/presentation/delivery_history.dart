import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/staff_session.dart';
import '../../../models/purchase_receiving.dart';
import '../../inventory/wet_locations.dart';
import '../requisition_values.dart';

typedef _Names = ({Map<String, String> staff, Map<String, String> boxes});

class DeliveryHistory extends ConsumerStatefulWidget {
  const DeliveryHistory({
    super.key,
    required this.events,
    required this.pricingUnit,
  });
  final List<PurchaseReceiving> events;
  final String? pricingUnit;

  @override
  ConsumerState<DeliveryHistory> createState() => _DeliveryHistoryState();
}

class _DeliveryHistoryState extends ConsumerState<DeliveryHistory> {
  late Future<_Names> names;

  @override
  void initState() {
    super.initState();
    names = _loadNames();
  }

  Future<_Names> _loadNames() async {
    final db = ref.read(firestoreProvider);
    final current = ref.read(staffProvider).value;
    final staff = <String, String>{};
    if (current != null) staff[current.uid] = current.name;
    final boxes = <String, String>{};
    final staffIds = widget.events.map((e) => e.recordedBy).toSet()
      ..removeAll(staff.keys);
    final boxIds = widget.events
        .map((e) => e.fermentationBatchId)
        .whereType<String>()
        .toSet();
    Future<void> readChunks(
      Set<String> ids,
      String collection,
      void Function(String, Map<String, dynamic>) add,
    ) async {
      final values = ids.where((id) => id.isNotEmpty).toList();
      for (var i = 0; i < values.length; i += 30) {
        final chunk = values.skip(i).take(30).toList();
        try {
          final result = await db
              .collection(collection)
              .where(FieldPath.documentId, whereIn: chunk)
              .get();
          for (final doc in result.docs) {
            add(doc.id, doc.data());
          }
        } on FirebaseException {
          // A staff profile may be hidden by the existing Firestore rules.
        }
      }
    }

    await Future.wait([
      readChunks(staffIds, 'users', (id, data) {
        final name = data['name'];
        if (name is String && name.trim().isNotEmpty) staff[id] = name.trim();
      }),
      readChunks(boxIds, 'fermentationBatches', (id, data) {
        boxes[id] = fermentationBoxLabel(data['boxNumber'] as String?);
      }),
    ]);
    return (staff: staff, boxes: boxes);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_Names>(
    future: names,
    builder: (context, snapshot) {
      final resolved = snapshot.data;
      return Column(
        children: [
          for (final event in widget.events)
            ListTile(
              title: Text(
                '${quantityLabel(event.quantity, event.beanType == null ? widget.pricingUnit : 'kg')} · ${event.receivedAt.toDate().toLocal()}',
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'By ${resolved?.staff[event.recordedBy] ?? 'Unknown staff'}${event.fermentationBatchId == null ? '' : ' · ${resolved?.boxes[event.fermentationBatchId] ?? 'Box (unavailable)'}'}${event.note.isEmpty ? '' : ' · ${event.note}'}',
                  ),
                  ExpansionTile(
                    title: const Text('Technical details'),
                    children: [
                      _CopyId('Delivery ID', event.id),
                      _CopyId('Staff ID', event.recordedBy),
                      if (event.fermentationBatchId != null)
                        _CopyId('Fermentation ID', event.fermentationBatchId!),
                    ],
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _CopyId extends StatelessWidget {
  const _CopyId(this.label, this.id);
  final String label;
  final String id;
  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(label),
    subtitle: Text(id),
    trailing: IconButton(
      tooltip: 'Copy $label',
      icon: const Icon(Icons.copy_outlined),
      onPressed: () => Clipboard.setData(ClipboardData(text: id)),
    ),
  );
}
