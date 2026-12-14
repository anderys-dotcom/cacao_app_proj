import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/record_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../data/requisitions_repository.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/requisition_item.dart';
import '../requisition_providers.dart';
import '../requisition_values.dart';

final _cardItemsProvider = FutureProvider.autoDispose
    .family<List<RequisitionItem>, String>((ref, id) async {
      final entry = await ref.watch(entryProvider(id).future);
      return entry == null
          ? []
          : (await ref
                    .watch(requisitionsProvider)
                    .loadComplete(entry.requisition))
                .lines;
    });

final _cardPurchaseProvider = FutureProvider.autoDispose
    .family<
      ({
        String supplier,
        String consolidator,
        List<({String label, double value})> progress,
        bool partial,
      }),
      String
    >((ref, id) async {
      final assignments = await ref.watch(assignmentsProvider(id).future);
      final suppliers = assignments
          .map((e) => e.supplierName)
          .where((name) => name.isNotEmpty)
          .where((e) => e.trim().isNotEmpty)
          .toSet()
          .toList();
      final consolidators = assignments
          .map((e) => e.consolidatorName)
          .where((e) => e.trim().isNotEmpty)
          .toSet()
          .toList();
      final progress = <({String label, double value})>[];
      var partial = false;
      for (final assignment in assignments) {
        final receipts = await ref.watch(
          receiptsProvider((id: id, assignmentId: assignment.id)).future,
        );
        for (final receipt in receipts) {
          if (receipt.quantity <= 0) continue;
          final unit = receipt.pricingUnit;
          progress.add((
            label:
                '${receipt.itemName}: ${quantityLabel(receipt.receivedQuantity, unit)} of ${quantityLabel(receipt.quantity, unit)} received',
            value: receipt.receivedQuantity / receipt.quantity,
          ));
          if (receipt.receivedQuantity > 0 &&
              receipt.remainingQuantity > 0 &&
              !receipt.deliveryClosed) {
            partial = true;
          }
        }
      }
      return (
        supplier: suppliers.isEmpty
            ? 'Supplier not assigned'
            : '${suppliers.first}${suppliers.length > 1 ? ' +${suppliers.length - 1} more' : ''}',
        consolidator: consolidators.isEmpty
            ? 'Consolidator not assigned'
            : '${consolidators.first}${consolidators.length > 1 ? ' +${consolidators.length - 1} more' : ''}',
        progress: progress,
        partial: partial,
      );
    });

class RecordFilterStrip extends ConsumerWidget {
  const RecordFilterStrip({
    super.key,
    required this.choices,
    required this.selected,
    required this.onSelected,
  });
  final List<(RequisitionStatus?, String)> choices;
  final RequisitionStatus? selected;
  final ValueChanged<RequisitionStatus?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ShaderMask(
    shaderCallback: (bounds) => const LinearGradient(
      colors: [Colors.white, Colors.white, Colors.transparent],
      stops: [0, 0.88, 1],
    ).createShader(bounds),
    blendMode: BlendMode.dstIn,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Padding(
        padding: const EdgeInsets.only(right: 16),
        child: Row(
          children: [
            for (final choice in choices) ...[
              Builder(
                builder: (context) {
                  final count =
                      ref
                          .watch(listProvider(choice.$1))
                          .whenOrNull(
                            data: (entries) => entries.length == 50
                                ? '50+'
                                : '${entries.length}',
                          ) ??
                      '…';
                  return ChoiceChip(
                    label: Text('${choice.$2} $count'),
                    selected: selected == choice.$1,
                    onSelected: (_) => onSelected(choice.$1),
                  );
                },
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
    ),
  );
}

class RequisitionRecord extends ConsumerWidget {
  const RequisitionRecord({
    super.key,
    required this.entry,
    required this.purchasing,
    required this.onTap,
  });
  final RequisitionEntry entry;
  final bool purchasing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final req = entry.requisition;
    final items = ref.watch(_cardItemsProvider(req.id));
    final purchase = purchasing
        ? ref.watch(_cardPurchaseProvider(req.id))
        : null;
    final lines = items.value ?? [];
    final first = lines.isEmpty
        ? items.isLoading
              ? 'Loading items…'
              : 'Items unavailable'
        : '${lines.first.itemName} ${quantityLabel(lines.first.quantityRequested, lines.first.pricingUnit)}${lines.length > 1 ? ' +${lines.length - 1} more' : ''}';
    final dryOnly =
        lines.isNotEmpty && lines.every((line) => line.kind == 'dryBeans');
    final supplier = dryOnly
        ? purchase?.value?.consolidator ?? 'Consolidator not assigned'
        : purchase?.value?.supplier ?? 'Supplier not assigned';
    final progress =
        purchase?.value?.progress ?? <({String label, double value})>[];
    final partial = purchase?.value?.partial ?? false;
    return RecordCard(
      title: first,
      status: StatusChip(status: requisitionRecordStatus(req.status)),
      trailing: const Icon(Icons.chevron_right, color: AppColors.textSecondary),
      edgeColor: statusColor(requisitionRecordStatus(req.status)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${displayDate(req.createdAt.toDate().toLocal())} · ${purchasing ? supplier : req.preparedByName}',
          ),
        ],
      ),
      code: req.requisitionNo,
      body:
          purchasing &&
              req.status == RequisitionStatus.purchased &&
              progress.isNotEmpty
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (partial) ...[
                  const StatusChip(status: RecordStatus.partiallyReceived),
                  const SizedBox(height: 8),
                ],
                for (final line in progress) ...[
                  RecordProgress(label: line.label, value: line.value),
                  const SizedBox(height: 8),
                ],
              ],
            )
          : null,
      onTap: onTap,
    );
  }
}
