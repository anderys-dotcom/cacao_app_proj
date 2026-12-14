import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/app_list_row.dart';
import '../../../core/widgets/record_ui.dart'
    show StatusChip, requisitionRecordStatus, displayDateTime;
import '../../../core/widgets/procurement_ui.dart';
import '../../../data/requisitions_repository.dart';
import '../../../data/weekly_purchasing.dart';
import '../../../models/firestore_enums.dart';
import '../requisition_pdf.dart';
import '../requisition_providers.dart';
import '../requisition_values.dart';
import '../../../models/requisition.dart';
import '../../../models/requisition_review.dart';
import '../../../models/requisition_assignment.dart';
import '../../../core/widgets/scan_page_list.dart';
import 'requisition_scan_screen.dart';
import 'requisition_review_screen.dart';
import 'requisition_form_screen.dart';
import 'requisition_purchasing_screen.dart';
import 'requisition_assignment_screen.dart';

class RequisitionDetailScreen extends ConsumerStatefulWidget {
  const RequisitionDetailScreen(this.id, {super.key});
  final String id;
  @override
  ConsumerState<RequisitionDetailScreen> createState() => _DetailState();
}

class _DetailState extends ConsumerState<RequisitionDetailScreen> {
  bool busy = false;

  Future<void> submit(SavedRequisition saved) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      if (!await confirmAction(
            context,
            'Submit requisition?',
            'Submitting locks the draft for review.',
            'Submit',
          ) ||
          !mounted) {
        return;
      }
      final actor = ref.read(staffProvider).requireValue!;
      final messenger = ScaffoldMessenger.of(context);
      final commit = ref.read(requisitionsProvider).submit(saved, actor);
      unawaited(
        commit.catchError((Object _) {
          if (messenger.mounted) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  'Submission of ${saved.header.requisitionNo} failed. Reopen the draft.',
                ),
              ),
            );
          }
        }),
      );
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        appMessage('Could not submit the draft. Try again.', context: context);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> export(SavedRequisition saved, bool print) async {
    setState(() => busy = true);
    try {
      if (print) {
        await Printing.layoutPdf(
          name: saved.header.requisitionNo,
          onLayout: (format) => requisitionPdf(saved, format: format),
        );
      } else {
        await Printing.sharePdf(
          bytes: await requisitionPdf(saved),
          filename: '${saved.header.requisitionNo}.pdf',
        );
      }
    } catch (_) {
      if (mounted) {
        appMessage('Could not open the PDF. Try again.', context: context);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> resolve(Requisition header, {required bool revise}) async {
    if (busy) return;
    final action = revise ? 'Send back for revision' : 'Cancel requisition';
    final confirmed = await confirmAction(
      context,
      '$action?',
      revise
          ? 'A procurement officer will be able to edit and resubmit this draft.'
          : 'This closes the requisition. Its review history will remain available.',
      action,
    );
    if (!mounted || !confirmed) return;
    final actor = ref.read(staffProvider).value;
    if (actor == null) return;
    final commit = ref
        .read(requisitionsProvider)
        .resolveDenial(header, actor, returnForRevision: revise);
    unawaited(
      commit.catchError((Object _) {
        if (mounted) {
          appMessage(
            'Could not sync $action. Reopen the requisition.',
            context: context,
          );
        }
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(staffProvider).value;
    if (actor == null) {
      return const Scaffold(
        body: AppAsyncState('A staff session is required.'),
      );
    }
    final header = ref.watch(entryProvider(widget.id));
    final detail = ref.watch(detailProvider(widget.id));
    final activeDraft =
        header.value?.requisition.status == RequisitionStatus.draft &&
            actor.role == UserRole.procurementOfficer &&
            !detail.isLoading &&
            !detail.hasError
        ? detail.value
        : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          MediaQuery.textScalerOf(context).scale(16) > 24
              ? 'Request'
              : 'Requisition details',
        ),
      ),
      bottomNavigationBar: activeDraft == null
          ? null
          : StickyBottomBar(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PrimaryButton(
                    'Submit',
                    icon: Icons.send_outlined,
                    onPressed: busy ? null : () => submit(activeDraft),
                  ),
                  const SizedBox(height: 8),
                  SecondaryButton(
                    'Edit draft',
                    icon: Icons.edit_outlined,
                    onPressed: busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  RequisitionFormScreen(original: activeDraft),
                            ),
                          ),
                  ),
                ],
              ),
            ),
      body: SafeArea(
        child: header.when(
          skipLoadingOnRefresh: false,
          skipLoadingOnReload: false,
          loading: () =>
              const AppAsyncState('Loading requisition…', loading: true),
          error: (_, _) => AppAsyncState(
            'Could not load the requisition. Check your connection and retry.',
            retry: () => ref.invalidate(entryProvider(widget.id)),
          ),
          data: (entry) {
            if (entry == null) {
              return const AppAsyncState('Requisition unavailable.');
            }
            final h = entry.requisition;
            final saved = !detail.isLoading && !detail.hasError
                ? detail.value
                : null;
            final total = saved?.lines.fold(
              BigInt.zero,
              (sum, line) => sum + lineAmount(line),
            );
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              children: [
                NextStepBanner(switch (h.status) {
                  RequisitionStatus.draft =>
                    'Next: check the items and submit this request for review.',
                  RequisitionStatus.submitted =>
                    'Next: a manager reviews this request.',
                  RequisitionStatus.approved => 'Next: open Purchasing to assign a consolidator and supplier.',
                  RequisitionStatus.denied =>
                    'Next: send this back for changes or cancel it.',
                  RequisitionStatus.purchased => 'Next: record deliveries in Receiving, then settle the cash in Purchasing.',
                  RequisitionStatus.reconciled => 'This purchase is complete.',
                  RequisitionStatus.cancelled => 'This request was cancelled.',
                }),
                AppSpacing.gap,
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.requisitionNo,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Wrap(
                        spacing: AppSpacing.small,
                        children: [
                          StatusChip(status: requisitionRecordStatus(h.status)),
                          if (entry.pending) const PendingSyncIcon(),
                        ],
                      ),
                    ],
                  ),
                ),
                AppSpacing.gap,
                RequisitionProgress(
                  status: requisitionRecordStatus(h.status),
                  compact: true,
                ),
                AppSpacing.gap,
                if (detail.isLoading)
                  const AppAsyncState('Loading all line items…', loading: true),
                if (detail.hasError)
                  AppAsyncState(
                    'Could not load all line items. Check your connection and retry.',
                    retry: () => ref.invalidate(detailProvider(widget.id)),
                  ),
                if (saved != null) ...[
                  Text(
                    'Requested items',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  AppSpacing.smallGap,
                  for (final line in saved.lines) ...[
                    AppListRow(
                      title: line.itemName,
                      subtitle:
                          '${quantityLabel(line.quantityRequested, line.pricingUnit)} × ${priceLabel(line.estimatedUnitPrice, line.pricingUnit)} · ${amountPesos(lineAmount(line))}',
                    ),
                    AppSpacing.smallGap,
                  ],
                  AppCard(
                    child: KeyValueRow('Estimated total', amountPesos(total!)),
                  ),
                ],
                AppSpacing.gap,
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Request info',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      KeyValueRow('Date', dateLabel(h.createdAt.toDate())),
                      KeyValueRow('Prepared by', h.preparedByName),
                      KeyValueRow('Reason', triggerLabel(h.triggerType)),
                      if (h.notes.isNotEmpty) KeyValueRow('Notes', h.notes),
                    ],
                  ),
                ),
                AppSpacing.gap,
                if (saved != null) ...[
                  SecondaryButton(
                    MediaQuery.textScalerOf(context).scale(16) > 24
                        ? 'Save/share PDF'
                        : 'Save/share as PDF',
                    icon: Icons.picture_as_pdf_outlined,
                    onPressed: busy ? null : () => export(saved, false),
                  ),
                  TextButton.icon(
                    onPressed: busy ? null : () => export(saved, true),
                    icon: const Icon(Icons.print),
                    label: const Text('Print'),
                  ),
                ],
                if (h.status == RequisitionStatus.submitted &&
                    (actor.role.canReviewRequisitions ||
                        actor.role == UserRole.procurementOfficer))
                  SecondaryButton(
                    'Record manager decision',
                    icon: Icons.rate_review_outlined,
                    onPressed: () async {
                      final recorded = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RequisitionReviewScreen(h),
                        ),
                      );
                      if (!context.mounted || recorded != true) return;
                      appMessage(
                        'Manager decision recorded.',
                        context: context,
                      );
                    },
                  ),
                if (h.status == RequisitionStatus.denied &&
                    actor.role.canReviewRequisitions) ...[
                  SecondaryButton(
                    'Send back for revision',
                    icon: Icons.edit_note_outlined,
                    onPressed: () => resolve(h, revise: true),
                  ),
                  TextButton(
                    onPressed: () => resolve(h, revise: false),
                    child: const Text('Cancel requisition'),
                  ),
                ],
                if (h.status == RequisitionStatus.approved ||
                    h.status == RequisitionStatus.purchased ||
                    h.status == RequisitionStatus.reconciled) ...[
                  AppSpacing.gap,
                  Text(
                    'Purchasing',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  AppSpacing.smallGap,
                  ref
                      .watch(assignmentsProvider(h.id))
                      .when(
                        loading: () => const AppAsyncState(
                          'Loading assignments…',
                          loading: true,
                        ),
                        error: (_, _) => AppAsyncState(
                          'Could not load assignments. Try again.',
                          retry: () =>
                              ref.invalidate(assignmentsProvider(h.id)),
                        ),
                        data: (assignments) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (assignments.isEmpty)
                              const AppAsyncState('No assignments yet.'),
                            for (final assignment in assignments) ...[
                              _AssignmentSummary(
                                id: h.id,
                                assignment: assignment,
                              ),
                              AppSpacing.smallGap,
                            ],
                          ],
                        ),
                      ),
                  SecondaryButton(
                    'Open purchasing and receipts',
                    icon: Icons.shopping_bag_outlined,
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RequisitionPurchasingScreen(h.id),
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pushNamed(context, '/receiving'),
                    child: const Text('Open Receiving for physical deliveries'),
                  ),
                ],
                ExpansionTile(
                  leading: const Icon(Icons.timeline_outlined),
                  title: Text(
                    MediaQuery.textScalerOf(context).scale(16) > 24
                        ? 'History'
                        : 'History and documents',
                  ),
                  childrenPadding: AppSpacing.inset,
                  children: [
                    if (h.triggerType ==
                            RequisitionTriggerType.weeklySchedule &&
                        h.triggerSourceId != null)
                      Text(_weeklySourceLabel(h.triggerSourceId!))
                    else
                      _LinkedAlerts(id: h.id),
                    _ReviewHistory(id: h.id),
                    _ActivityHistory(id: h.id),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AssignmentSummary extends ConsumerWidget {
  const _AssignmentSummary({required this.id, required this.assignment});
  final String id;
  final RequisitionAssignment assignment;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (id: id, assignmentId: assignment.id);
    final receipts = ref.watch(receiptsProvider(key));
    return AppListRow(
      title: assignment.consolidatorName,
      subtitle:
          '${assignment.isDryPurchase ? 'Dried beans' : assignment.supplierName} · ${assignment.status.wireValue}'
          '${assignment.amountIssued == null ? '' : ' · Cash ${pesos(assignment.amountIssued!)}'}',
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RequisitionAssignmentScreen(id, assignment.id),
        ),
      ),
      footer: receipts.when(
        loading: () => const AppAsyncState('Loading receipts…', loading: true),
        error: (_, _) => AppAsyncState(
          'Could not load receipts. Try again.',
          retry: () => ref.invalidate(receiptsProvider(key)),
        ),
        data: (lines) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final line in lines)
              Text(
                'Receipt ${line.receiptNo}: ${line.itemName} · ${quantityLabel(line.quantity, line.pricingUnit)} × ${priceLabel(line.unitPrice, line.pricingUnit)} = ${amountPesos(receiptAmount(line))} · ${line.arrivalStatus}',
              ),
            Text('Receipts: ${amountPesos(receiptTotal(lines))}'),
            if (assignment.amountIssued != null)
              Text(
                'Issued: ${pesos(assignment.amountIssued!)} by ${assignment.issuedByName ?? 'Unknown'}',
              ),
            if (assignment.issuedAt != null)
              Text('Issued at: ${dateLabel(assignment.issuedAt!.toDate())}'),
            if (assignment.acknowledgmentReceiptNo != null)
              Text('Acknowledgment: ${assignment.acknowledgmentReceiptNo}'),
            if (assignment.amountReturned != null) ...[
              Text(
                'Returned: ${pesos(assignment.amountReturned!)} by ${assignment.reconciledByName ?? 'Unknown'}',
              ),
              Text(
                'Difference: ${signedAmountPesos(cashDifference(assignment.amountIssued ?? 0, lines, assignment.amountReturned!))}',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReviewHistory extends ConsumerStatefulWidget {
  const _ReviewHistory({required this.id, this.after});
  final String id;
  final RequisitionReview? after;
  @override
  ConsumerState<_ReviewHistory> createState() => _ReviewHistoryState();
}

String _weeklySourceLabel(String sourceId) {
  final start = int.tryParse(sourceId.split('-').last);
  if (start == null) return 'Linked weekly purchasing reminder';
  final week = manilaCalendarTime(
    DateTime.fromMillisecondsSinceEpoch(start, isUtc: true),
  );
  return 'Weekly purchasing reminder · Week of ${dateLabel(week)}';
}

class _LinkedAlerts extends ConsumerWidget {
  const _LinkedAlerts({required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(requisitionAlertsProvider(id))
      .when(
        loading: () =>
            const AppAsyncState('Loading linked alert…', loading: true),
        error: (error, _) => AppAsyncState(
          'Could not load linked alert. Retry.',
          retry: () => ref.invalidate(requisitionAlertsProvider(id)),
        ),
        data: (alerts) => alerts.isEmpty
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Stockpile alert',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final alert in alerts)
                    Text(
                      '${alert.message} · Shortfall ${(alert.shortfallG / 1000).toStringAsFixed(1)} kg · ${dateLabel(alert.createdAt.toDate())}',
                    ),
                ],
              ),
      );
}

class _ActivityHistory extends ConsumerWidget {
  const _ActivityHistory({required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(requisitionActivityProvider(id))
      .when(
        loading: () => const AppAsyncState('Loading activity…', loading: true),
        error: (_, _) => AppAsyncState(
          'Could not load activity. Try again.',
          retry: () => ref.invalidate(requisitionActivityProvider(id)),
        ),
        data: (logs) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Activity', style: Theme.of(context).textTheme.titleMedium),
            if (logs.isEmpty) const Text('No activity recorded.'),
            for (final log in logs)
              ListTile(
                dense: true,
                title: Text(
                  log.description.replaceFirst(
                    RegExp('^${RegExp.escape(id)}\\s+'),
                    '',
                  ),
                ),
                subtitle: Text(
                  displayDateTime(log.createdAt.toDate().toLocal()),
                ),
              ),
          ],
        ),
      );
}

class _ReviewHistoryState extends ConsumerState<_ReviewHistory> {
  bool older = false;
  @override
  Widget build(BuildContext context) {
    final provider = reviewsPageProvider((id: widget.id, after: widget.after));
    final page = ref.watch(provider);
    final local = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.after == null) ...[
          AppSpacing.gap,
          Text(
            'Review history',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
        page.when(
          loading: () =>
              const AppAsyncState('Loading review history…', loading: true),
          error: (_, _) => AppAsyncState(
            'Could not load review history. Try again.',
            retry: () => ref.invalidate(provider),
          ),
          data: (reviews) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (reviews.isEmpty && widget.after == null)
                const Text('No decisions recorded.'),
              for (final review in reviews) ...[
                AppSpacing.smallGap,
                AppListRow(
                  title: review.reviewerName,
                  subtitle:
                      '${local.formatMediumDate(review.decidedAt.toDate())} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(review.decidedAt.toDate()))}',
                  footer: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(review.decision.label),
                      if (review.recordedOnBehalfOfManager)
                        const Text(
                          'Entered by procurement staff from a signed manager decision',
                        ),
                      if (review.remarks.isNotEmpty)
                        Text('Remarks: ${review.remarks}'),
                      ScanPageList(
                        count: review.scanIds.length,
                        open: (i) => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => RequisitionScanScreen(
                              page: i + 1,
                              scanId: review.scanIds[i],
                              reviewId: review.id,
                              requisitionId: widget.id,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (reviews.length == 50 && !older)
                TextButton(
                  onPressed: () => setState(() => older = true),
                  child: const Text('Show older reviews'),
                ),
              if (reviews.length == 50 && older)
                _ReviewHistory(id: widget.id, after: reviews.last),
            ],
          ),
        ),
        AppSpacing.gap,
      ],
    );
  }
}
