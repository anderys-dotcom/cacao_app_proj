import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/app_form_fields.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/requisitions_repository.dart';
import '../../../models/assignment_receipt.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/inventory_item.dart';
import '../../../models/purchase_evidence.dart';
import '../../../models/supplier_notice.dart';
import '../../../models/requisition_assignment.dart';
import '../requisition_providers.dart';
import '../requisition_values.dart';
import 'pickup_inspections_panel.dart';
import 'purchase_evidence_button.dart';
import 'supplier_quotes_panel.dart';
import 'supplier_notice_button.dart';
import 'wet_pickup_inspections_panel.dart';
import 'delivery_history.dart';
import '../../suppliers/presentation/supplier_type_chip.dart';

class RequisitionAssignmentScreen extends ConsumerStatefulWidget {
  const RequisitionAssignmentScreen(this.id, this.assignmentId, {super.key});
  final String id, assignmentId;
  @override
  ConsumerState<RequisitionAssignmentScreen> createState() =>
      _AssignmentState();
}

class _ReceiptEntry {
  final quantity = TextEditingController();
  final price = TextEditingController();
  String? itemId;
  void dispose() {
    quantity.dispose();
    price.dispose();
  }
}

class _AssignmentState extends ConsumerState<RequisitionAssignmentScreen> {
  final cashForm = GlobalKey<FormState>();
  final receiptForm = GlobalKey<FormState>();
  final reconcileForm = GlobalKey<FormState>();
  final amountIssued = TextEditingController();
  String? issuedByCashierId;
  final ackNo = TextEditingController();
  final receiptNo = TextEditingController();
  final amountReturned = TextEditingController();
  String? reconciledByCashierId;
  final entries = <_ReceiptEntry>[_ReceiptEntry()];
  bool receiptPrefilled = false;
  bool editReceiptDetails = false;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    amountReturned.addListener(() {
      if (mounted) setState(() {});
    });
  }

  ({String id, String assignmentId}) get key =>
      (id: widget.id, assignmentId: widget.assignmentId);

  @override
  void dispose() {
    for (final c in [amountIssued, ackNo, receiptNo, amountReturned]) {
      c.dispose();
    }
    for (final entry in entries) {
      entry.dispose();
    }
    super.dispose();
  }

  void queued(Future<void> operation, String label) {
    unawaited(
      operation.catchError(
        (Object _) =>
            appMessage('$label could not sync. Reopen this assignment.'),
      ),
    );
    appMessage('$label queued.');
  }

  void fillReceiptFromRequest(
    SavedRequisition requested,
    List<InventoryItem> catalog,
  ) {
    final oldEntries = List<_ReceiptEntry>.of(entries);
    entries.clear();
    for (final line in requested.lines) {
      final item = catalog
          .where((candidate) => candidate.id == line.itemId)
          .firstOrNull;
      if (line.kind == 'dryBeans' || item?.isDriedBeans == true) continue;
      final wet = line.isWetBeans || item?.category == InventoryCategory.bean;
      if (!wet && item == null) continue;
      final weight = wet || item?.unit == InventoryUnit.g;
      final entry = _ReceiptEntry()
        ..itemId = wet ? wetBeansItemId : line.itemId;
      entry.quantity.text = weight
          ? formatKg(line.quantityRequested)
          : line.quantityRequested.toString();
      entry.price.text = decimalPesos(
        weight && line.pricingUnit != 'kg'
            ? line.estimatedUnitPrice * 1000
            : line.estimatedUnitPrice,
      );
      entries.add(entry);
    }
    if (entries.isEmpty) entries.add(_ReceiptEntry());
    receiptPrefilled = true;
    editReceiptDetails = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final entry in oldEntries) {
        entry.dispose();
      }
    });
  }

  Future<void> issue(RequisitionAssignment assignment, bool regular) async {
    if (busy || !cashForm.currentState!.validate()) return;
    final cashier = ref
        .read(cashiersProvider)
        .value
        ?.where((c) => c.id == issuedByCashierId && c.isActive)
        .firstOrNull;
    if (cashier == null) {
      appMessage('Select an active cashier.');
      return;
    }
    final actor = ref.read(staffProvider).value;
    final quote = assignment.isDryPurchase && assignment.agreedQuoteId != null
        ? await ref.read(agreedSellerQuoteProvider((requisitionId: widget.id,
            assignmentId: assignment.id, quoteId: assignment.agreedQuoteId!)).future)
        : null;
    if (!mounted) return;
    final partner = ref
        .read(partnersProvider)
        .value
        ?.suppliers
        .where((s) => s.id == (quote?.supplierId ?? assignment.supplierId))
        .firstOrNull;
    if (actor == null || partner == null || partner.isRegular != regular) {
      appMessage('Reload the supplier before issuing cash.');
      return;
    }
    if (!await confirmAction(
          context,
          'Record cash advance?',
          'This records the cashier and amount issued.',
          'Record cash',
        ) ||
        !mounted) {
      return;
    }
    queued(
      ref
          .read(requisitionsProvider)
          .issueCash(
            widget.id,
            assignment,
            partner,
            actor,
            amountIssued: parseCentavos(amountIssued.text)!,
            issuedByName: cashier.name,
            acknowledgmentReceiptNo: ackNo.text,
          ),
      'Cash advance',
    );
  }

  Future<void> addReceipt(
    RequisitionAssignment assignment,
    List<InventoryItem> items,
    int? wetWeight,
  ) async {
    if (busy || !receiptForm.currentState!.validate()) return;
    final actor = ref.read(staffProvider).value;
    if (actor == null) return;
    final itemById = {for (final item in items) item.id: item};
    final lines = <AssignmentReceipt>[];
    for (final entry in entries) {
      final item = itemById[entry.itemId];
      final wet = entry.itemId == wetBeansItemId;
      if (item == null && !wet) {
        appMessage('Select an inventory item on every line.');
        return;
      }
      lines.add(
        AssignmentReceipt(
          id: '',
          receiptNo: receiptNo.text.trim(),
          itemId: wet ? wetBeansItemId : item!.id,
          itemName: wet ? wetBeansName : item!.name,
          quantity: wet
              ? wetWeight!
              : item?.unit == InventoryUnit.g
              ? parseKgToGrams(entry.quantity.text)!
              : int.parse(entry.quantity.text.trim()),
          unitPrice: parseCentavos(entry.price.text)!,
          pricingUnit: wet || item?.unit == InventoryUnit.g ? 'kg' : 'pcs',
          kind: wet ? 'wetBeans' : null,
        ),
      );
    }
    setState(() => busy = true);
    try {
      await ref
          .read(requisitionsProvider)
          .addReceipts(
            widget.id,
            assignment,
            receiptNo: receiptNo.text,
            lines: lines,
            actor: actor,
            pickupInspectionId: assignment.wetPickupInspectionId,
          );
    } catch (_) {
      appMessage('Receipt could not be saved. Try again.');
      if (mounted) setState(() => busy = false);
      return;
    }
    if (!mounted) return;
    receiptNo.clear();
    setState(() {
      final oldEntries = List<_ReceiptEntry>.of(entries);
      entries
        ..clear()
        ..add(_ReceiptEntry());
      receiptPrefilled = true;
      editReceiptDetails = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final entry in oldEntries) {
          entry.dispose();
        }
      });
    });
    ref.invalidate(receiptsProvider(key));
    appMessage('Purchase receipt saved. Mark purchasing done, then record the physical arrival in Receiving.');
    setState(() => busy = false);
  }

  Future<void> reconcile(
    RequisitionAssignment assignment,
    List<AssignmentReceipt> lines,
  ) async {
    if (busy || !reconcileForm.currentState!.validate()) return;
    final cashier = ref
        .read(cashiersProvider)
        .value
        ?.where((c) => c.id == reconciledByCashierId && c.isActive)
        .firstOrNull;
    if (cashier == null) {
      appMessage('Select an active cashier.');
      return;
    }
    final actor = ref.read(staffProvider).value;
    final header = ref.read(entryProvider(widget.id)).value?.requisition;
    if (actor == null || header == null || assignment.amountIssued == null) {
      return;
    }
    final returned = parseCentavos(amountReturned.text)!;
    final difference = cashDifference(
      assignment.amountIssued!,
      lines,
      returned,
    );
    String? reason;
    if (difference == BigInt.zero) {
      if (!await confirmAction(
            context,
            'Reconcile assignment?',
            'This settles cash. Record physical deliveries separately.',
            'Reconcile',
          ) ||
          !mounted) {
        return;
      }
    } else {
      if (!actor.role.canReviewRequisitions) {
        appMessage(
          'Cash does not balance. Ask a manager or admin to review it.',
        );
        return;
      }
      reason = await _askForCashOverride(difference);
      if (reason == null || !mounted) return;
    }
    queued(
      ref
          .read(requisitionsProvider)
          .reconcile(
            header,
            assignment,
            actor,
            amountReturned: returned,
            reconciledByName: cashier.name,
            overrideReason: reason,
          ),
      'Reconciliation',
    );
  }

  Future<String?> _askForCashOverride(BigInt difference) {
    final overrideForm = GlobalKey<FormState>();
    var reason = '';
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Authorize cash difference'),
        content: Form(
          key: overrideForm,
          child: TextFormField(
            decoration: InputDecoration(
              labelText: 'Reason',
              helperText: 'Difference: ${signedAmountPesos(difference)}',
            ),
            maxLength: 500,
            maxLines: 3,
            onChanged: (value) => reason = value.trim(),
            validator: (_) =>
                reason.isEmpty ? 'Enter the override reason.' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (overrideForm.currentState?.validate() == true) {
                Navigator.pop(context, reason);
              }
            },
            child: const Text('Authorize and reconcile'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assignment = ref.watch(assignmentProvider(key));
    final receipts = ref.watch(receiptsProvider(key));
    final partners = ref.watch(partnersProvider);
    final cashiers = ref.watch(cashiersProvider);
    final catalog = ref.watch(catalogProvider);
    final requested = ref.watch(detailProvider(widget.id)).value;
    final header = ref.watch(entryProvider(widget.id)).value?.requisition;
    return Scaffold(
      appBar: AppBar(title: const Text('Purchase assignment')),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.page,
          children: [
            assignment.when(
              loading: () =>
                  const AppAsyncState('Loading assignment…', loading: true),
              error: (_, _) => AppAsyncState(
                'Could not load assignment. Try again.',
                retry: () => ref.invalidate(assignmentProvider(key)),
              ),
              data: (entry) {
                if (entry == null) {
                  return const AppAsyncState('Assignment unavailable.');
                }
                final a = entry.assignment;
                final agreedQuote = a.isDryPurchase && a.agreedQuoteId != null
                    ? ref.watch(agreedSellerQuoteProvider((requisitionId: widget.id,
                        assignmentId: a.id, quoteId: a.agreedQuoteId!))).value
                    : null;
                final supplier = partners.value?.suppliers
                    .where((s) => s.id == (agreedQuote?.supplierId ?? a.supplierId))
                    .firstOrNull;
                final canReceipt =
                    a.status == AssignmentStatus.issued &&
                    header?.status != RequisitionStatus.reconciled;
                final wetLine = requested?.lines
                    .where(
                      (line) =>
                          line.isWetBeans && line.itemId == wetBeansItemId,
                    )
                    .firstOrNull;
                final wetReceipts =
                    receipts.value
                        ?.where(
                          (receipt) =>
                              receipt.isWetBeans &&
                              receipt.itemId == wetBeansItemId,
                        )
                        .toList() ??
                    const <AssignmentReceipt>[];
                final wetInspectionId = a.wetPickupInspectionId;
                final wetPickup = wetInspectionId == null
                    ? null
                    : ref
                          .watch(pickupInspectionsProvider(key))
                          .value
                          ?.where(
                            (inspection) => inspection.id == wetInspectionId,
                          )
                          .firstOrNull
                          ?.wetPickup;
                final wetWeight =
                    wetPickup?.receiptId == null &&
                        a.receiptIds?.isEmpty == true
                    ? wetPickup?.weights.extractedBeanWeightG
                    : null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      a.consolidatorName,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (!a.isDryPurchase) Row(children: [
                      Flexible(child: Text('Supplier: ${a.supplierName}',
                        overflow: TextOverflow.ellipsis)),
                      if (supplier?.isNonRegular == true) ...[
                        const SizedBox(width: 8),
                        SupplierTypeChip(supplier!, compact: true),
                      ],
                    ]),
                    Text('Assigned ${dateLabel(a.assignedAt.toDate())}'),
                    AppSpacing.smallGap,
                    Wrap(
                      spacing: AppSpacing.small,
                      children: [
                        StatusBadge.assignment(a.status),
                        if (entry.pending) const PendingSyncIcon(),
                      ],
                    ),
                    AppSpacing.gap,
                    if (a.isDryPurchase)
                      SupplierQuotesPanel(
                        requisitionId: widget.id,
                        assignment: a,
                        requestedQuantityG: requested?.lines
                            .where((line) => line.id == a.dryLineId)
                            .firstOrNull
                            ?.quantityRequested,
                      ),
                    if (a.isDryPurchase && a.agreedQuoteId != null) ...[
                      PickupInspectionsPanel(
                        requisitionId: widget.id,
                        assignment: a,
                      ),
                      DryQuoteReceiptForm(
                        requisitionId: widget.id,
                        assignment: a,
                        canRecord: canReceipt,
                      ),
                      AppSpacing.gap,
                    ],
                    if (!a.isDryPurchase &&
                        (a.wetPickupInspectionId != null ||
                            wetLine != null ||
                            wetReceipts.isNotEmpty))
                      WetPickupInspectionsPanel(
                        requisitionId: widget.id,
                        assignment: a,
                        wetLineId: wetLine?.id,
                        wetReceipts: wetReceipts,
                        canRecord:
                            header?.status == RequisitionStatus.approved ||
                            header?.status == RequisitionStatus.purchased,
                      ),
                    Text(switch (a.status) {
                      AssignmentStatus.assigned =>
                        a.isDryPurchase && a.agreedQuoteId == null
                            ? 'Next: agree a quote before issuing cash.'
                            : a.isDryPurchase && supplier?.isApproved == false
                            ? 'Seller approval is required before issuing cash.'
                            : 'Next: record the cash advance for this buyer.',
                      AssignmentStatus.issued =>
                        a.closedWithoutDryPurchase
                            ? 'Return the cash advance at reconciliation.'
                            : a.isDryPurchase && a.receiptIds?.isEmpty == true
                            ? 'Complete pickup inspection and record the dried-bean payment.'
                            : header?.status == RequisitionStatus.purchased
                            ? 'Next: check delivery in Receiving, then settle the cash below.'
                            : 'Next: record the purchase receipt. Deliveries are entered in Receiving.',
                      AssignmentStatus.reconciled =>
                        'This assignment is settled.',
                    }),
                    AppSpacing.gap,
                    if (a.status == AssignmentStatus.assigned &&
                        (!a.isDryPurchase ||
                            (a.agreedQuoteId != null &&
                                supplier?.isApproved == true))) ...[
                      Text(
                        'Record cash advance',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      AppSpacing.gap,
                      Form(
                        key: cashForm,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            AppFormField(
                              label: 'Amount issued',
                              requiredField: true,
                              controller: amountIssued,
                              prefix: '₱',
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              validator: (v) => parseCentavos(v ?? '') == null
                                  ? 'Enter an amount in pesos.'
                                  : null,
                            ),
                            AppSpacing.gap,
                            cashiers.when(
                              loading: () => const AppAsyncState(
                                'Loading cashiers…',
                                loading: true,
                              ),
                              error: (_, _) => AppAsyncState(
                                'Could not load cashiers. Try again.',
                                retry: () => ref.invalidate(cashiersProvider),
                              ),
                              data: (list) => DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue:
                                    list.any(
                                      (c) =>
                                          c.id == issuedByCashierId &&
                                          c.isActive,
                                    )
                                    ? issuedByCashierId
                                    : null,
                                decoration: const InputDecoration(
                                  labelText: 'Cashier’s name *',
                                ),
                                items: [
                                  for (final c in list.where((c) => c.isActive))
                                    DropdownMenuItem(
                                      value: c.id,
                                      child: Text(c.name),
                                    ),
                                ],
                                onChanged: (id) =>
                                    setState(() => issuedByCashierId = id),
                                validator: (id) =>
                                    id == null ? 'Select a cashier.' : null,
                              ),
                            ),
                            if (cashiers.value != null &&
                                !cashiers.value!.any((c) => c.isActive))
                              const Text(
                                'No active cashiers. Ask an administrator to add one.',
                              ),
                            if (supplier?.isRegular == true) ...[
                              AppSpacing.gap,
                              AppFormField(
                                label: 'Acknowledgment receipt number',
                                requiredField: true,
                                controller: ackNo,
                                validator: (v) => v == null || v.trim().isEmpty
                                    ? 'Enter the acknowledgment receipt number.'
                                    : null,
                              ),
                            ],
                            AppSpacing.gap,
                            ElevatedButton(
                              onPressed:
                                  supplier == null ||
                                      cashiers.value == null ||
                                      !cashiers.value!.any((c) => c.isActive)
                                  ? null
                                  : () => issue(a, supplier.isRegular),
                              child: const Text('Record cash advance'),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Text(
                        'Cash issued: ${pesos(a.amountIssued ?? 0)} by ${a.issuedByName ?? 'Unknown'}',
                      ),
                      if (a.acknowledgmentReceiptNo != null)
                        Text(
                          'Acknowledgment receipt: ${a.acknowledgmentReceiptNo}',
                        ),
                      if (a.amountIssued != null)
                        PurchaseEvidenceButton(
                          requisitionId: widget.id,
                          assignment: a,
                          kind: PurchaseEvidenceKind.cashRelease,
                        ),
                      if (!a.isDryPurchase && a.acknowledgmentReceiptNo != null &&
                          supplier?.isRegular == true)
                        PurchaseEvidenceButton(
                          requisitionId: widget.id,
                          assignment: a,
                          kind: PurchaseEvidenceKind.supplierAcknowledgment,
                        ),
                      if (!a.isDryPurchase && a.amountIssued != null && supplier?.isRegular == true)
                        SupplierNoticeButton(
                          requisitionId: widget.id,
                          assignment: a,
                          kind: SupplierNoticeKind.cashAdvance,
                          phone: supplier?.phone,
                          message:
                              '${a.consolidatorName} has a cash advance for purchase ${widget.id} from ${a.supplierName}.',
                        ),
                      if (wetPickup?.weights case final weights?)
                        SupplierNoticeButton(
                          requisitionId: widget.id,
                          assignment: a,
                          kind: SupplierNoticeKind.wetPickupCopy,
                          phone: supplier?.phone,
                          message:
                              'Wet pickup ${widget.id}. Initially good pods ${formatKg(weights.goodPodWeightG)} kg. '
                              'Initially defective pods ${formatKg(weights.defectivePodWeightG)} kg. '
                              'Hidden defects ${formatKg(weights.hiddenDefectWeightG)} kg. '
                              'Extracted beans ${formatKg(weights.extractedBeanWeightG)} kg.',
                        ),
                      if (a.wetPickupInspectionId != null)
                        PurchaseEvidenceButton(
                          requisitionId: widget.id,
                          assignment: a,
                          kind: PurchaseEvidenceKind.wetSupplierConfirmation,
                        ),
                      if (a.issuedAt != null)
                        Text('Issued: ${dateLabel(a.issuedAt!.toDate())}'),
                      AppSpacing.gap,
                    ],
                    Text(
                      'Purchase receipts',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Text(
                      'A purchase receipt records what was bought. Physical arrival is recorded separately in Receiving and updates stock.',
                    ),
                    AppSpacing.smallGap,
                    receipts.when(
                      loading: () => const AppAsyncState(
                        'Loading all receipts…',
                        loading: true,
                      ),
                      error: (_, _) => AppAsyncState(
                        'Could not load complete receipts. Try again.',
                        retry: () => ref.invalidate(receiptsProvider(key)),
                      ),
                      data: (lines) => Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (lines.isEmpty)
                            AppAsyncState(
                              a.closedWithoutDryPurchase
                                  ? 'No purchase recorded. Return the cash advance at reconciliation.'
                                  : 'No receipt lines yet.',
                            ),
                          for (final line in lines) ...[
                            AppListRow(
                              title: line.itemName,
                              subtitle:
                                  'Receipt ${line.receiptNo} · ${quantityLabel(line.quantity, line.pricingUnit)} × ${priceLabel(line.unitPrice, line.pricingUnit)} = ${amountPesos(receiptAmount(line))}\n${line.arrivalStatus}: ${quantityLabel(line.receivedQuantity, line.pricingUnit)} of ${quantityLabel(line.quantity, line.pricingUnit)}',
                            ),
                            _ReceiptHistory(
                              requisitionId: widget.id,
                              assignmentId: a.id,
                              receipt: line,
                            ),
                            PurchaseEvidenceButton(
                              requisitionId: widget.id,
                              assignment: a,
                              kind: PurchaseEvidenceKind.receipt,
                              receiptId: line.id,
                            ),
                            AppSpacing.smallGap,
                          ],
                          Text(
                            'Receipt total: ${amountPesos(receiptTotal(lines))}',
                          ),
                          AppSpacing.gap,
                          if (a.status == AssignmentStatus.reconciled) ...[
                            Text(
                              'Cash returned: ${pesos(a.amountReturned ?? 0)} by ${a.reconciledByName ?? 'Unknown'}',
                            ),
                            Text(
                              'Difference: ${signedAmountPesos(a.cashDifferenceCentavos == null ? cashDifference(a.amountIssued ?? 0, lines, a.amountReturned ?? 0) : BigInt.from(a.cashDifferenceCentavos!))}',
                            ),
                            if (a.cashOverrideReason case final reason?)
                              Text('Override by ${a.cashOverrideBy}: $reason'),
                            if (a.reconciledAt != null)
                              Text(
                                'Settled: ${dateLabel(a.reconciledAt!.toDate())}',
                              ),
                          ] else if (header?.status ==
                                  RequisitionStatus.purchased &&
                              (lines.isNotEmpty ||
                                  a.closedWithoutDryPurchase)) ...[
                            Text(
                              'Reconcile',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            AppSpacing.gap,
                            Form(
                              key: reconcileForm,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  AppFormField(
                                    label: 'Amount returned',
                                    requiredField: true,
                                    controller: amountReturned,
                                    prefix: '₱',
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    validator: (v) =>
                                        parseCentavos(v ?? '') == null
                                        ? 'Enter an amount in pesos.'
                                        : null,
                                  ),
                                  AppSpacing.gap,
                                  cashiers.when(
                                    loading: () => const AppAsyncState(
                                      'Loading cashiers…',
                                      loading: true,
                                    ),
                                    error: (_, _) => AppAsyncState(
                                      'Could not load cashiers. Try again.',
                                      retry: () =>
                                          ref.invalidate(cashiersProvider),
                                    ),
                                    data: (list) =>
                                        DropdownButtonFormField<String>(
                                          isExpanded: true,
                                          initialValue:
                                              list.any(
                                                (c) =>
                                                    c.id ==
                                                        reconciledByCashierId &&
                                                    c.isActive,
                                              )
                                              ? reconciledByCashierId
                                              : null,
                                          decoration: const InputDecoration(
                                            labelText: 'Reconciled by *',
                                          ),
                                          items: [
                                            for (final c in list.where(
                                              (c) => c.isActive,
                                            ))
                                              DropdownMenuItem(
                                                value: c.id,
                                                child: Text(c.name),
                                              ),
                                          ],
                                          onChanged: (id) => setState(
                                            () => reconciledByCashierId = id,
                                          ),
                                          validator: (id) => id == null
                                              ? 'Select a cashier.'
                                              : null,
                                        ),
                                  ),
                                  AppSpacing.gap,
                                  Text(
                                    'Difference: ${signedAmountPesos(cashDifference(a.amountIssued ?? 0, lines, parseCentavos(amountReturned.text) ?? 0))}',
                                    style: TextStyle(
                                      color:
                                          cashDifference(
                                                a.amountIssued ?? 0,
                                                lines,
                                                parseCentavos(
                                                      amountReturned.text,
                                                    ) ??
                                                    0,
                                              ) ==
                                              BigInt.zero
                                          ? Theme.of(context)
                                                .colorScheme
                                                .onSurface
                                          : Theme.of(context).colorScheme.error,
                                    ),
                                  ),
                                  AppSpacing.smallGap,
                                  if (parseCentavos(amountReturned.text) ==
                                          null ||
                                      cashiers.value?.any(
                                            (c) =>
                                                c.id == reconciledByCashierId &&
                                                c.isActive,
                                          ) !=
                                          true)
                                    Text(
                                      'Enter the amount returned and choose who reconciled.',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                  ElevatedButton(
                                    onPressed:
                                        busy ||
                                            parseCentavos(
                                                  amountReturned.text,
                                                ) ==
                                                null ||
                                            cashiers.value?.any(
                                                  (c) =>
                                                      c.id ==
                                                          reconciledByCashierId &&
                                                      c.isActive,
                                                ) !=
                                                true ||
                                            cashiers.value == null ||
                                            !cashiers.value!.any(
                                              (c) => c.isActive,
                                            )
                                        ? null
                                        : () => reconcile(a, lines),
                                    child: const Text('Reconcile assignment'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (canReceipt && !a.isDryPurchase) ...[
                      AppSpacing.gap,
                      Text(
                        'Record purchase receipt',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      AppSpacing.gap,
                      catalog.when(
                        loading: () => const AppAsyncState(
                          'Loading inventory…',
                          loading: true,
                        ),
                        error: (_, _) => AppAsyncState(
                          'Could not load inventory. Try again.',
                          retry: () => ref.invalidate(catalogProvider),
                        ),
                        data: (data) {
                          if (!receiptPrefilled &&
                              requested != null &&
                              entries.length == 1 &&
                              entries.first.itemId == null &&
                              entries.first.quantity.text.isEmpty &&
                              entries.first.price.text.isEmpty) {
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (mounted && !receiptPrefilled) {
                                setState(
                                  () => fillReceiptFromRequest(
                                    requested,
                                    data.items,
                                  ),
                                );
                              }
                            });
                          }
                          final quickReceipt = requested?.lines.length == 1 &&
                              receiptPrefilled &&
                              !editReceiptDetails &&
                              entries.length == 1 &&
                              entries.first.itemId != null &&
                              (entries.first.itemId == wetBeansItemId ||
                                  data.items.any((item) => item.id == entries.first.itemId)) &&
                              (entries.first.itemId == wetBeansItemId
                                  ? wetWeight != null
                                  : entries.first.quantity.text.isNotEmpty) &&
                              parseCentavos(entries.first.price.text) != null;
                          return Form(
                            key: receiptForm,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (data.cached)
                                  const Text('Showing cached inventory.'),
                                if (requested != null && !quickReceipt)
                                  TextButton.icon(
                                    onPressed: () => setState(
                                      () => fillReceiptFromRequest(
                                        requested,
                                        data.items,
                                      ),
                                    ),
                                    icon: const Icon(Icons.copy),
                                    label: const Text('Fill from requisition'),
                                  ),
                                AppFormField(
                                  label: 'Receipt number',
                                  requiredField: true,
                                  controller: receiptNo,
                                  validator: (v) =>
                                      v == null || v.trim().isEmpty
                                      ? 'Enter the receipt number.'
                                      : null,
                                ),
                                if (quickReceipt) ...[
                                  AppSpacing.gap,
                                  Text('Item: ${entries.first.itemId == wetBeansItemId ? wetBeansName : data.items.where((item) => item.id == entries.first.itemId).firstOrNull?.name ?? 'Unknown item'}'),
                                  Text('Quantity: ${entries.first.itemId == wetBeansItemId ? '${formatKg(wetWeight!)} kg' : entries.first.quantity.text}'),
                                  Text('Price: ₱${entries.first.price.text} ${entries.first.itemId == wetBeansItemId || data.items.where((item) => item.id == entries.first.itemId).firstOrNull?.unit == InventoryUnit.g ? 'per kg' : 'per piece'}'),
                                  const Text('Confirm the actual quantity and price match the purchase.'),
                                  TextButton.icon(
                                    onPressed: () => setState(() => editReceiptDetails = true),
                                    icon: const Icon(Icons.edit_outlined),
                                    label: const Text('Change item, quantity, or price'),
                                  ),
                                ],
                                if (!quickReceipt) for (var i = 0; i < entries.length; i++) ...[
                                  AppSpacing.gap,
                                  DropdownButtonFormField<String>(
                                    key: ValueKey(entries[i]),
                                    isExpanded: true,
                                    initialValue: entries[i].itemId,
                                    decoration: const InputDecoration(
                                      labelText: 'Inventory item *',
                                    ),
                                    items: [
                                      const DropdownMenuItem(
                                        value: wetBeansItemId,
                                        child: Text(wetBeansName),
                                      ),
                                      for (final item in data.items.where(
                                        (item) =>
                                            item.category !=
                                            InventoryCategory.bean,
                                      ))
                                        DropdownMenuItem(
                                          value: item.id,
                                          child: Text(item.name),
                                        ),
                                    ],
                                    onChanged: (id) => setState(() {
                                      entries[i].itemId = id;
                                      entries[i].quantity.clear();
                                      entries[i].price.clear();
                                    }),
                                    validator: (id) => id == null
                                        ? 'Select an inventory item.'
                                        : null,
                                  ),
                                  AppSpacing.smallGap,
                                  if (entries[i].itemId == wetBeansItemId)
                                    Text(
                                      wetWeight == null
                                          ? 'Wet-bean payment requires pickup QA and an open first receipt.'
                                          : 'Payable extracted beans ${formatKg(wetWeight)} kg',
                                    )
                                  else
                                    AppFormField(
                                      label:
                                          entries[i].itemId == wetBeansItemId ||
                                              data.items
                                                      .where(
                                                        (item) =>
                                                            item.id ==
                                                            entries[i].itemId,
                                                      )
                                                      .firstOrNull
                                                      ?.unit ==
                                                  InventoryUnit.g
                                          ? 'Purchased weight (kg)'
                                          : 'Purchased quantity (pieces)',
                                      requiredField: true,
                                      controller: entries[i].quantity,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      onChanged: (_) => setState(() {}),
                                      validator: (v) {
                                        final weight =
                                            entries[i].itemId ==
                                                wetBeansItemId ||
                                            data.items
                                                    .where(
                                                      (item) =>
                                                          item.id ==
                                                          entries[i].itemId,
                                                    )
                                                    .firstOrNull
                                                    ?.unit ==
                                                InventoryUnit.g;
                                        return (weight
                                                        ? parseKgToGrams(v)
                                                        : int.tryParse(
                                                                (v ?? '')
                                                                    .trim(),
                                                              ) ??
                                                              0) ==
                                                    null ||
                                                (weight
                                                        ? parseKgToGrams(v) ?? 0
                                                        : int.tryParse(
                                                                (v ?? '')
                                                                    .trim(),
                                                              ) ??
                                                              0) <=
                                                    0
                                            ? 'Enter a positive ${weight ? 'weight in kg' : 'whole quantity'}.'
                                            : null;
                                      },
                                    ),
                                  AppSpacing.smallGap,
                                  AppFormField(
                                    label:
                                        entries[i].itemId == wetBeansItemId ||
                                            data.items
                                                    .where(
                                                      (item) =>
                                                          item.id ==
                                                          entries[i].itemId,
                                                    )
                                                    .firstOrNull
                                                    ?.unit ==
                                                InventoryUnit.g
                                        ? 'Actual price per kg'
                                        : 'Actual price per piece',
                                    requiredField: true,
                                    controller: entries[i].price,
                                    onChanged: (_) => setState(() {}),
                                    prefix: '₱',
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    validator: (v) =>
                                        parseCentavos(v ?? '') == null
                                        ? 'Enter a price in pesos.'
                                        : null,
                                  ),
                                  if (entries[i].itemId != null)
                                    Builder(
                                      builder: (context) {
                                        final item = data.items
                                            .where(
                                              (candidate) =>
                                                  candidate.id ==
                                                  entries[i].itemId,
                                            )
                                            .firstOrNull;
                                        final weight =
                                            entries[i].itemId ==
                                                wetBeansItemId ||
                                            item?.unit == InventoryUnit.g;
                                        final quantity =
                                            entries[i].itemId == wetBeansItemId
                                            ? wetWeight
                                            : weight
                                            ? parseKgToGrams(
                                                entries[i].quantity.text,
                                              )
                                            : int.tryParse(
                                                entries[i].quantity.text,
                                              );
                                        final price = parseCentavos(
                                          entries[i].price.text,
                                        );
                                        return quantity == null ||
                                                quantity <= 0 ||
                                                price == null
                                            ? const SizedBox.shrink()
                                            : Text(
                                                'Receipt line total: ${amountPesos(pricedAmount(quantity, price, weight ? 'kg' : 'pcs'))}',
                                              );
                                      },
                                    ),
                                  if (entries.length > 1)
                                    TextButton(
                                      onPressed: () => setState(() {
                                        final removed = entries.removeAt(i);
                                        WidgetsBinding.instance
                                            .addPostFrameCallback(
                                              (_) => removed.dispose(),
                                            );
                                      }),
                                      child: const Text('Remove line'),
                                    ),
                                ],
                                Text(
                                  'New receipt total: ${amountPesos(entries.fold(BigInt.zero, (sum, entry) {
                                    final item = data.items.where((candidate) => candidate.id == entry.itemId).firstOrNull;
                                    final weight = entry.itemId == wetBeansItemId || item?.unit == InventoryUnit.g;
                                    final quantity = entry.itemId == wetBeansItemId
                                        ? wetWeight
                                        : weight
                                        ? parseKgToGrams(entry.quantity.text)
                                        : int.tryParse(entry.quantity.text);
                                    final price = parseCentavos(entry.price.text);
                                    return quantity == null || quantity <= 0 || price == null ? sum : sum + pricedAmount(quantity, price, weight ? 'kg' : 'pcs');
                                  }))}',
                                ),
                                if (!quickReceipt) TextButton.icon(
                                  onPressed:
                                      entries.length >= maxReceiptLinesPerSave
                                      ? null
                                      : () => setState(
                                          () => entries.add(_ReceiptEntry()),
                                        ),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add line'),
                                ),
                                ElevatedButton(
                                  onPressed:
                                      busy || entries.any(
                                            (entry) =>
                                                entry.itemId == wetBeansItemId,
                                          ) &&
                                          wetWeight == null
                                      ? null
                                      : () => addReceipt(
                                          a,
                                          data.items,
                                          wetWeight,
                                        ),
                                  child: const Text('Save purchase receipt'),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ReceiptHistory extends ConsumerWidget {
  const _ReceiptHistory({
    required this.requisitionId,
    required this.assignmentId,
    required this.receipt,
  });
  final String requisitionId;
  final String assignmentId;
  final AssignmentReceipt receipt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (
      id: requisitionId,
      assignmentId: assignmentId,
      receiptId: receipt.id,
    );
    final receiptPath =
        'requisitions/$requisitionId/assignments/$assignmentId/receipts/${receipt.id}';
    final deliveries = ref.watch(receivingsProvider(key));
    final movements = ref.watch(receiptMovementsProvider(receiptPath));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        deliveries.when(
          loading: () => const Text('Loading deliveries…'),
          error: (_, _) => const Text('Could not load deliveries. Try again.'),
          data: (events) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (events.isEmpty && receipt.receivedQuantity == 0)
                const Text('No deliveries recorded.'),
              if (events.isEmpty && receipt.receivedQuantity > 0)
                const Text(
                  'Previously received; individual delivery records are unavailable.',
                ),
              DeliveryHistory(events: events, pricingUnit: receipt.pricingUnit),
            ],
          ),
        ),
        movements.when(
          loading: () => const Text('Loading linked stock movements…'),
          error: (_, _) => const Text('Could not load stock movements. Try again.'),
          data: (items) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (items.isEmpty) const Text('No stock movement linked yet.'),
              for (final movement in items)
                Text(
                  'Stock ${movement.type.wireValue}: ${movement.quantity} · ${movement.reason}',
                ),
            ],
          ),
        ),
      ],
    );
  }
}
