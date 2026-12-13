import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/app_providers.dart';
import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/app_alert.dart';
import '../../../models/drying_run.dart';
import '../../../models/fermentation_batch.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/inventory_item.dart';
import '../../../models/stock_movement.dart';
import '../../../models/stock_count.dart';
import '../../../models/production_run.dart';
import '../today_checks.dart';
import '../today_tasks.dart';
import '../inventory_providers.dart';
import '../inventory_palette.dart';
import '../wet_locations.dart';
import '../../requisitions/presentation/requisition_form_screen.dart';
import '../../receiving/presentation/receiving_screen.dart';
import 'inventory_screen.dart';
import 'inventory_workflows_screen.dart';
import 'inventory_reports_screen.dart';
import 'inventory_components.dart';
import 'production_run_screens.dart';
import 'inventory_detail_screens.dart';

class InventoryHomeView extends ConsumerStatefulWidget {
  const InventoryHomeView({
    super.key,
    this.catalog,
    this.batches,
    this.drying,
    this.runs,
    this.movements,
  });
  final Stream<List<InventoryItem>>? catalog;
  final Stream<List<FermentationBatch>>? batches;
  final Stream<List<DryingRun>>? drying;
  final Stream<List<ProductionRun>>? runs;
  final Stream<List<StockMovement>>? movements;

  @override
  ConsumerState<InventoryHomeView> createState() => _InventoryHomeViewState();
}

class _InventoryHomeViewState extends ConsumerState<InventoryHomeView>
    with SingleTickerProviderStateMixin {
  Stream<List<InventoryItem>>? _catalogStream;
  Stream<List<FermentationBatch>>? _batchStream;
  Stream<List<DryingRun>>? _dryingStream;
  Stream<List<StockMovement>>? _historyStream;
  Stream<List<StockCount>>? _countsStream;
  int? _countsMonthKey;
  Stream<List<ProductionRun>>? _runsStream;

  @override
  void didUpdateWidget(InventoryHomeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.catalog != oldWidget.catalog) _catalogStream = null;
    if (widget.batches != oldWidget.batches) _batchStream = null;
    if (widget.drying != oldWidget.drying ||
        widget.catalog != oldWidget.catalog) {
      _dryingStream = null;
    }
    if (widget.movements != oldWidget.movements ||
        widget.catalog != oldWidget.catalog) {
      _historyStream = null;
    }
    if (widget.catalog != oldWidget.catalog) {
      _countsStream = null;
      _countsMonthKey = null;
    }
    if (widget.runs != oldWidget.runs || widget.catalog != oldWidget.catalog) {
      _runsStream = null;
    }
  }

  Stream<List<StockCount>> _watchRecentCounts() {
    if (widget.catalog != null) {
      return _countsStream ??= Stream.value(const <StockCount>[]);
    }
    final now = manilaTime(DateTime.now());
    final monthKey = now.year * 12 + now.month;
    if (_countsStream == null || _countsMonthKey != monthKey) {
      _countsMonthKey = monthKey;
      _countsStream = inventoryFor(context).watchCountsSince(
        DateTime.utc(
          now.year,
          now.month - 1,
        ).subtract(const Duration(hours: 8)),
      );
    }
    return _countsStream!;
  }

  late final TabController tabs = TabController(length: 4, vsync: this);
  final expanded = <InventoryCategory, bool>{
    for (final c in InventoryCategory.values) c: true,
  };
  String filter = 'All';
  String historyFilter = 'All';
  int historyLimit = 20;
  String search = '';
  final _todayChecks = TodayChecks();
  Set<String> _manualDone = {};
  final Set<String> _savingChecks = {};
  String? _loadedChecksKey;
  bool _actionsOpen = false;
  final Set<String> _extendingRunIds = {};

  void _loadChecks(String userId, String day) {
    final key = '$userId:$day';
    if (_loadedChecksKey == key) return;
    _loadedChecksKey = key;
    _manualDone = {};
    _todayChecks
        .forDay(userId, day)
        .then((done) {
          if (mounted && _loadedChecksKey == key) {
            setState(() => _manualDone = done);
          }
        })
        .catchError((Object error, StackTrace stack) {
          debugPrint('Inventory checklist load failed: $error\n$stack');
        });
  }

  Future<void> _setCheck(
    String userId,
    String day,
    String id,
    bool done,
  ) async {
    if (_savingChecks.contains(id)) return;
    setState(() {
      _savingChecks.add(id);
      done ? _manualDone.add(id) : _manualDone.remove(id);
    });
    try {
      await _todayChecks
          .setDone(userId, day, id, done)
          .timeout(const Duration(seconds: 10));
      inventorySuccessHaptic();
    } catch (error, stack) {
      debugPrint('Inventory checklist save failed: $error\n$stack');
      if (!mounted) return;
      setState(() => done ? _manualDone.remove(id) : _manualDone.add(id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Couldn't save your checkmark. Try again."),
        ),
      );
    } finally {
      if (mounted) setState(() => _savingChecks.remove(id));
    }
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  void _sheet(Widget form) => openInventorySheet(context, form);

  void _count() => open(
    context,
    MonthlyCountScreen(
      repository: inventoryFor(context),
      onCountItem: (item) => open(context, CountScreen(item: item)),
    ),
  );

  void _production() {
    final staff = ref.read(staffProvider).value;
    if (staff != null) {
      open(
        context,
        ProductionRunsScreen(
          repository: inventoryFor(context),
          userId: staff.uid,
        ),
      );
    }
  }

  Future<void> _actions(List<InventoryItem> items) async {
    final tablea = items
        .where((i) => i.category == InventoryCategory.tablea)
        .toList();
    final packaging = items
        .where((i) => i.category == InventoryCategory.packaging)
        .toList();
    setState(() => _actionsOpen = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: Padding(
            padding: AppSpacing.inset,
            child: ListView(
              shrinkWrap: true,
              children: [
                Text(
                  'Inventory actions',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                _staggeredAction(
                  0,
                  sheet,
                  Icons.play_arrow,
                  'Start production run',
                  null,
                  _production,
                ),
                _staggeredAction(
                  1,
                  sheet,
                  Icons.check,
                  'Finish production run',
                  null,
                  () => tabs.animateTo(1),
                ),
                _staggeredAction(
                  2,
                  sheet,
                  Icons.remove_circle_outline,
                  'Take out tablea',
                  tablea.isEmpty ? 'No tablea in stock' : null,
                  () => open(
                    context,
                    const SelectItemScreen(
                      title: 'Take out tablea',
                      action: 'out',
                      category: InventoryCategory.tablea,
                    ),
                  ),
                ),
                _staggeredAction(
                  3,
                  sheet,
                  Icons.add_box_outlined,
                  'Stock in packaging',
                  packaging.isEmpty ? 'No packaging items' : null,
                  () => open(
                    context,
                    const SelectItemScreen(
                      title: 'Stock in packaging',
                      action: 'receive',
                      category: InventoryCategory.packaging,
                    ),
                  ),
                ),
                _staggeredAction(
                  4,
                  sheet,
                  Icons.fact_check_outlined,
                  'Start monthly count',
                  null,
                  _count,
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _actionsOpen = false);
    }
  }

  Widget _staggeredAction(
    int index,
    BuildContext sheet,
    IconData icon,
    String label,
    String? reason,
    VoidCallback? action,
  ) => InventoryReveal(
    index: index,
    child: _action(sheet, icon, label, reason, action),
  );

  Widget _action(
    BuildContext sheet,
    IconData icon,
    String label,
    String? reason,
    VoidCallback? action,
  ) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: reason == null ? null : Text(reason),
    enabled: reason == null && action != null,
    onTap: reason != null || action == null
        ? null
        : () {
            Navigator.pop(sheet);
            action();
          },
  );

  @override
  Widget build(BuildContext context) {
    final alertsState = ref.watch(visibleAlertsProvider);
    final alerts = alertsState.value ?? const <AppAlert>[];
    final inventoryAlerts = alerts.where(_inventoryAlert).toList();
    final openAlerts = inventoryAlerts.where((a) => !a.isRead).length;
    return StreamBuilder<List<InventoryItem>>(
      stream: _catalogStream ??=
          widget.catalog ?? inventoryFor(context).watchCatalog(),
      builder: (context, stock) => StreamBuilder<List<FermentationBatch>>(
        stream: _batchStream ??=
            widget.batches ?? inventoryFor(context).watchActiveBatches(),
        builder: (context, batchSnapshot) => StreamBuilder<List<DryingRun>>(
          stream: _dryingStream ??=
              (widget.drying ??
                      (widget.catalog == null
                          ? inventoryFor(context).watchDryingRuns()
                          : Stream.value(const <DryingRun>[])))
                  .map((runs) {
                    final staffId = ref.read(staffProvider).value?.uid;
                    if (staffId != null) {
                      Future.microtask(() {
                        if (mounted) {
                          return ref
                              .read(alertsRepositoryProvider)
                              .syncDueDryingAlerts(userId: staffId, runs: runs);
                        }
                      });
                    }
                    return runs;
                  }),
          builder: (context, dryingSnapshot) {
            final items = stock.data ?? const <InventoryItem>[];
            final batches = batchSnapshot.data ?? const <FermentationBatch>[];
            final drying = dryingSnapshot.data ?? const <DryingRun>[];
            return Scaffold(
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              appBar: AppBar(
                toolbarHeight: 56,
                title: const Text('Inventory'),
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'Inventory menu',
                    onSelected: (choice) {
                      if (choice == 'reports') {
                        showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => const FractionallySizedBox(
                            heightFactor: 0.85,
                            child: InventoryReportsScreen(),
                          ),
                        );
                      } else {
                        open(context, const InventorySettingsScreen());
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'reports',
                        child: Text('Export reports'),
                      ),
                      PopupMenuItem(
                        value: 'settings',
                        child: Text('Inventory settings'),
                      ),
                    ],
                  ),
                ],
                bottom: TabBar(
                  controller: tabs,
                  isScrollable: false,
                  labelColor:
                      Theme.of(context).appBarTheme.foregroundColor ??
                      Theme.of(context).colorScheme.onSurface,
                  unselectedLabelColor:
                      (Theme.of(context).appBarTheme.foregroundColor ??
                              Theme.of(context).colorScheme.onSurface)
                          .withValues(alpha: .75),
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.normal,
                    fontSize: 12,
                  ),
                  indicatorColor: InventoryPalette.of(context).sun,
                  indicatorWeight: 3,
                  labelPadding: EdgeInsets.zero,
                  tabs: [
                    const Tab(text: 'Summary'),
                    const Tab(
                      child: Text('In progress', textAlign: TextAlign.center),
                    ),
                    Tab(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Flexible(
                            child: Text(
                              'Alerts',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (openAlerts > 0) ...[
                            const SizedBox(width: 2),
                            CircleAvatar(
                              radius: 9,
                              backgroundColor: AppColors.alert,
                              child: Text(
                                '$openAlerts',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const Tab(text: 'History'),
                  ],
                ),
              ),
              floatingActionButton: FloatingActionButton(
                tooltip: 'Inventory actions',
                onPressed: () => _actions(items),
                child: AnimatedRotation(
                  turns: _actionsOpen ? .125 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 250),
                  child: const Icon(Icons.add),
                ),
              ),
              body: stock.hasError
                  ? Center(child: Text('Could not load stock: ${stock.error}'))
                  : !stock.hasData
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: SkeletonLoader(lines: 5),
                    )
                  : TabBarView(
                      controller: tabs,
                      children: [
                        StreamBuilder<List<StockCount>>(
                          stream: _watchRecentCounts(),
                          builder: (context, snapshot) => _summary(
                            items,
                            batches,
                            drying,
                            openAlerts,
                            snapshot.data ?? const <StockCount>[],
                            countsLoaded: snapshot.hasData,
                          ),
                        ),
                        _progress(batches, drying),
                        alertsState.hasError
                            ? const EmptyState(
                                icon: Icons.error_outline,
                                message: "Couldn't load alerts. Check your connection.",
                              )
                            : !alertsState.hasValue
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: SkeletonLoader(lines: 4),
                              )
                            : _alerts(inventoryAlerts),
                        _history(items),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }

  bool _inventoryAlert(AppAlert a) =>
      a.type == AlertType.lowStock ||
      a.type == AlertType.fermentation ||
      a.type == AlertType.quality ||
      (a.type == AlertType.system &&
          (a.targetType == 'inventoryItem' || a.targetType == 'dryingRun'));

  Widget _tile(
    String label,
    String value,
    IconData icon,
    VoidCallback tap, {
    bool warning = false,
    Widget? detail,
  }) => SummaryTile(
    icon: icon,
    value: value,
    label: label,
    onTap: tap,
    detail: detail,
  );

  Widget _summary(
    List<InventoryItem> items,
    List<FermentationBatch> batches,
    List<DryingRun> drying,
    int alerts,
    List<StockCount> counts, {
    bool countsLoaded = true,
  }) {
    final low = items.where((i) => i.quantityOnHand <= i.reorderLevel).length;
    final fermented = items
        .where(
          (i) =>
              i.category == InventoryCategory.bean &&
              i.variant == InventoryVariant.fermented,
        )
        .fold<int>(0, (n, i) => n + i.quantityOnHand);
    final dried = items
        .where(
          (i) =>
              i.category == InventoryCategory.bean &&
              i.variant == InventoryVariant.dried,
        )
        .fold<int>(0, (n, i) => n + i.quantityOnHand);
    final active = batches
        .where((b) => b.status == FermentationStatus.fermenting)
        .length;
    final dryingCount = drying
        .where((d) => d.status == DryingStatus.drying)
        .length;
    final visible = items
        .where(
          (i) =>
              filter == 'All' ||
              (filter == 'Low or out' && status(i) != 'In stock') ||
              status(i) == filter ||
              (filter == 'Low' && status(i) == 'Low'),
        )
        .where((i) => i.name.toLowerCase().contains(search))
        .toList();
    final now = DateTime.now();
    final manila = manilaTime(now);
    final staff = ref.watch(staffProvider).value;
    final dayKey = manilaDayKey(now);
    if (staff != null) {
      _loadChecks(staff.uid, dayKey);
    }
    final tasks = deriveTodayTasks(
      now: now,
      items: items,
      batches: batches,
      drying: drying,
      counts: counts,
      countsLoaded: countsLoaded,
    );
    return RefreshIndicator(
      onRefresh: () async {
        if (widget.catalog != null) return;
        try {
          await inventoryFor(context)
              .loadCatalog()
              .timeout(const Duration(seconds: 15));
        } catch (error, stack) {
          debugPrint('Inventory refresh failed: $error\n$stack');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  "Couldn't refresh. Check your connection and try again.",
                ),
              ),
            );
          }
        }
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              manila.hour < 12
                  ? 'Good morning'
                  : manila.hour < 18
                  ? 'Good afternoon'
                  : 'Good evening',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            TextButton.icon(
              onPressed: () => tabs.animateTo(2),
              icon: Icon(
                alerts > 0
                    ? Icons.notifications_active_outlined
                    : Icons.check_circle_outline,
              ),
              label: Text(
                alerts > 0
                    ? '$alerts ${alerts == 1 ? 'thing needs' : 'things need'} attention'
                    : 'All caught up.',
              ),
            ),
            _todayCard(tasks, batches, drying, staff?.uid, dayKey),
            const SizedBox(height: 16),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1,
              children: [
                _tile(
                  'Low stock',
                  '$low',
                  Icons.warning_amber_rounded,
                  () => setState(() => filter = 'Low or out'),
                  warning: low > 0,
                ),
                _tile(
                  'Ready: FT / TB',
                  '${(fermented / 1000).toStringAsFixed(1)} / ${(dried / 1000).toStringAsFixed(1)} kg',
                  Icons.inventory_2_outlined,
                  _production,
                  detail: Column(
                    children: [
                      Row(
                        children: [
                          const BatchTag(code: 'FT'),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              '${(fermented / 1000).toStringAsFixed(1)} kg',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const BatchTag(code: 'TB'),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              '${(dried / 1000).toStringAsFixed(1)} kg',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _tile(
                  'Fermenting / Drying',
                  '$active / $dryingCount',
                  Icons.sunny,
                  () => tabs.animateTo(1),
                ),
                _tile(
                  'Open alerts',
                  '$alerts',
                  Icons.notifications_outlined,
                  () => tabs.animateTo(2),
                ),
              ],
            ),
            const SizedBox(height: 24),
            if (items.length > 12) ...[
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Search stock',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (s) =>
                    setState(() => search = s.toLowerCase().trim()),
              ),
              Wrap(
                spacing: AppSpacing.small,
                children: [
                  for (final f in ['All', 'Low', 'Out', 'Low or out'])
                    ChoiceChip(
                      label: Text(f),
                      selected: filter == f,
                      onSelected: (_) => setState(() => filter = f),
                    ),
                ],
              ),
            ],
            if (items.length <= 12 && filter != 'All')
              Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  label: Text('$filter stock'),
                  onDeleted: () => setState(() => filter = 'All'),
                ),
              ),
            for (final category in InventoryCategory.values)
              _section(
                category,
                visible.where((i) => i.category == category).toList(),
                items.where((i) => i.category == category).toList(),
                batches,
                drying,
              ),
          ],
        ),
      ),
    );
  }

  Widget _todayCard(
    List<TodayTask> tasks,
    List<FermentationBatch> batches,
    List<DryingRun> drying,
    String? userId,
    String day,
  ) {
    final remaining = tasks
        .where((task) => !_manualDone.contains(task.id))
        .toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Today', style: Theme.of(context).textTheme.titleLarge),
            if (remaining.isEmpty)
              const ListTile(
                leading: Icon(Icons.check_circle_outline),
                title: Text('All done for today'),
              ),
            if (remaining.isNotEmpty)
              for (final task in tasks)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(switch (task.kind) {
                    TodayTaskKind.fermentation => Icons.inventory_2_outlined,
                    TodayTaskKind.drying => Icons.sunny,
                    TodayTaskKind.readyFermented ||
                    TodayTaskKind.readyDried => Icons.grain,
                    TodayTaskKind.reorder => Icons.shopping_cart_outlined,
                    TodayTaskKind.count => Icons.fact_check_outlined,
                  }),
                  title: Text(
                    task.label,
                    style: _manualDone.contains(task.id)
                        ? const TextStyle(
                            decoration: TextDecoration.lineThrough,
                          )
                        : null,
                  ),
                  trailing: Checkbox(
                    value: _manualDone.contains(task.id),
                    onChanged: userId == null || _savingChecks.contains(task.id)
                        ? null
                        : (value) =>
                              _setCheck(userId, day, task.id, value ?? false),
                  ),
                  onTap: () => _openTodayTask(task, batches, drying),
                ),
          ],
        ),
      ),
    );
  }

  void _openTodayTask(
    TodayTask task,
    List<FermentationBatch> batches,
    List<DryingRun> drying,
  ) {
    switch (task.kind) {
      case TodayTaskKind.fermentation:
        final batch = batches.where((b) => b.id == task.sourceId).firstOrNull;
        if (batch != null) _sheet(CompleteBatchScreen(batch: batch));
      case TodayTaskKind.drying:
        final run = drying.where((d) => d.id == task.sourceId).firstOrNull;
        final staff = ref.read(staffProvider).value;
        if (run != null && staff != null) {
          open(
            context,
            CompleteDryingScreen(
              repository: inventoryFor(context),
              userId: staff.uid,
              run: run,
            ),
          );
        }
      case TodayTaskKind.readyFermented:
      case TodayTaskKind.readyDried:
        _production();
      case TodayTaskKind.reorder:
        tabs.animateTo(0);
        setState(() => filter = 'Low or out');
      case TodayTaskKind.count:
        _count();
    }
  }

  Widget _section(
    InventoryCategory category,
    List<InventoryItem> visible,
    List<InventoryItem> all,
    List<FermentationBatch> batches,
    List<DryingRun> drying,
  ) {
    final label = switch (category) {
      InventoryCategory.bean => 'Beans',
      InventoryCategory.tablea => 'Tablea',
      InventoryCategory.packaging => 'Packaging',
    };
    final lowCount = all
        .where((i) => i.quantityOnHand <= i.reorderLevel)
        .length;
    return Card(
      margin: const EdgeInsets.only(bottom: 24),
      child: ExpansionTile(
        key: PageStorageKey(label),
        initiallyExpanded: expanded[category] ?? true,
        onExpansionChanged: (value) => expanded[category] = value,
        leading: InventoryKindIcon(
          kind: switch (category) {
            InventoryCategory.bean => InventoryKind.beans,
            InventoryCategory.tablea => InventoryKind.tablea,
            InventoryCategory.packaging => InventoryKind.packaging,
          },
        ),
        title: Row(
          children: [
            Expanded(child: Text('$label (${all.length})')),
            if (lowCount > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.errorContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$lowCount low',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onErrorContainer,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        children: visible.isEmpty
            ? [const ListTile(title: Text('No matching items'))]
            : [
                for (final item in visible)
                  ListTile(
                    title: Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (item.variant == InventoryVariant.fermented ||
                            item.variant == InventoryVariant.fermentedTablea)
                          const BatchTag(code: 'FT')
                        else if (item.variant == InventoryVariant.dried ||
                            item.variant == InventoryVariant.regularTablea)
                          const BatchTag(code: 'TB'),
                      ],
                    ),
                    leading: InventoryKindIcon(
                      kind: category == InventoryCategory.bean
                          ? InventoryKind.beans
                          : category == InventoryCategory.tablea
                          ? InventoryKind.tablea
                          : item.variant == InventoryVariant.sticker
                          ? InventoryKind.stickers
                          : InventoryKind.packaging,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 6),
                        StockGauge(
                          quantity: item.quantityOnHand,
                          reorderPoint: item.reorderLevel,
                          unit: item.unit == InventoryUnit.g ? 'kg' : 'pcs',
                        ),
                        if (category == InventoryCategory.bean &&
                            item.variant == InventoryVariant.fermented &&
                            (batches.isNotEmpty || drying.isNotEmpty))
                          Text(
                            '+ ${quantity(batches.where((b) => b.status == FermentationStatus.fermenting).fold<int>(0, (n, b) => n + b.wetWeightG) + drying.where((d) => d.status == DryingStatus.drying).fold<int>(0, (n, d) => n + d.inputWeightG), InventoryUnit.g)} wet beans fermenting or drying',
                          ),
                      ],
                    ),
                    onTap: () => open(context, ItemScreen(id: item.id)),
                  ),
              ],
      ),
    );
  }

  Widget _progress(List<FermentationBatch> batches, List<DryingRun> drying) {
    final active =
        batches.where((b) => b.status == FermentationStatus.fermenting).toList()
          ..sort((a, b) => a.endsAt.compareTo(b.endsAt));
    final wet = drying.where((d) => d.status == DryingStatus.drying).toList()
      ..sort(
        (a, b) =>
            (a.dueAt?.toDate() ??
                    a.startedAt.toDate().add(const Duration(days: 7)))
                .compareTo(
                  b.dueAt?.toDate() ??
                      b.startedAt.toDate().add(const Duration(days: 7)),
                ),
      );
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        Text('Fermenting', style: Theme.of(context).textTheme.titleLarge),
        if (active.isEmpty)
          const EmptyState(
            icon: Icons.all_inbox_outlined,
            message: 'Nothing fermenting right now.',
          ),
        for (final batch in active)
          InventoryReveal(
            index: active.indexOf(batch),
            child: Card(
              child: Padding(
                padding: AppSpacing.inset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${fermentationBoxLabel(batch.boxNumber)} · ${batch.supplier ?? 'Supplier unknown'}',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '${quantity(batch.wetWeightG, InventoryUnit.g)} wet beans',
                    ),
                    const SizedBox(height: 12),
                    StageTracker(
                      stage: BeanStage.fermentation,
                      startedAt: batch.startedAt.toDate(),
                      dueAt: batch.endsAt.toDate(),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => open(
                        context,
                        WetBeanLotDetailScreen(
                          repository: inventoryFor(context),
                          batch: batch,
                        ),
                      ),
                      icon: const Icon(Icons.insights_outlined),
                      label: const Text('View weight stages'),
                    ),
                    FilledButton(
                      onPressed: () =>
                          _sheet(CompleteBatchScreen(batch: batch)),
                      child: const Text('Move to sun drying'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        AppSpacing.gap,
        Text('Sun drying', style: Theme.of(context).textTheme.titleLarge),
        if (wet.isEmpty)
          const EmptyState(
            icon: Icons.wb_sunny_outlined,
            message: 'Nothing sun drying right now.',
          ),
        for (final run in wet)
          InventoryReveal(
            index: wet.indexOf(run),
            child: Card(
              child: Padding(
                padding: AppSpacing.inset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Sun Drying Rack ${run.rackNumber ?? '—'} · ${run.supplier ?? 'Supplier unknown'}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        if (run.sourceBatchId != null)
                          PopupMenuButton<String>(
                            tooltip: 'Drying options',
                            enabled: !_extendingRunIds.contains(run.id),
                            onSelected: (_) => _extendDrying(run),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'rain',
                                child: Text('Extend for rain'),
                              ),
                            ],
                          ),
                      ],
                    ),
                    Text(
                      '${quantity(run.wetWeightG ?? run.inputWeightG, InventoryUnit.g)} wet · ${quantity(run.inputWeightG, InventoryUnit.g)} after fermentation',
                    ),
                    const SizedBox(height: 12),
                    StageTracker(
                      stage: BeanStage.drying,
                      startedAt: run.startedAt.toDate(),
                      dueAt:
                          run.dueAt?.toDate() ??
                          run.startedAt.toDate().add(const Duration(days: 7)),
                      rainExtensionDays: run.rainExtensionDays,
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => open(
                        context,
                        WetBeanLotDetailScreen(
                          repository: inventoryFor(context),
                          drying: run,
                        ),
                      ),
                      icon: const Icon(Icons.insights_outlined),
                      label: const Text('View weight stages'),
                    ),
                    FilledButton(
                      onPressed: () {
                        final staff = ref.read(staffProvider).value;
                        if (staff != null) {
                          open(
                            context,
                            CompleteDryingScreen(
                              repository: inventoryFor(context),
                              userId: staff.uid,
                              run: run,
                            ),
                          );
                        }
                      },
                      child: Text(
                        run.sourceBatchId == null
                            ? 'Finish older drying run'
                            : 'Move to Fermented Beans Rack',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        AppSpacing.gap,
        Text('Production runs', style: Theme.of(context).textTheme.titleLarge),
        StreamBuilder<List<ProductionRun>>(
          stream: _runsStream ??=
              widget.runs ??
              (widget.catalog == null
                  ? inventoryFor(context).watchActiveProductionRuns()
                  : Stream.value(const <ProductionRun>[])),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Could not load production runs.');
            }
            if (!snapshot.hasData) return const SkeletonLoader(lines: 1);
            final active = snapshot.data!
                .where((run) => run.status == 'in_progress')
                .toList();
            if (active.isEmpty) {
              return const EmptyState(
                icon: Icons.play_circle_outline,
                message: 'No production run in progress.',
              );
            }
            return Column(
              children: [
                for (final run in active)
                  InventoryReveal(
                    index: active.indexOf(run),
                    child: Card(
                      child: Padding(
                        padding: AppSpacing.inset,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            BatchTag(code: run.batchCode ?? run.id),
                            const SizedBox(height: 8),
                            Text(
                              run.beanVariant == 'fermented'
                                  ? 'Fermented beans · FT'
                                  : 'Dried beans · TB',
                            ),
                            Text(
                              '${quantity(run.driedBeanWeightG, InventoryUnit.g)} taken · Started ${run.createdAt.toDate().toLocal().toString().substring(0, 16)}',
                            ),
                            TextButton.icon(
                              onPressed: () => open(
                                context,
                                ProductionRunDetailScreen(run: run),
                              ),
                              icon: const Icon(Icons.insights_outlined),
                              label: const Text('View details'),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: () {
                                final staff = ref.read(staffProvider).value;
                                if (staff != null) {
                                  open(
                                    context,
                                    FinishProductionRunScreen(
                                      repository: inventoryFor(context),
                                      userId: staff.uid,
                                      run: run,
                                    ),
                                  );
                                }
                              },
                              child: const Text('Finish'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _extendDrying(DryingRun run) async {
    if (_extendingRunIds.contains(run.id)) return;
    final note = TextEditingController();
    var days = 1;
    final result = await showDialog<({int days, String note})>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Extend for rain'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Sun Drying Rack ${run.rackNumber ?? '—'}'),
              Wrap(
                spacing: 8,
                children: [
                  for (final value in [1, 2, 3, 4, 5, 6, 7])
                    ChoiceChip(
                      label: Text('+$value day${value == 1 ? '' : 's'}'),
                      selected: days == value,
                      onSelected: (_) => setDialog(() => days = value),
                    ),
                ],
              ),
              TextField(
                controller: note,
                maxLength: 250,
                decoration: const InputDecoration(
                  labelText: 'What happened in the rain?',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (note.text.trim().isEmpty) return;
                Navigator.pop(dialog, (days: days, note: note.text.trim()));
              },
              child: const Text('Save extension'),
            ),
          ],
        ),
      ),
    );
    note.dispose();
    if (result == null || !mounted) return;
    setState(() => _extendingRunIds.add(run.id));
    try {
      await inventoryFor(context)
          .extendDrying(run: run, extraDays: result.days, note: result.note)
          .timeout(const Duration(seconds: 20));
      if (ref.read(staffProvider).value?.uid == run.userId) {
        try {
          await ref.read(alertsRepositoryProvider).clearDueDryingAlert(run);
        } catch (error) {
          debugPrint('Inventory old drying alert could not clear: $error');
        }
      }
      try {
        await ref
            .read(fermentationNotificationsProvider)
            .scheduleDrying(
              run.id,
              run.rackNumber ?? '—',
              (run.dueAt?.toDate() ??
                      run.startedAt.toDate().add(const Duration(days: 7)))
                  .add(Duration(days: result.days)),
              userId: run.userId,
            );
      } catch (error) {
        debugPrint('Inventory drying reminder failed: $error');
      }
      if (mounted) {
        inventorySuccessHaptic();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Drying time extended.')));
      }
    } catch (error, stack) {
      debugPrint(
        'Inventory rain extension failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stack',
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              "Couldn't save. Check your connection and try again.",
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _extendingRunIds.remove(run.id));
    }
  }

  Widget _alerts(List<AppAlert> alerts) {
    final open = alerts.where((a) => !a.isRead).toList();
    final done = alerts.where((a) => a.isRead).toList();
    int group(AppAlert a) =>
        a.type == AlertType.fermentation || a.type == AlertType.quality
        ? 0
        : a.type == AlertType.lowStock
        ? 1
        : 2;
    open.sort((a, b) => group(a).compareTo(group(b)));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        if (open.isEmpty)
          const EmptyState(
            icon: Icons.notifications_none_outlined,
            message: 'No alerts need action right now.',
          ),
        for (var i = 0; i < 3; i++) ...[
          if (open.any((a) => group(a) == i))
            Text(
              ['Needs action now', 'Low stock', 'Reminders'][i],
              style: Theme.of(context).textTheme.titleLarge,
            ),
          for (final alert in open.where((a) => group(a) == i))
            InventoryReveal(index: i, child: _alertCard(alert)),
        ],
        if (done.isNotEmpty)
          ExpansionTile(
            title: Text('Done (${done.length})'),
            children: [for (final a in done) _alertCard(a)],
          ),
      ],
    );
  }

  Widget _alertCard(AppAlert alert) => Card(
    color: alert.isRead
        ? Theme.of(context).colorScheme.surfaceContainerLow
        : InventoryPalette.of(context).cream,
    margin: const EdgeInsets.only(top: 12),
    child: Dismissible(
      key: ValueKey(alert.id),
      direction: alert.isRead
          ? DismissDirection.none
          : DismissDirection.endToStart,
      background: Container(
        color: InventoryPalette.of(context).leaf,
        alignment: Alignment.centerRight,
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.done, color: Colors.white),
              SizedBox(width: 8),
              Text('Done', style: TextStyle(color: Colors.white)),
            ],
          ),
        ),
      ),
      confirmDismiss: (_) async {
        try {
          await ref
              .read(alertsRepositoryProvider)
              .markAsRead(alert.id)
              .timeout(const Duration(seconds: 20));
          if (mounted) {
            inventorySuccessHaptic();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Alert moved to Done')),
            );
          }
          return true;
        } catch (error, stackTrace) {
          debugPrint(
            'Inventory alert acknowledgement failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stackTrace',
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  "Couldn't save. Check your connection and try again.",
                ),
              ),
            );
          }
          return false;
        }
      },
      child: Padding(
        padding: AppSpacing.inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  alert.targetType == 'dryingRun'
                      ? Icons.wb_sunny_outlined
                      : alert.type == AlertType.fermentation
                      ? Icons.all_inbox_outlined
                      : alert.type == AlertType.lowStock
                      ? Icons.inventory_2_outlined
                      : alert.type == AlertType.quality
                      ? Icons.fact_check_outlined
                      : Icons.notifications_outlined,
                  color: alert.targetType == 'dryingRun'
                      ? InventoryPalette.of(context).sun
                      : alert.type == AlertType.lowStock
                      ? Theme.of(context).colorScheme.error
                      : InventoryPalette.of(context).cacao,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    alert.title,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  alert.isRead
                      ? 'Done'
                      : alert.type == AlertType.lowStock
                      ? 'Low stock'
                      : 'Due',
                  style: TextStyle(
                    color: alert.isRead
                        ? InventoryPalette.of(context).leaf
                        : Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(alert.message),
            Text(
              alert.createdAt.toDate().toLocal().toString().substring(0, 16),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (!alert.isRead)
              TextButton(
                onPressed: () => _openAlertAction(alert),
                child: Text(
                  alert.type == AlertType.lowStock
                      ? 'Create requisition'
                      : alert.targetType == 'dryingRun'
                      ? 'Move to Fermented Beans Rack'
                      : alert.type == AlertType.fermentation
                      ? 'Move to sun drying'
                      : 'View discrepancy',
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Future<void> _openAlertAction(AppAlert alert) async {
    if (alert.type == AlertType.lowStock) {
      open(context, RequisitionFormScreen(initialItemId: alert.targetId));
      return;
    }
    if (alert.targetType == 'inventoryItem' && alert.targetId != null) {
      open(context, ItemScreen(id: alert.targetId!));
      return;
    }
    if (alert.targetType == 'dryingRun' && alert.targetId != null) {
      try {
        final repository = inventoryFor(context);
        final run = await repository
            .getDryingRun(alert.targetId!)
            .timeout(const Duration(seconds: 10));
        if (!mounted) return;
        final userId = ref.read(staffProvider).value?.uid;
        if (run == null ||
            userId == null ||
            run.status != DryingStatus.drying) {
          tabs.animateTo(1);
          return;
        }
        open(
          context,
          CompleteDryingScreen(
            repository: repository,
            userId: userId,
            run: run,
          ),
        );
      } catch (error, stack) {
        debugPrint('Inventory drying alert action failed: $error\n$stack');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Couldn't open this drying move. Try again."),
            ),
          );
        }
      }
      return;
    }
    if (alert.type == AlertType.fermentation && alert.targetId != null) {
      try {
        final batch = await inventoryFor(context)
            .getFermentationBatch(alert.targetId!)
            .timeout(const Duration(seconds: 10));
        if (!mounted) return;
        if (batch == null || batch.status != FermentationStatus.fermenting) {
          tabs.animateTo(1);
          return;
        }
        _sheet(CompleteBatchScreen(batch: batch));
      } catch (error, stack) {
        debugPrint(
          'Inventory fermentation alert action failed: $error\n$stack',
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text("Couldn't open this bean move. Try again."),
            ),
          );
        }
      }
      return;
    }
    open(context, const BatchScreen(discrepancies: true));
  }

  Widget _history(
    List<InventoryItem> items,
  ) => StreamBuilder<List<StockMovement>>(
    stream: _historyStream ??=
        widget.movements ??
        (widget.catalog == null
            ? inventoryFor(context).watchStockMovements(limit: historyLimit)
            : Stream.value(const <StockMovement>[])),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const EmptyState(
          icon: Icons.history_outlined,
          message: "Couldn't load stock history. Check your connection.",
        );
      }
      if (!snapshot.hasData) {
        return const Padding(
          padding: EdgeInsets.all(16),
          child: SkeletonLoader(lines: 5),
        );
      }
      final movements = snapshot.data!;
      final itemsById = {for (final item in items) item.id: item};
      final filtered = movements.where((m) {
        if (historyFilter == 'All') return true;
        final item = itemsById[m.itemId];
        return historyFilter == 'Corrections'
            ? m.reversalOf != null
            : item?.category.name.toLowerCase() ==
                  historyFilter.toLowerCase().replaceAll('beans', 'bean');
      }).toList();
      final groups = <String, List<StockMovement>>{};
      for (final movement in filtered) {
        groups
            .putIfAbsent(
              movement.productionRunId == null
                  ? movement.id
                  : 'run_${movement.productionRunId}',
              () => [],
            )
            .add(movement);
      }
      final entries = groups.values.toList()
        ..sort((a, b) => b.first.createdAt.compareTo(a.first.createdAt));
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          Wrap(
            spacing: AppSpacing.small,
            children: [
              for (final f in [
                'All',
                'Beans',
                'Tablea',
                'Packaging',
                'Corrections',
              ])
                ChoiceChip(
                  label: Text(f),
                  selected: historyFilter == f,
                  onSelected: (_) => setState(() => historyFilter = f),
                ),
            ],
          ),
          if (movements.isEmpty)
            const EmptyState(
              icon: Icons.history_outlined,
              message: 'No stock history yet.',
            ),
          for (var index = 0; index < entries.length; index++) ...[
            if (index == 0 ||
                !_sameDay(
                  entries[index].first.createdAt.toDate().toLocal(),
                  entries[index - 1].first.createdAt.toDate().toLocal(),
                ))
              Padding(
                padding: const EdgeInsets.only(top: 24, bottom: 12),
                child: Text(
                  _dateHeader(entries[index].first.createdAt.toDate()),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            if (entries[index].first.productionRunId != null)
              InventoryReveal(
                index: index,
                child: Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ExpansionTile(
                    leading: Icon(
                      Icons.precision_manufacturing_outlined,
                      color: InventoryPalette.of(context).cacao,
                    ),
                    title: Text(
                      _runTitle(entries[index]),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_time(entries[index].first.createdAt.toDate())),
                        if (entries[index].first.productionRunId!.startsWith(
                              'FT-',
                            ) ||
                            entries[index].first.productionRunId!.startsWith(
                              'TB-',
                            ))
                          BatchTag(code: entries[index].first.productionRunId!),
                      ],
                    ),
                    children: [
                      for (final movement in entries[index])
                        _movementTile(movement, items),
                      ListTile(
                        leading: const Icon(Icons.insights_outlined),
                        title: const Text('View production run details'),
                        onTap: () => _openProductionRunDetail(
                          entries[index].first.productionRunId!,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              InventoryReveal(
                index: index,
                child: Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: _movementTile(entries[index].first, items),
                ),
              ),
          ],
          if (widget.catalog == null)
            TextButton(
              onPressed: () => open(context, const DryStorageScreen()),
              child: const Text('Dried bean storage'),
            ),
          if (movements.length >= historyLimit)
            TextButton(
              onPressed: () => setState(() {
                historyLimit += 20;
                _historyStream = null;
              }),
              child: const Text('Load more'),
            ),
        ],
      );
    },
  );

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _openProductionRunDetail(String id) async {
    try {
      final run = await inventoryFor(context)
          .getProductionRun(id)
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (run == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Production run details are unavailable.'),
          ),
        );
        return;
      }
      open(context, ProductionRunDetailScreen(run: run));
    } catch (error, stack) {
      debugPrint('Inventory production run detail failed: $error\n$stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open this run. Try again.")),
        );
      }
    }
  }

  String _dateHeader(DateTime date) {
    final local = date.toLocal();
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
    return '${months[local.month - 1]} ${local.day}, ${local.year}';
  }

  String _time(DateTime date) {
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    return '$hour:${local.minute.toString().padLeft(2, '0')} ${local.hour < 12 ? 'AM' : 'PM'}';
  }

  String _runTitle(List<StockMovement> movements) {
    final output = movements
        .where((m) => m.type == StockMovementType.stockIn)
        .firstOrNull;
    return output == null
        ? 'Production run'
        : 'Made ${output.quantity} ${output.itemName}';
  }

  Widget _movementTile(StockMovement movement, List<InventoryItem> items) {
    final item = items.where((i) => i.id == movement.itemId).firstOrNull;
    final correction =
        movement.reversalOf != null || movement.stockCountId != null;
    final added = movement.type == StockMovementType.stockIn;
    final palette = InventoryPalette.of(context);
    final color = correction
        ? Theme.of(context).colorScheme.error
        : added
        ? palette.leaf
        : palette.cacao;
    final icon = correction
        ? Icons.edit_outlined
        : movement.productionRunId != null && !added
        ? Icons.precision_manufacturing_outlined
        : movement.dryingRunId != null || movement.fermentationBatchId != null
        ? Icons.swap_horiz_rounded
        : added &&
              (movement.receiptPath != null || movement.receivingId != null)
        ? Icons.move_to_inbox_outlined
        : added
        ? Icons.add_box_outlined
        : Icons.outbox_outlined;
    final reason = movement.productionRunId != null
        ? 'Production material'
        : inventoryMovementLabel(movement, null);
    return ListTile(
      leading: Icon(icon, color: color),
      title: Row(
        children: [
          Expanded(
            child: Text(
              movement.itemName,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${added ? '+' : '-'}${quantity(movement.quantity, item?.unit ?? InventoryUnit.pcs)}',
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
      subtitle: Text(
        '$reason · ${_time(movement.createdAt.toDate())}',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      onTap: item == null
          ? null
          : () => open(context, MovementHistoryScreen(item: item)),
    );
  }
}
