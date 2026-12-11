import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_providers.dart';
import '../../../core/navigation/entity_navigator.dart';
import '../../../core/staff_session.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/time_format.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../models/app_alert.dart';
import '../../../models/firestore_enums.dart';
import '../../requisitions/presentation/requisition_form_screen.dart';
import '../../requisitions/presentation/requisition_list_screen.dart';
import '../../requisitions/requisition_providers.dart' show listProvider;

typedef AlertNavigationHandler = Future<void> Function(
  BuildContext context,
  AppAlert alert,
);

class AlertsView extends ConsumerWidget {
  const AlertsView({super.key, this.onNavigateToAlert});

  final AlertNavigationHandler? onNavigateToAlert;

  Future<void> _handleTap(
    BuildContext context,
    WidgetRef ref,
    AppAlert alert,
  ) async {
    if (!alert.isRead) {
      try {
        await ref.read(alertsRepositoryProvider).markAsRead(alert.id);
      } catch (error) {
        appMessage('Could not mark alert as read: $error');
      }
    }
    if (!context.mounted) return;
    if (onNavigateToAlert != null) {
      await onNavigateToAlert!(context, alert);
    } else if (alert.type == AlertType.lowStock &&
        alert.targetId != null &&
        ref.read(staffProvider).value?.role == UserRole.procurementOfficer) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RequisitionFormScreen(initialItemId: alert.targetId),
        ),
      );
    } else {
      await openTargetEntity(
        context,
        entityType: alert.targetType,
        entityId: alert.targetId,
        firestore: ref.read(firestoreProvider),
      );
    }
  }

  Future<void> _markAllRead(WidgetRef ref, String userId) async {
    try {
      await ref.read(alertsRepositoryProvider).markAllAsRead(userId);
      appMessage('All alerts marked as read.');
    } catch (error) {
      appMessage('Could not mark all as read: $error');
    }
  }

  Future<void> _deleteAlert(WidgetRef ref, AppAlert alert) async {
    try {
      await ref.read(alertsRepositoryProvider).deleteAlert(alert.id);
      appMessage('Alert dismissed.');
    } catch (error) {
      appMessage('Could not dismiss alert: $error');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffProvider).value;
    if (staff == null) {
      return const AppAsyncState('Sign in to view alerts.');
    }

    final alertsAsync = ref.watch(visibleAlertsProvider);
    final unreadCount = ref.watch(unreadAlertsCountProvider);

    final alertsView = alertsAsync.when(
      loading: () => const AppAsyncState('Loading alerts…', loading: true),
      error: (error, _) => AppAsyncState(
        'Could not load alerts. $error',
        retry: () => ref.invalidate(userAlertsProvider),
      ),
      data: (alerts) {
        if (alerts.isEmpty) {
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(
                height: 360,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.notifications_none_rounded,
                          size: 48,
                          color: AppColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No alerts yet',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Alerts for requisitions, low stock, fermentation batches, and quality inspections will appear here.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      unreadCount > 0
                          ? '$unreadCount unread alert${unreadCount == 1 ? '' : 's'}'
                          : 'All caught up',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  if (unreadCount > 0)
                    TextButton.icon(
                      onPressed: () => _markAllRead(ref, staff.uid),
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: const Text('Mark all read'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 20),
                itemCount: alerts.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final alert = alerts[index];
                  return Dismissible(
                    key: ValueKey(alert.id),
                    direction: DismissDirection.endToStart,
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      decoration: BoxDecoration(
                        color: AppColors.alertLight,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: AppColors.alert, width: 1.5),
                      ),
                      child: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.alert,
                      ),
                    ),
                    onDismissed: (_) => _deleteAlert(ref, alert),
                    child: _AlertCard(
                      alert: alert,
                      onTap: () => _handleTap(context, ref, alert),
                      onMarkRead: alert.isRead
                          ? null
                          : () => ref
                                .read(alertsRepositoryProvider)
                                .markAsRead(alert.id),
                      onDelete: () => _deleteAlert(ref, alert),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
    if (staff.role != UserRole.manager && staff.role != UserRole.admin) {
      return alertsView;
    }
    final reviewQueue = ref.watch(listProvider(RequisitionStatus.submitted));
    return Column(
      children: [
        if (reviewQueue.value?.isNotEmpty == true)
          ListTile(
            leading: const Icon(Icons.assignment_late_outlined),
            title: const Text('Requisitions awaiting your review'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const RequisitionListScreen(
                  initialStatus: RequisitionStatus.submitted,
                ),
              ),
            ),
          ),
        Expanded(child: alertsView),
      ],
    );
  }
}

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: const Text('Alerts')),
    body: const SafeArea(child: AlertsView()),
  );
}

class _AlertCard extends StatelessWidget {
  const _AlertCard({
    required this.alert,
    required this.onTap,
    required this.onDelete,
    this.onMarkRead,
  });

  final AppAlert alert;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onMarkRead;

  @override
  Widget build(BuildContext context) {
    final (icon, iconColor) = switch (alert.type) {
      AlertType.requisition => (Icons.receipt_long_outlined, AppColors.primary),
      AlertType.lowStock => (Icons.inventory_2_outlined, AppColors.alert),
      AlertType.fermentation => (Icons.science_outlined, AppColors.warning),
      AlertType.quality => (Icons.verified_outlined, AppColors.alert),
      AlertType.system => (Icons.info_outline_rounded, AppColors.accentDark),
    };

    final unread = !alert.isRead;

    return Container(
      decoration: BoxDecoration(
        color: unread ? AppColors.cardSurface : AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: unread ? AppColors.buttonGold : AppColors.border,
          width: unread ? 2.0 : 1.5,
        ),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: unread
                      ? iconColor.withValues(alpha: 0.14)
                      : AppColors.surfaceVariant,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: unread ? iconColor : AppColors.textMuted,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (unread)
                          Container(
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 6),
                            decoration: const BoxDecoration(
                              color: AppColors.warning,
                              shape: BoxShape.circle,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            alert.title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: unread
                                  ? AppColors.textPrimary
                                  : AppColors.textSecondary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatRelativeTime(alert.createdAt.toDate()),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      alert.message,
                      style: TextStyle(
                        fontSize: 13,
                        color: unread
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (onMarkRead != null)
                          TextButton.icon(
                            onPressed: onMarkRead,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.check_rounded, size: 15),
                            label: const Text(
                              'Mark read',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        const SizedBox(width: 4),
                        IconButton(
                          tooltip: 'Dismiss',
                          onPressed: onDelete,
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                          icon: const Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
