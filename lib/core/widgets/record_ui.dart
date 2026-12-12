import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../../models/firestore_enums.dart';

const recordPagePadding = EdgeInsets.all(16);
const recordGap = SizedBox(height: 12);
const sectionGap = SizedBox(height: 24);

String displayDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}, ${date.year}';
}

String displayDateTime(DateTime date) =>
    '${displayDate(date)} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

enum RecordStatus {
  draft,
  submitted,
  approved,
  purchased,
  partiallyReceived,
  reconciled,
  rejected,
  cancelled,
  open,
}

RecordStatus requisitionRecordStatus(RequisitionStatus status) =>
    switch (status) {
      RequisitionStatus.draft => RecordStatus.draft,
      RequisitionStatus.submitted => RecordStatus.submitted,
      RequisitionStatus.approved => RecordStatus.approved,
      RequisitionStatus.purchased => RecordStatus.purchased,
      RequisitionStatus.reconciled => RecordStatus.reconciled,
      RequisitionStatus.denied => RecordStatus.rejected,
      RequisitionStatus.cancelled => RecordStatus.cancelled,
    };

Color statusColor(RecordStatus status) => switch (status) {
  RecordStatus.draft => const Color(0xFF616161),
  RecordStatus.submitted => const Color(0xFF966000),
  RecordStatus.approved => const Color(0xFF245A9B),
  RecordStatus.purchased => const Color(0xFF89611C),
  RecordStatus.partiallyReceived => const Color(0xFFAD4E0A),
  RecordStatus.reconciled => const Color(0xFF2E7042),
  RecordStatus.rejected => const Color(0xFFB33434),
  RecordStatus.cancelled => const Color(0xFF704993),
  RecordStatus.open => const Color(0xFF0D6D78),
};

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.labelOverride, this.colorOverride});
  final RecordStatus status;
  final String? labelOverride;
  final Color? colorOverride;

  @override
  Widget build(BuildContext context) {
    final color = colorOverride ?? statusColor(status);
    final (label, icon) = switch (status) {
      RecordStatus.draft => ('Draft', Icons.edit_outlined),
      RecordStatus.submitted => ('Submitted', Icons.send_outlined),
      RecordStatus.approved => ('Approved', Icons.check_circle_outline),
      RecordStatus.purchased => ('Purchased', Icons.shopping_bag_outlined),
      RecordStatus.partiallyReceived => (
        'Partially received',
        Icons.local_shipping_outlined,
      ),
      RecordStatus.reconciled => ('Reconciled', Icons.task_alt),
      RecordStatus.rejected => ('Rejected', Icons.cancel_outlined),
      RecordStatus.cancelled => ('Cancelled', Icons.block_outlined),
      RecordStatus.open => ('Open', Icons.report_problem_outlined),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 220),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: .45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                labelOverride ?? label,
                softWrap: true,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.title,
    this.status,
    this.subtitle,
    this.code,
    this.body,
    this.trailing,
    this.onTap,
    this.edgeColor,
  });
  final String title;
  final Widget? status, subtitle, body, trailing;
  final String? code;
  final VoidCallback? onTap;
  final Color? edgeColor;

  @override
  Widget build(BuildContext context) => Material(
    color: AppColors.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: AppColors.border),
    ),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          border: edgeColor == null
              ? null
              : Border(left: BorderSide(color: edgeColor!, width: 4)),
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final titleWidget = Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                );
                if (constraints.maxWidth < 330 && status != null) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: titleWidget),
                          ?trailing,
                        ],
                      ),
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerRight, child: status!),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: titleWidget),
                    if (status != null) ...[const SizedBox(width: 8), status!],
                    ?trailing,
                  ],
                );
              },
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 10),
              DefaultTextStyle(
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                ),
                child: subtitle!,
              ),
            ],
            if (code != null) ...[
              const SizedBox(height: 5),
              Text(
                code!,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
            if (body != null) ...[const SizedBox(height: 12), body!],
          ],
        ),
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.detail,
    this.icon = Icons.inbox_outlined,
    this.actionLabel,
    this.onAction,
  });
  final String message;
  final String? detail, actionLabel;
  final IconData icon;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: AppColors.primaryLight),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (detail != null) ...[
            const SizedBox(height: 6),
            Text(
              detail!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          ],
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 12),
            ElevatedButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    ),
  );
}

class RecordProgress extends StatelessWidget {
  const RecordProgress({
    super.key,
    required this.label,
    required this.value,
    this.color,
  });
  final String label;
  final double value;
  final Color? color;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
      ),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: value.clamp(0, 1),
          minHeight: 5,
          backgroundColor: AppColors.surfaceVariant,
          color: color ?? AppColors.accentDark,
        ),
      ),
    ],
  );
}
