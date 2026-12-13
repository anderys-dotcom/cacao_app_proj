import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../models/fermentation_batch.dart';
import '../../../models/firestore_enums.dart';
import '../wet_locations.dart';

class BatchDeadlineNotice extends StatefulWidget {
  const BatchDeadlineNotice({super.key, required this.batches});
  final List<FermentationBatch> batches;

  @override
  State<BatchDeadlineNotice> createState() => _BatchDeadlineNoticeState();
}

class _BatchDeadlineNoticeState extends State<BatchDeadlineNotice>
    with WidgetsBindingObserver {
  Timer? timer;
  List<FermentationBatch> due = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    updateDeadlines();
  }

  @override
  void didUpdateWidget(BatchDeadlineNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    updateDeadlines();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(updateDeadlines);
  }

  void updateDeadlines() {
    timer?.cancel();
    final now = DateTime.now();
    DateTime? next;
    due = [];
    for (final batch in widget.batches) {
      if (batch.status != FermentationStatus.fermenting) continue;
      final end = batch.endsAt.toDate();
      if (!end.isAfter(now)) {
        due.add(batch);
      } else if (next == null || end.isBefore(next)) {
        next = end;
      }
    }
    if (next != null) {
      timer = Timer(next.difference(now), () => setState(updateDeadlines));
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (due.isEmpty) return const SizedBox.shrink();
    final first = due.first;
    final label = fermentationBoxLabel(first.boxNumber);
    final message = due.length == 1
        ? '$label is due. Move the beans to sun drying.'
        : '${due.length} fermentation boxes are due. Check Inventory → In progress.';
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Semantics(liveRegion: true, child: Text(message)),
        ),
      ),
    );
  }
}
