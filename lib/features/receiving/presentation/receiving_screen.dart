import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/widgets/record_ui.dart';
import '../../../core/widgets/procurement_ui.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/staff_session.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../data/requisitions_repository.dart';
import '../../../models/purchase_receiving.dart';
import '../../requisitions/requisition_providers.dart';
import '../../requisitions/requisition_values.dart';
import '../../inventory/inventory_providers.dart';
import '../../inventory/wet_locations.dart';
import '../../../models/fermentation_batch.dart';
import '../../../models/firestore_enums.dart';
import '../../requisitions/presentation/delivery_history.dart';
import '../../suppliers/presentation/supplier_type_chip.dart';

final _receivingItemProvider = FutureProvider.autoDispose.family(
  (ref, String id) => ref.watch(inventoryProvider).getInventoryItem(id),
);
final _discrepancyReceiptProvider = FutureProvider.autoDispose
    .family<
      DocumentSnapshot<Map<String, dynamic>>,
      DocumentReference<Map<String, dynamic>>
    >((ref, receipt) => receipt.get());

class ReceivingScreen extends ConsumerWidget {
  const ReceivingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffProvider).value;
    final queue = ref.watch(receivingQueueProvider);
    final suppliers = ref.watch(partnersProvider).value?.suppliers;
    return Scaffold(
      appBar: AppBar(
        actionsIconTheme: const IconThemeData(color: AppColors.onAppBar),
        title: const Text('Receiving'),
        actions: [
          if (staff != null)
            IconButton(
              icon: const Icon(Icons.assignment_late_outlined),
              tooltip: 'Delivery discrepancies',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const _DiscrepancyScreen(),
                ),
              ),
            ),
        ],
      ),
      body: staff == null
          ? const AppAsyncState('Staff access is required for receiving.')
          : queue.when(
              loading: () => const AppAsyncState(
                'Loading outstanding deliveries…',
                loading: true,
              ),
              error: (error, _) => AppAsyncState(
                'Could not load receiving. $error',
                retry: () => ref.invalidate(receivingQueueProvider),
              ),
              data: (lines) => RefreshIndicator(
                onRefresh: () async {
                  ref.invalidate(receivingQueueProvider);
                  await ref.read(receivingQueueProvider.future);
                },
                child: ListView(
                  padding: recordPagePadding,
                  children: [
                    const Text(
                      'Purchase receipts show what was bought. When an item physically arrives, open it here and enter the accepted quantity. Saving the arrival updates stock.',
                    ),
                    const SizedBox(height: 24),
                    if (lines.isEmpty)
                      const EmptyState(
                        message: 'No purchased items awaiting arrival',
                        detail: 'Record a purchase receipt and mark purchasing done to see it here.',
                      ),
                    for (final entry in lines) ...[
                      RecordCard(
                        title: entry.receipt.itemName,
                        status: StatusChip(
                          status: entry.receipt.remainingQuantity <= 0
                              ? RecordStatus.reconciled
                              : entry.receipt.receivedQuantity > 0
                              ? RecordStatus.partiallyReceived
                              : RecordStatus.submitted,
                          labelOverride: entry.receipt.remainingQuantity <= 0
                              ? 'Complete'
                              : entry.receipt.receivedQuantity > 0
                              ? 'Partially arrived'
                              : 'Awaiting arrival',
                        ),
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: AppColors.textSecondary,
                        ),
                        subtitle: entry.assignment.isDryPurchase
                            ? null
                            : Row(
                                children: [
                                  const Icon(
                                    Icons.person_outline,
                                    size: 16,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      entry.assignment.supplierName,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (suppliers?.any(
                                        (s) =>
                                            s.id ==
                                                entry.assignment.supplierId &&
                                            s.isNonRegular,
                                      ) ==
                                      true)
                                    SupplierTypeChip(
                                      suppliers!.firstWhere(
                                        (s) =>
                                            s.id == entry.assignment.supplierId,
                                      ),
                                      compact: true,
                                    ),
                                ],
                              ),
                        code: entry.header.requisitionNo,
                        body: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Purchase receipt: ${entry.receipt.receiptNo}',
                            ),
                            const SizedBox(height: 8),
                            RecordProgress(
                              label:
                                  '${quantityLabel(entry.receipt.receivedQuantity, entry.receipt.pricingUnit)} of ${quantityLabel(entry.receipt.quantity, entry.receipt.pricingUnit)} arrived',
                              value: entry.receipt.quantity <= 0
                                  ? 0
                                  : entry.receipt.receivedQuantity /
                                        entry.receipt.quantity,
                              color: entry.receipt.remainingQuantity <= 0
                                  ? AppColors.success
                                  : entry.receipt.receivedQuantity > 0
                                  ? AppColors.warning
                                  : AppColors.textMuted,
                            ),
                            const SizedBox(height: 14),
                            Row(
                              children: [
                                _MiniStat(
                                  'Purchased',
                                  quantityLabel(
                                    entry.receipt.quantity,
                                    entry.receipt.pricingUnit,
                                  ),
                                ),
                                _MiniStat(
                                  'Arrived',
                                  quantityLabel(
                                    entry.receipt.receivedQuantity,
                                    entry.receipt.pricingUnit,
                                  ),
                                ),
                                _MiniStat(
                                  'Remaining',
                                  quantityLabel(
                                    entry.receipt.remainingQuantity,
                                    entry.receipt.pricingUnit,
                                  ),
                                  strong: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ReceivingDetailScreen(entry),
                            ),
                          );
                          ref.invalidate(receivingQueueProvider);
                        },
                      ),
                      recordGap,
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value, {this.strong = false});
  final String label, value;
  final bool strong;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: strong ? AppColors.primary : AppColors.textPrimary,
            fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

class ReceivingDetailScreen extends ConsumerStatefulWidget {
  const ReceivingDetailScreen(this.entry, {super.key, this.batches});
  final ReceivingQueueEntry entry;
  final Stream<List<FermentationBatch>>? batches;

  @override
  ConsumerState<ReceivingDetailScreen> createState() => _ReceivingDetailState();
}

class _ReceivingDetailState extends ConsumerState<ReceivingDetailScreen> {
  final _form = GlobalKey<FormState>();
  final _quantity = TextEditingController();
  final _note = TextEditingController();
  final _box = TextEditingController();
  final _rack = TextEditingController();
  Stream<List<FermentationBatch>>? _batchesStream;
  Stream<List<FermentationBatch>> get _activeBatches =>
      _batchesStream ??= ref.read(inventoryProvider).watchActiveBatches();
  String? _receivingId;
  String? _batchCode;
  int _days = 6;
  String? _batchId;
  int _queuedQuantity = 0;
  bool _submitting = false;

  @override
  void dispose() {
    _quantity.dispose();
    _note.dispose();
    _box.dispose();
    _rack.dispose();
    super.dispose();
  }

  Future<void> _receive({required bool isDry}) async {
    if (_submitting || _form.currentState?.validate() != true) return;
    final actor = ref.read(staffProvider).value;
    if (actor == null) return;
    setState(() => _submitting = true);
    final entry = widget.entry;
    final amount = isDry || entry.receipt.pricingUnit == 'kg'
        ? parseKgToGrams(_quantity.text)!
        : int.parse(_quantity.text.trim());
    final repo = ref.read(requisitionsProvider);
    final inventory = ref.read(inventoryProvider);
    final notifications = ref.read(fermentationNotificationsProvider);
    String? code;
    try {
      code = entry.receipt.isWetBeans
          ? _batchCode ??= await ref
                .read(batchCodesProvider)
                .next(startedAt: DateTime.now())
          : null;
    } catch (error) {
      appMessage('Could not prepare the fermentation record: $error');
      if (mounted) setState(() => _submitting = false);
      return;
    }
    if (!mounted) return;
    setState(() => _queuedQuantity += amount);
    try {
      final batchId = await repo.recordReceiving(
        header: entry.header,
        assignment: entry.assignment,
        receipt: entry.receipt,
        receivingId: _receivingId ??= repo.newReceivingId(),
        quantity: amount,
        note: _note.text,
        actor: actor,
        fermentationBatchId: _batchId,
        boxNumber: entry.receipt.isWetBeans ? _box.text : null,
        durationHours: entry.receipt.isWetBeans ? _days * 24 : null,
        batchCode: code,
        storageLocation: isDry ? _rack.text : null,
      );
      if (batchId != null) {
        try {
          final batch = await inventory.getFermentationBatch(batchId);
          if (batch == null) throw StateError('Batch could not be read.');
          await notifications.schedule(
            batchId,
            fermentationBoxLabel(batch.boxNumber),
            batch.endsAt.toDate(),
            userId: actor.uid,
          );
        } catch (error) {
          appMessage(
            'Arrival saved, but the fermentation reminder could not be scheduled: $error',
          );
        }
      }
      if (!mounted) return;
      ref.invalidate(receivingQueueProvider);
      appMessage('Arrival recorded. Stock has been updated.');
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _submitting = false;
          _queuedQuantity -= amount;
        });
      }
      appMessage('Could not record arrival. $error');
    }
  }

  Future<void> _closeShortDelivery() async {
    final actor = ref.read(staffProvider).value;
    if (actor == null || _note.text.trim().isEmpty) {
      appMessage('Explain the shortage in the delivery note.');
      return;
    }
    setState(() => _submitting = true);
    try {
      await ref
          .read(requisitionsProvider)
          .closeBeanDelivery(
            header: widget.entry.header,
            assignment: widget.entry.assignment,
            receipt: widget.entry.receipt,
            note: _note.text,
            actor: actor,
          );
      ref.invalidate(receivingQueueProvider);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      appMessage('Could not close the delivery: $error');
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final receipt = entry.receipt;
    final remaining =
        receipt.quantity - receipt.receivedQuantity - _queuedQuantity;
    final key = (
      id: entry.header.id,
      assignmentId: entry.assignment.id,
      receiptId: receipt.id,
    );
    final path =
        'requisitions/${entry.header.id}/assignments/${entry.assignment.id}/receipts/${receipt.id}';
    final catalog = receipt.isWetBeans
        ? null
        : ref.watch(_receivingItemProvider(receipt.itemId));
    final item = catalog?.value;
    final isDry =
        item?.category == InventoryCategory.bean &&
        item?.variant == InventoryVariant.dried &&
        item?.unit == InventoryUnit.g;
    final isBean = receipt.isWetBeans || isDry;
    final usesKg = isBean || receipt.pricingUnit == 'kg';
    final deliveries = ref.watch(receivingsProvider(key));
    final movements = ref.watch(receiptMovementsProvider(path));
    final showForm =
        !receipt.isFullyReceived &&
        !_submitting &&
        (receipt.isWetBeans || item != null);
    final amountEntered = _quantity.text.trim().isNotEmpty;
    final boxMissing = receipt.isWetBeans && _box.text.trim().isEmpty;
    return Scaffold(
      appBar: AppBar(title: Text('Receive ${receipt.itemName}')),
      bottomNavigationBar: showForm
          ? StickyBottomBar(
              reason: !amountEntered
                  ? 'Enter the delivered weight or quantity.'
                  : boxMissing
                  ? 'Choose a fermentation box.'
                  : null,
              child: PrimaryButton(
                'Record arrival',
                icon: Icons.inventory_2_outlined,
                onPressed: !amountEntered || boxMissing
                    ? null
                    : () => _receive(isDry: isDry),
              ),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
        children: [
          NextStepBanner(
            remaining > 0
                ? 'Next: enter the quantity that physically arrived below. Saving it updates stock.'
                : 'All purchased quantity has been delivered.',
          ),
          AppSpacing.gap,
          RequisitionProgress(
            status: requisitionRecordStatus(entry.header.status),
          ),
          AppSpacing.gap,
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  receipt.itemName,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (receipt.isWetBeans) ...[
                  KeyValueRow('Supplier', entry.assignment.supplierName),
                  if (ref
                          .watch(partnersProvider)
                          .value
                          ?.suppliers
                          .any(
                            (s) =>
                                s.id == entry.assignment.supplierId &&
                                s.isNonRegular,
                          ) ==
                      true)
                    SupplierTypeChip(
                      ref
                          .watch(partnersProvider)
                          .value!
                          .suppliers
                          .firstWhere(
                            (s) => s.id == entry.assignment.supplierId,
                          ),
                      compact: true,
                    ),
                ],
                KeyValueRow('Requisition', entry.header.requisitionNo),
                KeyValueRow('Purchase receipt', receipt.receiptNo),
                RecordProgress(
                  label: 'Delivery progress',
                  value: receipt.quantity <= 0
                      ? 0
                      : (receipt.receivedQuantity + _queuedQuantity) /
                            receipt.quantity,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _MiniStat(
                      'Purchased',
                      quantityLabel(receipt.quantity, receipt.pricingUnit),
                    ),
                    _MiniStat(
                      'Arrived',
                      quantityLabel(
                        receipt.receivedQuantity + _queuedQuantity,
                        receipt.pricingUnit,
                      ),
                    ),
                    _MiniStat(
                      'Remaining',
                      quantityLabel(remaining, receipt.pricingUnit),
                      strong: true,
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (receipt.deliveryClosed && receipt.deliveryCloseNote != null)
            Text('Short delivery closed: ${receipt.deliveryCloseNote}'),
          AppSpacing.gap,
          if (catalog?.isLoading == true)
            const Text('Checking the inventory item…'),
          if (catalog?.hasError == true ||
              (catalog?.hasValue == true && item == null))
            const Text('The inventory item could not be loaded.'),
          if (showForm)
            Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _quantity,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.numberWithOptions(
                      decimal: usesKg,
                    ),
                    decoration: InputDecoration(
                      labelText: receipt.isWetBeans
                          ? 'Delivered wet weight'
                          : isDry
                          ? 'Delivered dry weight'
                          : 'Accepted quantity',
                      suffixText: usesKg ? 'kg' : null,
                      helperText:
                          'Remaining: ${quantityLabel(remaining, receipt.pricingUnit)}',
                    ),
                    validator: (value) {
                      final amount = usesKg
                          ? parseKgToGrams(value)
                          : int.tryParse(value ?? '');
                      return amount == null ||
                              amount <= 0 ||
                              (!isBean && amount > remaining)
                          ? 'Enter a positive quantity within the remaining amount.'
                          : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _note,
                    maxLength: 500,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Delivery note or discrepancy',
                      counterText: '',
                      suffix: Text('${_note.text.length}/500'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (receipt.isWetBeans) ...[
                    Text(
                      'Choose a fermentation box',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    StreamBuilder<List<FermentationBatch>>(
                      stream: widget.batches ?? _activeBatches,
                      builder: (context, snapshot) {
                        if (snapshot.hasError) {
                          return const Text('Could not load boxes. Try again.');
                        }
                        if (!snapshot.hasData) {
                          return const LinearProgressIndicator();
                        }
                        final active = snapshot.data!
                            .where(
                              (batch) =>
                                  batch.status == FermentationStatus.fermenting,
                            )
                            .toList();
                        return Row(
                          children: [
                            for (final number in ['1', '2'])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Card(
                                    color:
                                        active.any(
                                          (batch) =>
                                              fermentationBoxNumber(
                                                batch.boxNumber,
                                              ) ==
                                              number,
                                        )
                                        ? AppColors.surfaceVariant
                                        : AppColors.surface,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      side: BorderSide(
                                        color: _box.text == number
                                            ? AppColors.success
                                            : AppColors.border,
                                        width: _box.text == number ? 2 : 1,
                                      ),
                                    ),
                                    child: InkWell(
                                      onTap:
                                          active.any(
                                            (batch) =>
                                                fermentationBoxNumber(
                                                  batch.boxNumber,
                                                ) ==
                                                number,
                                          )
                                          ? null
                                          : () => setState(
                                              () => _box.text = number,
                                            ),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minHeight: 80,
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(12),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      'Box $number',
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .titleMedium,
                                                    ),
                                                  ),
                                                  if (_box.text == number)
                                                    const Icon(
                                                      Icons.check_circle,
                                                      color: AppColors.success,
                                                    ),
                                                ],
                                              ),
                                              Text(() {
                                                final occupant = active
                                                    .where(
                                                      (batch) =>
                                                          fermentationBoxNumber(
                                                            batch.boxNumber,
                                                          ) ==
                                                          number,
                                                    )
                                                    .firstOrNull;
                                                if (occupant == null) {
                                                  return 'Free';
                                                }
                                                final days = occupant.endsAt
                                                    .toDate()
                                                    .difference(DateTime.now())
                                                    .inDays;
                                                return days <= 0
                                                    ? 'In use · due now'
                                                    : 'In use · $days days left';
                                              }()),
                                              if (!active.any(
                                                (batch) =>
                                                    fermentationBoxNumber(
                                                      batch.boxNumber,
                                                    ) ==
                                                    number,
                                              ))
                                                const Chip(
                                                  label: Text('Free'),
                                                  backgroundColor:
                                                      AppColors.successLight,
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 5, label: Text('5 days')),
                          ButtonSegment(value: 6, label: Text('6 days')),
                          ButtonSegment(value: 7, label: Text('7 days')),
                        ],
                        selected: {_days},
                        onSelectionChanged: (value) =>
                            setState(() => _days = value.first),
                      ),
                    ),
                    AppCard(
                      child: Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Expected finish: ${friendlyDateTime(DateTime.now().add(Duration(days: _days)).toLocal())}',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else if (isDry)
                    TextFormField(
                      controller: _rack,
                      maxLength: 120,
                      decoration: const InputDecoration(
                        labelText: 'Storage rack',
                      ),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter a storage rack.'
                          : null,
                    )
                  else if (item?.category == InventoryCategory.bean)
                    StreamBuilder(
                      stream: _activeBatches,
                      builder: (context, snapshot) {
                        final available = (snapshot.data ?? [])
                            .where((batch) => batch.receiptPath == null)
                            .toList();
                        return DropdownButtonFormField<String>(
                          initialValue: _batchId,
                          decoration: const InputDecoration(
                            labelText: 'Link a fermentation record',
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: null,
                              child: Text('Add directly to stock'),
                            ),
                            for (final batch in available)
                              DropdownMenuItem(
                                value: batch.id,
                                child: Text(
                                  '${fermentationBoxLabel(batch.boxNumber)} · ${batch.supplier ?? 'Supplier unknown'}',
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _batchId = value),
                        );
                      },
                    ),
                  AppSpacing.gap,
                  if (isBean && receipt.receivedQuantity > 0 && remaining > 0)
                    TextButton(
                      onPressed: _submitting ? null : _closeShortDelivery,
                      child: const Text('Close short delivery'),
                    ),
                ],
              ),
            ),
          AppSpacing.gap,
          ExpansionTile(
            title: const Text('Delivery history'),
            children: [
              deliveries.when(
                loading: () => const Text('Loading deliveries…'),
                error: (error, _) => Text('Could not load deliveries: $error'),
                data: (events) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (events.isEmpty)
                      const EmptyState(message: 'No deliveries recorded yet'),
                    DeliveryHistory(
                      events: events,
                      pricingUnit: receipt.pricingUnit,
                    ),
                  ],
                ),
              ),
            ],
          ),
          AppSpacing.gap,
          ExpansionTile(
            title: const Text('Linked stock movements'),
            children: [
              movements.when(
                loading: () => const Text('Loading movements…'),
                error: (error, _) =>
                    Text('Could not load stock movements: $error'),
                data: (items) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (items.isEmpty)
                      const EmptyState(
                        message: 'No linked stock movements yet',
                      ),
                    for (final movement in items)
                      Text('${movement.quantity} · ${movement.reason}'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _varianceLabel(PurchaseReceiving event) => switch (event.varianceType) {
  'shortage' => '${formatKg(event.varianceG!.abs())} kg shortage',
  'excess' => '${formatKg(event.varianceG!)} kg excess',
  _ => 'Weights match',
};

class _DiscrepancyScreen extends ConsumerStatefulWidget {
  const _DiscrepancyScreen();

  @override
  ConsumerState<_DiscrepancyScreen> createState() => _DiscrepancyScreenState();
}

class _DiscrepancyScreenState extends ConsumerState<_DiscrepancyScreen> {
  late var _stream = ref
      .read(requisitionsProvider)
      .watchOpenReceivingDiscrepancies();
  Object? _loggedError;

  void _retry() => setState(() {
    _loggedError = null;
    _stream = ref.read(requisitionsProvider).watchOpenReceivingDiscrepancies();
  });
  final _saving = <String>{};

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Delivery discrepancies')),
    body: StreamBuilder(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final error = snapshot.error;
          if (!identical(_loggedError, error)) {
            _loggedError = error;
            debugPrint('Delivery discrepancies query failed: $error');
          }
          final code = error is FirebaseException ? error.code : null;
          final denied =
              code == 'permission-denied' || code == 'unauthenticated';
          final network =
              code == 'unavailable' ||
              code == 'deadline-exceeded' ||
              code == 'network-request-failed';
          return Center(
            child: Padding(
              padding: AppSpacing.page,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    denied
                        ? Icons.lock_outline
                        : network
                        ? Icons.wifi_off
                        : Icons.error_outline,
                  ),
                  AppSpacing.smallGap,
                  const Text("Couldn't load discrepancies"),
                  Text(
                    denied
                        ? "You don't have access to this screen"
                        : network
                        ? 'Check your connection and try again.'
                        : 'Please try again in a moment.',
                    textAlign: TextAlign.center,
                  ),
                  TextButton(onPressed: _retry, child: const Text('Retry')),
                ],
              ),
            ),
          );
        }
        final docs = snapshot.data?.docs;
        if (docs == null) {
          return const AppAsyncState('Loading discrepancies…', loading: true);
        }
        if (docs.isEmpty) {
          return const EmptyState(
            message: 'No discrepancies',
            detail: 'All deliveries match their expected quantities.',
            icon: Icons.check_circle_outline,
          );
        }
        return ListView.builder(
          padding: recordPagePadding,
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final doc = docs[index];
            final event = PurchaseReceiving.fromFirestore(doc);
            final reference = doc.reference.parent.parent?.id ?? doc.id;
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _DiscrepancyCard(
                event: event,
                reference: reference,
                receiptReference: doc.reference.parent.parent,
                action: TextButton(
                  onPressed: _saving.contains(doc.reference.path)
                      ? null
                      : () async {
                          final actor = ref.read(staffProvider).value;
                          if (actor == null) return;
                          setState(() => _saving.add(doc.reference.path));
                          try {
                            await ref
                                .read(requisitionsProvider)
                                .resolveReceivingDiscrepancy(
                                  receiving: doc.reference,
                                  actor: actor,
                                );
                          } catch (error) {
                            debugPrint(
                              'Resolving delivery discrepancy failed: $error',
                            );
                            appMessage(
                              error is FirebaseException &&
                                      error.code == 'permission-denied'
                                  ? "You don't have access to resolve this discrepancy."
                                  : 'Could not resolve discrepancy. Please try again.',
                            );
                          } finally {
                            if (mounted) {
                              setState(
                                () => _saving.remove(doc.reference.path),
                              );
                            }
                          }
                        },
                  child: const Text('Resolve'),
                ),
              ),
            );
          },
        );
      },
    ),
  );
}

class _DiscrepancyCard extends ConsumerWidget {
  const _DiscrepancyCard({
    required this.event,
    required this.reference,
    required this.receiptReference,
    required this.action,
  });
  final PurchaseReceiving event;
  final String reference;
  final DocumentReference<Map<String, dynamic>>? receiptReference;
  final Widget action;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = receiptReference == null
        ? null
        : ref.watch(_discrepancyReceiptProvider(receiptReference!));
    final name =
        receipt?.value?.data()?['itemName'] as String? ??
        (event.beanType == 'wet'
            ? 'Wet cacao beans'
            : event.beanType == 'dry'
            ? 'Dried cacao beans'
            : 'Delivery item');
    return RecordCard(
      title: name,
      status: const StatusChip(status: RecordStatus.open),
      code: 'Receipt $reference',
      subtitle: Text(_varianceLabel(event)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Expected ${event.purchaseWeightG == null ? '—' : '${formatKg(event.purchaseWeightG!)} kg'}  ·  Delivered ${formatKg(event.quantity)} kg',
            style: const TextStyle(color: AppColors.textPrimary),
          ),
          if (event.storageLocation != null)
            Text(
              'Rack ${event.storageLocation}',
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          if (event.note.isNotEmpty)
            Text(
              event.note,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          Align(alignment: Alignment.centerRight, child: action),
        ],
      ),
    );
  }
}

class DryStorageScreen extends ConsumerStatefulWidget {
  const DryStorageScreen({super.key});

  @override
  ConsumerState<DryStorageScreen> createState() => _DryStorageScreenState();
}

class _DryStorageScreenState extends ConsumerState<DryStorageScreen> {
  late final _lots = ref.read(inventoryProvider).watchDryStorage();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Dried bean storage')),
    body: StreamBuilder(
      stream: _lots,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return AppAsyncState('Could not load storage. ${snapshot.error}');
        }
        final docs = snapshot.data?.docs;
        if (docs == null) {
          return const AppAsyncState('Loading storage…', loading: true);
        }
        if (docs.isEmpty) {
          return const AppAsyncState('No dried bean lots recorded.');
        }
        return ListView(
          children: [
            for (final doc in docs)
              ListTile(
                title: Text('Rack ${doc.data()['storageLocation']}'),
                subtitle: Text(
                  '${formatKg(doc.data()['weightG'] as int)} kg received\n'
                  '${doc.data()['batchCode']}',
                ),
              ),
          ],
        );
      },
    ),
  );
}
