import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/record_ui.dart';
import '../../../core/widgets/procurement_ui.dart';
import '../../../core/theme/app_colors.dart';
import 'record_helpers.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/status_badge.dart' show statusLabel;
import '../../../models/firestore_enums.dart';
import '../requisition_providers.dart';
import 'requisition_detail_screen.dart';
import 'requisition_form_screen.dart';
import 'purchasing_reminders_screen.dart';

class RequisitionListScreen extends ConsumerStatefulWidget {
  const RequisitionListScreen({super.key, this.initialStatus});

  final RequisitionStatus? initialStatus;
  @override
  ConsumerState<RequisitionListScreen> createState() => _ListState();
}

class _ListState extends ConsumerState<RequisitionListScreen> {
  late RequisitionStatus? status = widget.initialStatus;
  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(staffProvider).value;
    if (actor == null) {
      return const Scaffold(
        body: AppAsyncState('A staff session is required.'),
      );
    }
    final rows = ref.watch(listProvider(status));
    final canCreate = actor.role == UserRole.procurementOfficer;
    final ready = canCreate ? ref.watch(deviceReadyProvider) : null;
    void create({RequisitionTriggerType? trigger}) => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RequisitionFormScreen(initialTrigger: trigger),
      ),
    );
    return Scaffold(
      bottomNavigationBar: canCreate
          ? StickyBottomBar(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PrimaryButton(
                    'New requisition',
                    icon: Icons.add,
                    onPressed: ready?.hasValue == true ? () => create() : null,
                  ),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    label: const Text('Urgent request'),
                    icon: const Icon(Icons.warning_amber_outlined),
                    onPressed: ready?.hasValue == true
                        ? () => create(
                            trigger: RequisitionTriggerType.urgentRequest,
                          )
                        : null,
                  ),
                ],
              ),
            )
          : null,
      appBar: AppBar(
        actionsIconTheme: const IconThemeData(color: AppColors.onAppBar),
        title: Text(
          MediaQuery.textScalerOf(context).scale(16) > 24
              ? 'Requests'
              : 'Requisitions',
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.event_note_outlined),
            tooltip: 'Purchasing reminders',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const PurchasingRemindersScreen(),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: recordPagePadding,
          child: Column(
            children: [
              if (MediaQuery.textScalerOf(context).scale(16) <= 24) ...[
                const Text(
                  'Create a request, send it for review, then follow its progress here.',
                ),
                const SizedBox(height: 16),
              ],
              Row(
                children: [
                  Expanded(
                    child: RecordFilterStrip(
                      choices: [
                        (null, 'All'),
                        for (final value in RequisitionStatus.values)
                          (
                            value,
                            value == RequisitionStatus.denied
                                ? 'Rejected'
                                : statusLabel(value),
                          ),
                      ],
                      selected: status,
                      onSelected: (value) => setState(() => status = value),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    semanticLabel: 'Scroll filters sideways',
                  ),
                ],
              ),
              if (ready?.hasError == true)
                AppAsyncState(
                  'Connect once to register this device for offline numbering.',
                  retry: () => ref.invalidate(deviceReadyProvider),
                ),
              const SizedBox(height: 16),
              Expanded(
                child: rows.when(
                  skipLoadingOnRefresh: false,
                  loading: () => const AppAsyncState(
                    'Loading requisitions…',
                    loading: true,
                  ),
                  error: (e, _) => AppAsyncState(
                    status != null && isRequisitionListPreconditionError(e)
                        ? 'This status filter is unavailable. Ask an administrator to check the requisition index, then try again.'
                        : 'Could not load requisitions. Try again.',
                    retry: () => ref.invalidate(listProvider(status)),
                  ),
                  data: (entries) => entries.isEmpty
                      ? EmptyState(
                          message: switch (status) {
                            null => 'No requisitions yet',
                            RequisitionStatus.draft => 'No drafts yet',
                            RequisitionStatus.submitted =>
                              'No submitted requests yet',
                            RequisitionStatus.approved =>
                              'No approved requests yet',
                            RequisitionStatus.purchased =>
                              'No purchased requests yet',
                            RequisitionStatus.reconciled =>
                              'No completed requests yet',
                            RequisitionStatus.denied =>
                              'No rejected requests yet',
                            RequisitionStatus.cancelled =>
                              'No cancelled requests yet',
                          },
                          actionLabel: canCreate ? 'New requisition' : null,
                          onAction: canCreate && ready?.hasValue == true
                              ? () => create()
                              : null,
                        )
                      : ListView.separated(
                          itemCount: entries.length,
                          separatorBuilder: (_, _) => recordGap,
                          itemBuilder: (context, i) {
                            final entry = entries[i];
                            return RequisitionRecord(
                              entry: entry,
                              purchasing: false,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RequisitionDetailScreen(
                                    entry.requisition.id,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
