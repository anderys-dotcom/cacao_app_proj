import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../../models/firestore_enums.dart';
import 'record_ui.dart' show requisitionRecordStatus, statusColor;

String statusLabel(RequisitionStatus status) =>
    status.name[0].toUpperCase() + status.name.substring(1);

/// Available semantic types for the status badge.
enum StatusType { optimal, attention, alert, neutral, accent }

/// StatusBadge is a reusable compact badge used to indicate batch stages,
/// quality ratings, and alert statuses throughout the cooperative app.
///
/// Flutter Concept - Composition:
/// Building reusable atomic UI components like StatusBadge keeps the codebase DRY
/// (Don't Repeat Yourself) and makes screen files cleaner and easier to read.
class StatusBadge extends StatelessWidget {
  final String label;
  final StatusType type;
  final IconData? icon;
  final Color? color;

  factory StatusBadge.requisition(RequisitionStatus status) => StatusBadge(
    label: statusLabel(status),
    color: statusColor(requisitionRecordStatus(status)),
    type: switch (status) {
      RequisitionStatus.draft ||
      RequisitionStatus.cancelled => StatusType.neutral,
      RequisitionStatus.submitted => StatusType.attention,
      RequisitionStatus.denied => StatusType.alert,
      RequisitionStatus.approved ||
      RequisitionStatus.reconciled => StatusType.optimal,
      RequisitionStatus.purchased => StatusType.accent,
    },
  );

  factory StatusBadge.assignment(AssignmentStatus status) => StatusBadge(
    label: switch (status) {
      AssignmentStatus.assigned => 'Assigned',
      AssignmentStatus.issued => 'Cash issued',
      AssignmentStatus.reconciled => 'Reconciled',
    },
    type: switch (status) {
      AssignmentStatus.assigned => StatusType.neutral,
      AssignmentStatus.issued => StatusType.attention,
      AssignmentStatus.reconciled => StatusType.optimal,
    },
  );

  const StatusBadge({
    super.key,
    required this.label,
    this.type = StatusType.neutral,
    this.icon,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final (bgColor, fgColor) = _getColors();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fgColor.withValues(alpha: 0.35), width: 1.5),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fgColor),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: fgColor,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  (Color, Color) _getColors() {
    if (color != null) return (color!.withValues(alpha: 0.10), color!);
    switch (type) {
      case StatusType.optimal:
        return (AppColors.successLight, AppColors.success);
      case StatusType.attention:
        return (AppColors.warningLight, AppColors.warning);
      case StatusType.alert:
        return (AppColors.alertLight, AppColors.alert);
      case StatusType.accent:
        return (AppColors.surfaceVariant, AppColors.accentDark);
      case StatusType.neutral:
        return (AppColors.surfaceVariant, AppColors.textSecondary);
    }
  }
}
