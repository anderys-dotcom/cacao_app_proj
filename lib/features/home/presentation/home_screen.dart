import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/activity_ui.dart';
import '../../../core/app_providers.dart';
import '../../../core/app_services.dart';
import '../../../core/avatar_bytes.dart';
import '../../../core/navigation/entity_navigator.dart';
import '../../../core/staff_session.dart';
import '../../../core/security/lock_service.dart' as session;
import '../../../core/theme/app_colors.dart';
import '../../../core/time_format.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/cabinet_card.dart';
import '../../../models/activity_log.dart';
import '../../../models/app_user.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/fermentation_batch.dart';
import '../../activity/presentation/activity_screen.dart';
import '../../alerts/presentation/alerts_screen.dart';
import '../../forecast/presentation/forecast_screen.dart';
import '../../inventory/presentation/inventory_screen.dart';
import '../../inventory/inventory_providers.dart';
import '../../profile/presentation/profile_screen.dart';
import '../../requisitions/presentation/requisition_list_screen.dart';
import '../../requisitions/presentation/purchasing_queue_screen.dart';
import '../../requisitions/requisition_providers.dart';
import '../../receiving/presentation/receiving_screen.dart';
import '../../suppliers/presentation/suppliers_screen.dart';

/// HomeScreen serves as the central hub for the cacao cooperative.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  late int _selectedNavIndex;
  final bool _isForecastPositive = true;
  String? _syncedBatchUid;
  StreamSubscription? _batchSubscription;
  bool _sessionActive = true;
  Timer? _deadlineTimer;
  List<FermentationBatch> _activeBatches = const [];
  String? _provisionedCatalogUid;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedNavIndex = widget.initialTab;
  }

  void _maybeSyncDueBatches(AppUser? staff, bool firebaseReady) {
    if (!firebaseReady || staff == null || _syncedBatchUid == staff.uid) return;
    _syncedBatchUid = staff.uid;
    _batchSubscription?.cancel();
    _batchSubscription = ref
        .read(inventoryProvider)
        .watchActiveBatches()
        .listen(
          (batches) {
            if (!_sessionActive || !mounted) return;
            ref
                .read(fermentationNotificationsProvider)
                .rememberLegacyOwnership(staff.uid, batches);
            _activeBatches = batches;
            _syncDeadlines();
          },
          onError: (Object error, StackTrace stackTrace) {
            debugPrint('Inventory due listener failed: $error');
          },
        );
  }

  void _syncDeadlines() {
    if (!_sessionActive || !mounted) return;
    _deadlineTimer?.cancel();
    final now = DateTime.now();
    final future =
        _activeBatches
            .map((b) => b.endsAt.toDate())
            .where((end) => end.isAfter(now))
            .toList()
          ..sort();
    if (future.isNotEmpty) {
      _deadlineTimer = Timer(future.first.difference(now), _syncDeadlines);
    }
    final uid = _syncedBatchUid;
    if (uid != null) {
      ref
          .read(alertsRepositoryProvider)
          .syncDueFermentationAlerts(
            userId: uid,
            batches: _activeBatches,
            isActive: () =>
                _sessionActive &&
                mounted &&
                ref.read(authProvider).currentUser?.uid == uid &&
                ref.read(lockServiceProvider).state ==
                    session.LockState.unlocked,
          );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncDeadlines();
  }

  @override
  void dispose() {
    _sessionActive = false;
    WidgetsBinding.instance.removeObserver(this);
    _deadlineTimer?.cancel();
    _batchSubscription?.cancel();
    super.dispose();
  }

  void _maybeProvisionCatalog(AppUser? staff, bool firebaseReady) {
    if (!firebaseReady ||
        staff?.role != UserRole.admin ||
        _provisionedCatalogUid == staff!.uid) {
      return;
    }
    _provisionedCatalogUid = staff.uid;
    ref
        .read(inventoryProvider)
        .ensureDriedBeansItem(userId: staff.uid)
        .catchError((Object error) {
          if (mounted) appMessage('Could not add dried beans stock. $error');
        });
  }

  Future<void> _refreshDashboard() async {
    try {
      final refreshedStaff = await ref.refresh(staffProvider.future);
      if (refreshedStaff == null) return;
      await Future.wait([
        ref.refresh(recentActivityProvider.future),
        ref.refresh(userAlertsProvider.future),
      ]);
    } catch (error) {
      if (mounted) appMessage('Could not refresh data. $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final firebaseReady = AppScope.maybeOf(context) != null;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final staff = ref.watch(staffProvider).value;
    if (firebaseReady &&
        android &&
        staff?.role == UserRole.procurementOfficer) {
      ref.watch(deviceReadyProvider);
    }
    _maybeSyncDueBatches(staff, firebaseReady);
    _maybeProvisionCatalog(staff, firebaseReady);

    final name = staff?.name ?? 'Maria';
    final unreadCount = ref.watch(unreadAlertsCountProvider);

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 16,
        title: _selectedNavIndex == 0
            ? InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() => _selectedNavIndex = 2),
                child: Row(
                  children: [
                    _HeaderAvatar(
                      name: name,
                      avatarBase64: staff?.avatarBase64,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Welcome, $name',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: AppColors.onAppBar,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            staff?.displayCoOpName ?? 'San Pedro Cacao Co-op',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: Color(0xFFD7CCC8),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            : Text(_selectedNavIndex == 1 ? 'Alerts' : 'Profile'),
        actions: [
          IconButton(
            icon: Badge.count(
              count: unreadCount,
              isLabelVisible: unreadCount > 0,
              backgroundColor: AppColors.buttonGold,
              textColor: AppColors.primary,
              child: const Icon(Icons.notifications_outlined),
            ),
            tooltip: 'Notifications',
            onPressed: () => setState(() => _selectedNavIndex = 1),
          ),
          if (staff != null)
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Sign out',
              onPressed: () => ref.read(lockServiceProvider).signOut(),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshDashboard,
          child: IndexedStack(
            index: _selectedNavIndex,
            children: [
              _buildHomeBody(context, staff),
              const AlertsView(),
              const ProfileView(),
            ],
          ),
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _selectedNavIndex,
        onTap: (index) => setState(() => _selectedNavIndex = index),
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.home_rounded),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Badge.count(
              count: unreadCount,
              isLabelVisible: unreadCount > 0,
              backgroundColor: AppColors.warning,
              child: const Icon(Icons.notifications_outlined),
            ),
            label: 'Alerts',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.person_outline_rounded),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  Widget _buildHomeBody(BuildContext context, AppUser? staff) {
    final activityAsync = ref.watch(recentActivityProvider);

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ForecastAlertCard(
            isPositive: _isForecastPositive,
            onTap: () {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ForecastScreen()));
            },
          ),
          const SizedBox(height: 20),
          const Row(
            children: [
              Icon(
                Icons.dashboard_customize_outlined,
                size: 18,
                color: AppColors.primary,
              ),
              SizedBox(width: 8),
              Text(
                'Operations Cabinets',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          CabinetCard(
            icon: Icons.inventory_2_outlined,
            iconColor: AppColors.primary,
            title: 'Manage Inventory',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const InventoryScreen()),
              );
            },
          ),
          if (staff != null)
            CabinetCard(
              icon: Icons.receipt_long_outlined,
              title: 'Requisitions',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const RequisitionListScreen(),
                ),
              ),
            ),
          if (staff != null)
            CabinetCard(
              icon: Icons.shopping_cart_outlined,
              title: 'Purchasing',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const PurchasingQueueScreen(),
                ),
              ),
            ),
          if (staff != null)
            CabinetCard(
              icon: Icons.move_to_inbox_outlined,
              title: 'Receiving',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ReceivingScreen()),
              ),
            ),
          CabinetCard(
            icon: Icons.verified_outlined,
            iconColor: AppColors.success,
            title: 'Supplier Quality',
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const SuppliersScreen()),
              );
            },
          ),
          CabinetCard(
            icon: Icons.trending_up_rounded,
            iconColor: AppColors.accentDark,
            title: 'Harvest Outlook',
            onTap: () {
              Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const ForecastScreen()));
            },
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              const Icon(
                Icons.history_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Recent Activities',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ActivityScreen()),
                  );
                },
                child: const Text('See all'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _RecentActivitiesCard(
            activityAsync: activityAsync,
            onRetry: () => ref.invalidate(recentActivityProvider),
            onTapActivity: (log) => openTargetEntity(
              context,
              entityType: log.entityType,
              entityId: log.entityId,
              firestore: ref.read(firestoreProvider),
              onOpenProfile: () => setState(() => _selectedNavIndex = 2),
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

class _HeaderAvatar extends StatefulWidget {
  const _HeaderAvatar({required this.name, this.avatarBase64});

  final String name;
  final String? avatarBase64;

  @override
  State<_HeaderAvatar> createState() => _HeaderAvatarState();
}

class _HeaderAvatarState extends State<_HeaderAvatar> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = decodeAvatarBase64(widget.avatarBase64);
  }

  @override
  void didUpdateWidget(_HeaderAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.avatarBase64 != oldWidget.avatarBase64) {
      _bytes = decodeAvatarBase64(widget.avatarBase64);
    }
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty
        ? '?'
        : widget.name.trim().characters.first.toUpperCase();

    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.buttonGold, width: 1.8),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: _bytes != null
          ? Image.memory(
              _bytes!,
              fit: BoxFit.cover,
              width: 38,
              height: 38,
              errorBuilder: (_, _, _) => Text(
                initial,
                style: const TextStyle(
                  color: AppColors.onAppBar,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                ),
              ),
            )
          : Text(
              initial,
              style: const TextStyle(
                color: AppColors.onAppBar,
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
    );
  }
}

/// Compact color-coded forecast alert card
class _ForecastAlertCard extends StatelessWidget {
  final bool isPositive;
  final VoidCallback onTap;

  const _ForecastAlertCard({required this.isPositive, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final borderColor = isPositive
        ? AppColors.forecastPositive
        : AppColors.forecastNegative;
    final tintBg = isPositive
        ? AppColors.forecastPositiveLight
        : AppColors.forecastNegativeLight;
    final iconColor = isPositive
        ? AppColors.forecastPositive
        : AppColors.forecastNegative;
    final icon = isPositive
        ? Icons.trending_up_rounded
        : Icons.trending_down_rounded;
    final message = isPositive
        ? 'Forecast: ~340 kg of cacao beans expected next month (+9.7%)'
        : 'Forecast: ~280 kg expected next month (-4.2% decline alert)';

    return Container(
      decoration: BoxDecoration(
        color: tintBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor, width: 1.8),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 20, color: iconColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                      height: 1.25,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 13,
                  color: iconColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recent Activities container backed by real ActivityLog stream.
class _RecentActivitiesCard extends StatelessWidget {
  const _RecentActivitiesCard({
    required this.activityAsync,
    required this.onRetry,
    required this.onTapActivity,
  });

  final AsyncValue<List<ActivityLog>> activityAsync;
  final VoidCallback onRetry;
  final ValueChanged<ActivityLog> onTapActivity;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border, width: 1.8),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 8,
            offset: Offset(0, 3),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: activityAsync.when(
        loading: () =>
            const AppAsyncState('Loading recent activity…', loading: true),
        error: (error, _) =>
            AppAsyncState('Could not load recent activity.', retry: onRetry),
        data: (activities) {
          if (activities.isEmpty) {
            return const AppAsyncState('No recent activity yet.');
          }
          return Column(
            children: List.generate(activities.length, (index) {
              final activity = activities[index];
              final isLast = index == activities.length - 1;
              final style = activityStyle(activity.action, activity.entityType);

              return Padding(
                padding: EdgeInsets.only(bottom: isLast ? 0 : 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => onTapActivity(activity),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceVariant,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(style.icon, size: 16, color: style.color),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            activity.description,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textPrimary,
                              height: 1.25,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatRelativeTime(activity.createdAt.toDate()),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
