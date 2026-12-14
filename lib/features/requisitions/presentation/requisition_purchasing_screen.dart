import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/record_ui.dart'
    show StatusChip, requisitionRecordStatus;
import '../../../core/widgets/procurement_ui.dart';
import '../../../models/consolidator.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/supplier.dart';
import '../../../models/requisition_item.dart';
import '../requisition_providers.dart';
import 'requisition_assignment_screen.dart';
import '../../suppliers/presentation/supplier_management_screen.dart';
import '../../suppliers/presentation/supplier_type_chip.dart';
import '../../receiving/presentation/receiving_screen.dart';

class RequisitionPurchasingScreen extends ConsumerStatefulWidget {
  const RequisitionPurchasingScreen(this.id, {super.key});
  final String id;
  @override
  ConsumerState<RequisitionPurchasingScreen> createState() =>
      _PurchasingState();
}

class _PurchasingState extends ConsumerState<RequisitionPurchasingScreen> {
  final form = GlobalKey<FormState>();
  String? consolidatorId, supplierId, dryLineId;
  String supplierSearch = '';
  bool busy = false;

  Future<void> assign(
    Consolidator consolidator,
    Supplier? supplier,
    RequisitionItem? dryLine,
  ) async {
    if (busy || !form.currentState!.validate()) return;
    final actor = ref.read(staffProvider).value;
    final header = ref.read(entryProvider(widget.id)).value?.requisition;
    if (actor == null || header == null) return;
    if (!await confirmAction(
          context,
          'Assign consolidator?',
          supplier == null ? '${consolidator.name} will buy dried beans.' : '${consolidator.name} will buy from ${supplier.name}.',
          'Assign',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      final assignmentId = await ref.read(requisitionsProvider)
          .assign(header, actor, consolidator, supplier, dryLine: dryLine);
      if (!mounted) return;
      ref.invalidate(assignmentsProvider(widget.id));
      appMessage(dryLine == null
          ? 'Consolidator assigned. Record the cash advance and purchase receipt next.'
          : 'Consolidator assigned. Agree a seller quote, then record cash, pickup inspection, and receipt.');
      await Navigator.push(context, MaterialPageRoute(
        builder: (_) => RequisitionAssignmentScreen(widget.id, assignmentId),
      ));
      if (mounted) ref.invalidate(assignmentsProvider(widget.id));
    } catch (_) {
      if (mounted) appMessage('Could not assign consolidator. Try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> markDone() async {
    final actor = ref.read(staffProvider).value;
    final header = ref.read(entryProvider(widget.id)).value?.requisition;
    if (actor == null || header == null) return;
    if (!await confirmAction(
          context,
          'Mark purchasing done?',
          'Receipts can still be recorded on issued assignments. Reconciliation follows.',
          'Mark done',
        ) ||
        !mounted) {
      return;
    }
    try {
      await ref.read(requisitionsProvider).markPurchased(header, actor);
      if (mounted) appMessage('Purchasing marked done.');
    } catch (_) {
      if (mounted) appMessage('Could not mark purchasing done. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = ref.watch(entryProvider(widget.id));
    final partners = ref.watch(partnersProvider);
    final assignments = ref.watch(assignmentsProvider(widget.id));
    final actor = ref.watch(staffProvider).value;
    final requested = ref.watch(detailProvider(widget.id));
    final requestLines = requested.value?.lines;
    final dryLines =
        requestLines?.where((line) => line.kind == 'dryBeans').toList() ?? [];
    final needsDrySelection =
        dryLines.isNotEmpty &&
        requestLines?.every((line) => line.kind == 'dryBeans') == true;
    final dryLine = dryLines.where((line) => line.id == dryLineId).firstOrNull ??
        (needsDrySelection && dryLines.length == 1 ? dryLines.single : null);
    final selectedDryPurchase = dryLine != null || needsDrySelection;
    final hasPurchaseProof =
        assignments.value?.any(
          (assignment) =>
              assignment.status == AssignmentStatus.issued &&
              assignment.amountIssued != null &&
              (assignment.receiptIds?.isNotEmpty == true ||
                  assignment.closedWithoutDryPurchase),
        ) ??
        false;
    return Scaffold(
      appBar: AppBar(title: const Text('Purchasing')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
          children: [
            entry.when(
              loading: () =>
                  const AppAsyncState('Loading requisition…', loading: true),
              error: (_, _) => AppAsyncState(
                'Could not load requisition. Try again.',
                retry: () => ref.invalidate(entryProvider(widget.id)),
              ),
              data: (value) {
                if (value == null) {
                  return const AppAsyncState('Requisition unavailable.');
                }
                final header = value.requisition;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    NextStepBanner(switch (header.status) {
                      RequisitionStatus.approved =>
                        assignments.value == null
                            ? 'Loading the next purchasing step…'
                            : assignments.value!.isEmpty
                            ? selectedDryPurchase
                                  ? 'Next: assign a consolidator below. The assignment then opens the seller quote, cash, pickup inspection, and receipt steps.'
                                  : 'Next: choose a consolidator and supplier below.'
                            : 'Next: open an assignment to issue cash and record receipts. Mark purchasing done when the purchase is recorded.',
                      RequisitionStatus.purchased => 'Purchase recorded. When the items physically arrive, record their arrival in Receiving so stock is updated. Then settle the cash.',
                      RequisitionStatus.reconciled =>
                        'Purchasing and cash settlement are complete.',
                      _ => 'This request is not ready for purchasing.',
                    }),
                    AppSpacing.smallGap,
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            header.requisitionNo,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: AppSpacing.small,
                            children: [
                              StatusChip(
                                status: requisitionRecordStatus(header.status),
                              ),
                              if (value.pending) const PendingSyncIcon(),
                            ],
                          ),
                        ],
                      ),
                    ),
                    AppSpacing.gap,
                    RequisitionProgress(
                      status: requisitionRecordStatus(header.status),
                    ),
                    AppSpacing.gap,
                    if (header.status == RequisitionStatus.approved &&
                        (header.assignmentIds?.isNotEmpty == true ||
                            assignments.value?.isNotEmpty == true))
                      const AppCard(child: Text(
                        'A consolidator is already assigned to this purchase request. Open the assignment below to continue.',
                      )),
                    if (header.status == RequisitionStatus.approved &&
                        header.assignmentIds?.isNotEmpty != true &&
                        assignments.value?.isEmpty == true) ...[
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SectionHeader(
                              'Step 1 · Assign consolidator',
                              action: IconButton(
                                tooltip: 'Refresh names',
                                onPressed: () =>
                                    ref.invalidate(partnersProvider),
                                icon: const Icon(Icons.refresh),
                              ),
                            ),
                            AppSpacing.smallGap,
                            partners.when(
                              loading: () => const AppAsyncState(
                                'Loading partners…',
                                loading: true,
                              ),
                              error: (_, _) => AppAsyncState(
                                'Could not load partners. Try again.',
                                retry: () => ref.invalidate(partnersProvider),
                              ),
                              data: (data) => Form(
                                key: form,
                                child: Column(
                                  children: [
                                    if (data.cached)
                                      const Text(
                                        'Showing cached partners. Confirm details before assigning.',
                                      ),
                                    if (!data.consolidators.any(
                                      (c) => c.isActive,
                                    ))
                                      const Text(
                                        'No active consolidators. Ask an administrator to add one.',
                                      ),
                                    if (needsDrySelection && dryLines.length == 1)
                                      Text('Dried-bean line: ${dryLines.single.itemName}'),
                                    if (dryLines.length > 1 ||
                                        (dryLines.isNotEmpty && !needsDrySelection)) ...[
                                      DropdownButtonFormField<String>(
                                        initialValue: dryLine?.id,
                                        isExpanded: true,
                                        decoration: const InputDecoration(
                                          labelText: 'Purchase line',
                                        ),
                                        items: [
                                          if (!needsDrySelection)
                                            const DropdownMenuItem(
                                              value: '',
                                              child: Text(
                                                'Wet beans or other items',
                                              ),
                                            ),
                                          for (final line in dryLines)
                                            DropdownMenuItem(
                                              value: line.id,
                                              child: Text(line.itemName),
                                            ),
                                        ],
                                        onChanged: (id) => setState(() {
                                          dryLineId = id;
                                          supplierId = null;
                                        }),
                                        validator: (_) =>
                                            needsDrySelection && dryLine == null
                                            ? 'Select a dried-bean line.'
                                            : null,
                                      ),
                                      AppSpacing.gap,
                                    ],
                                    DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      initialValue: consolidatorId,
                                      decoration: const InputDecoration(
                                        labelText: 'Consolidator *',
                                      ),
                                      items: [
                                        for (final c
                                            in data.consolidators.where(
                                              (c) => c.isActive,
                                            ))
                                          DropdownMenuItem(
                                            value: c.id,
                                            child: Text(c.name),
                                          ),
                                      ],
                                      onChanged: (id) =>
                                          setState(() => consolidatorId = id),
                                      validator: (id) => id == null
                                          ? 'Select a consolidator.'
                                          : null,
                                    ),
                                    AppSpacing.gap,
                                    if (dryLine == null && !needsDrySelection && data.suppliers.where((s) => s.isActive).length > 12)
                                      TextField(
                                        decoration: const InputDecoration(labelText: 'Search suppliers', prefixIcon: Icon(Icons.search)),
                                        onChanged: (value) => setState(() => supplierSearch = value),
                                      ),
                                    if (dryLine == null && !needsDrySelection) DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      key: ValueKey('${dryLineId ?? ''}_${supplierId ?? ''}_${data.suppliers.length}'),
                                      initialValue:
                                          data.suppliers.any(
                                            (s) =>
                                                s.id == supplierId &&
                                                s.isActive,
                                          )
                                          ? supplierId
                                          : null,
                                      decoration: const InputDecoration(labelText: 'Supplier *'),
                                      items: [
                                        for (final group in ['regular', 'non_regular']) ...[
                                          DropdownMenuItem<String>(enabled: false, value: 'header_$group',
                                            child: Text(group == 'regular' ? 'Regular suppliers' : 'Non-regular suppliers')),
                                        for (final s in data.suppliers.where((s) => s.isActive &&
                                            s.supplierType == group && (s.id == supplierId || s.name.toLowerCase().contains(supplierSearch.trim().toLowerCase()))))
                                          DropdownMenuItem(
                                            value: s.id,
                                            child: Row(children: [Expanded(child: Text(s.name, overflow: TextOverflow.ellipsis)),
                                              if (s.isNonRegular) SupplierTypeChip(s, compact: true)]),
                                          ),
                                        ],
                                        if (actor?.role == UserRole.admin)
                                          const DropdownMenuItem(value: 'add_supplier', child: Text('+ Add new supplier')),
                                      ],
                                      onChanged: (id) async {
                                        if (id == 'add_supplier') {
                                          final added = await openSupplierForm(context, ref.read(suppliersProvider), sheet: true);
                                          if (added == null || !mounted) return;
                                          ref.invalidate(partnersProvider);
                                          await ref.read(partnersProvider.future);
                                          if (mounted) setState(() => supplierId = added);
                                        } else {
                                          setState(() => supplierId = id);
                                        }
                                      },
                                      validator: (id) => id == null
                                          ? 'Select a supplier.'
                                          : null,
                                    ),
                                    if (dryLine == null && actor?.role != UserRole.admin)
                                      const Text('Supplier not listed? Ask an admin to add them.'),
                                    AppSpacing.gap,
                                    PrimaryButton(
                                      'Assign consolidator and continue',
                                      icon: Icons.person_add_alt_outlined,
                                      onPressed:
                                          busy ||
                                              consolidatorId == null ||
                                              requestLines == null ||
                                              (needsDrySelection &&
                                                  dryLine == null) ||
                                              (!selectedDryPurchase && !data.suppliers.any(
                                                (s) =>
                                                    s.id == supplierId &&
                                                    s.isActive,
                                              ))
                                          ? null
                                          : () => assign(
                                              data.consolidators.firstWhere(
                                                (c) => c.id == consolidatorId,
                                              ),
                                              selectedDryPurchase ? null : data.suppliers.firstWhere((s) => s.id == supplierId),
                                              dryLine,
                                            ),
                                    ),
                                    if (consolidatorId == null ||
                                        (!selectedDryPurchase && supplierId == null) ||
                                        (needsDrySelection && dryLine == null))
                                      Text(
                                        selectedDryPurchase
                                            ? 'Choose a consolidator${dryLine == null ? ' and dried-bean line' : ''}.'
                                            : 'Choose a consolidator and supplier.',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.gap,
                    ],
                  ],
                );
              },
            ),
            const SectionHeader('Step 2 · Seller quote, cash, and purchase receipt'),
            AppSpacing.smallGap,
            assignments.when(
              loading: () =>
                  const AppAsyncState('Loading assignments…', loading: true),
              error: (_, _) => AppAsyncState(
                'Could not load all assignments. Try again.',
                retry: () => ref.invalidate(assignmentsProvider(widget.id)),
              ),
              data: (list) => list.isEmpty
                  ? const AppCard(child: Text('No consolidators assigned yet.'))
                  : Column(
                      children: [
                        for (final a in list) ...[
                          AppListRow(
                            title: a.consolidatorName,
                            subtitle:
                                '${a.isDryPurchase ? 'Dried beans' : 'Supplier: ${a.supplierName}'} · ${switch (a.status) {
                                  AssignmentStatus.assigned => a.isDryPurchase ? (a.agreedQuoteId == null ? 'Dried beans · Needs quote' : 'Dried beans · Quote agreed') : 'Needs cash advance',
                                  AssignmentStatus.issued => a.closedWithoutDryPurchase
                                      ? 'Closed without purchase'
                                      : a.receiptIds?.isNotEmpty == true
                                      ? 'Purchase receipt recorded'
                                      : 'Cash issued · receipt needed',
                                  AssignmentStatus.reconciled => 'Settled',
                                }}',
                            footer: !a.isDryPurchase && partners.value?.suppliers.any((s) => s.id == a.supplierId && s.isNonRegular) == true
                                ? SupplierTypeChip(partners.value!.suppliers.firstWhere((s) => s.id == a.supplierId), compact: true)
                                : null,
                            onTap: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RequisitionAssignmentScreen(
                                    widget.id,
                                    a.id,
                                  ),
                                ),
                              );
                              if (mounted) {
                                ref.invalidate(assignmentsProvider(widget.id));
                              }
                            },
                          ),
                          AppSpacing.smallGap,
                        ],
                      ],
                    ),
            ),
            AppSpacing.gap,
            if (entry.value?.requisition.status == RequisitionStatus.purchased ||
                entry.value?.requisition.status == RequisitionStatus.reconciled)
              AppCard(child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SectionHeader('Step 4 · Record physical arrival'),
                  const Text('A purchase receipt records what was bought. Record the quantity that actually arrives in Receiving to update stock.'),
                  AppSpacing.smallGap,
                  SecondaryButton('Open Receiving',
                    icon: Icons.inventory_2_outlined,
                    onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const ReceivingScreen()))),
                ],
              )),
            if (entry.value?.requisition.status == RequisitionStatus.approved &&
                actor?.role == UserRole.procurementOfficer)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionHeader('Step 3 · Mark purchasing done'),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(
                          hasPurchaseProof
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          color: hasPurchaseProof ? Colors.green : Colors.grey,
                        ),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'Cash advance and receipt recorded, or rejected dry purchase closed',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SecondaryButton(
                      'Mark purchasing done',
                      onPressed: hasPurchaseProof ? markDone : null,
                      icon: Icons.task_alt_outlined,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
