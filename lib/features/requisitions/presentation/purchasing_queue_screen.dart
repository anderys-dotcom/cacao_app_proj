import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/record_ui.dart';
import 'record_helpers.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../models/firestore_enums.dart';
import '../requisition_providers.dart';
import 'requisition_purchasing_screen.dart';

class PurchasingQueueScreen extends ConsumerStatefulWidget {
  const PurchasingQueueScreen({super.key});

  @override
  ConsumerState<PurchasingQueueScreen> createState() => _PurchasingQueueState();
}

class _PurchasingQueueState extends ConsumerState<PurchasingQueueScreen> {
  RequisitionStatus status = RequisitionStatus.approved;

  @override
  Widget build(BuildContext context) {
    if (ref.watch(staffProvider).value == null) {
      return const Scaffold(
        body: AppAsyncState('A staff session is required.'),
      );
    }
    final rows = ref.watch(listProvider(status));
    return Scaffold(
      appBar: AppBar(title: const Text('Purchasing')),
      body: SafeArea(
        child: Padding(
          padding: recordPagePadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Choose a request to continue its purchase.'),
              const SizedBox(height: 16),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<RequisitionStatus>(
                  segments: [
                    for (final choice in const [
                      (RequisitionStatus.approved, 'To purchase'),
                      (RequisitionStatus.purchased, 'Awaiting completion'),
                      (RequisitionStatus.reconciled, 'Completed'),
                    ])
                      ButtonSegment(
                        value: choice.$1,
                        label: Text(
                          '${choice.$2} ${ref.watch(listProvider(choice.$1)).whenOrNull(data: (entries) => entries.length == 50 ? '50+' : '${entries.length}') ?? '…'}',
                        ),
                      ),
                  ],
                  selected: {status},
                  onSelectionChanged: (value) =>
                      setState(() => status = value.first),
                ),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: rows.when(
                  skipLoadingOnRefresh: false,
                  loading: () =>
                      const AppAsyncState('Loading purchases…', loading: true),
                  error: (error, _) => AppAsyncState(
                    isRequisitionListPreconditionError(error)
                        ? 'The purchasing list needs its database index. Ask an administrator to check it.'
                        : 'Could not load purchases. Try again.',
                    retry: () => ref.invalidate(listProvider(status)),
                  ),
                  data: (entries) => entries.isEmpty
                      ? EmptyState(
                          message: switch (status) {
                            RequisitionStatus.approved =>
                              'Nothing to purchase right now',
                            RequisitionStatus.purchased =>
                              'No purchases are awaiting delivery',
                            _ => 'No completed purchases yet',
                          },
                        )
                      : ListView.separated(
                          itemCount: entries.length,
                          separatorBuilder: (_, _) => recordGap,
                          itemBuilder: (context, index) {
                            final entry = entries[index];
                            return RequisitionRecord(
                              entry: entry,
                              purchasing: true,
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => RequisitionPurchasingScreen(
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
