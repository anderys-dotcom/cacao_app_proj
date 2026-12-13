import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/app_spacing.dart';
import '../../../core/widgets/inventory_batch_card.dart';
import '../../../core/widgets/inventory_quantity_field.dart';
import '../../../core/staff_session.dart';
import '../../../data/inventory_repository.dart';
import '../../../models/fermentation_batch.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/inventory_item.dart';
import '../../../models/stock_movement.dart';
import '../inventory_providers.dart';
import 'inventory_home_view.dart';
import 'inventory_components.dart';
import '../../../models/drying_run.dart';
import '../../../models/production_run.dart';
import '../wet_locations.dart';
import 'inventory_workflows_screen.dart';
import 'inventory_charts.dart';
import 'inventory_detail_screens.dart';
import '../inventory_detail_data.dart';

const inventorySaveTimeout = Duration(seconds: 20);

void logInventorySaveError(String action, Object error, StackTrace stack) {
  debugPrint(
    'Inventory $action failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stack',
  );
}

void showInventorySaveError(BuildContext context) {
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text("Couldn't save. Check your connection and try again."),
    ),
  );
}

InventoryRepository inventoryFor(BuildContext context) =>
    ProviderScope.containerOf(
      context,
      listen: false,
    ).read(inventoryRepositoryProvider);
String staffUid(BuildContext context) => ProviderScope.containerOf(
  context,
  listen: false,
).read(staffProvider).requireValue!.uid;
String quantity(int value, InventoryUnit unit) => unit == InventoryUnit.g
    ? '${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 3)} kg'
    : '$value pcs';
String inventoryMovementLabel(
  StockMovement movement,
  FermentationBatch? fermentation,
) {
  if (fermentation != null) {
    return '${fermentationBoxLabel(fermentation.boxNumber)} · ${fermentation.supplier ?? 'Supplier unknown'}';
  }
  if (movement.fermentationBatchId != null ||
      movement.reason.startsWith('Fermentation batch ')) {
    return 'Fermentation stock movement';
  }
  if (movement.productionRunId != null) {
    return 'Production run ${movement.productionRunId}';
  }
  return movement.reason;
}

int? oneDecimalKgToGrams(String raw) {
  final value = raw.trim();
  if (!RegExp(r'^\d+(?:\.\d)?$').hasMatch(value)) return null;
  final parts = value.split('.');
  final whole = int.tryParse(parts.first);
  if (whole == null) return null;
  return whole * 1000 + (parts.length == 2 ? int.parse(parts[1]) * 100 : 0);
}

String status(InventoryItem item) => item.quantityOnHand == 0
    ? 'Out'
    : item.quantityOnHand <= item.reorderLevel
    ? 'Low'
    : 'In stock';
Color statusColor(InventoryItem item) => item.quantityOnHand == 0
    ? AppColors.alert
    : item.quantityOnHand <= item.reorderLevel
    ? AppColors.warning
    : AppColors.success;
void open(BuildContext context, Widget screen) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
void openInventorySheet(BuildContext context, Widget form) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => FractionallySizedBox(
        heightFactor: 0.9,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: form,
        ),
      ),
    );

class InventoryScreen extends StatelessWidget {
  const InventoryScreen({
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
  Widget build(BuildContext context) => InventoryHomeView(
    catalog: catalog,
    batches: batches,
    drying: drying,
    runs: runs,
    movements: movements,
  );
}

class CatalogList extends StatefulWidget {
  const CatalogList({
    super.key,
    required this.onSelected,
    this.search = '',
    this.filter = 'All',
    this.catalog,
    this.category,
  });
  final void Function(InventoryItem) onSelected;
  final String search;
  final String filter;
  final Stream<List<InventoryItem>>? catalog;
  final InventoryCategory? category;
  @override
  State<CatalogList> createState() => _CatalogListState();
}

class _CatalogListState extends State<CatalogList> {
  Future<({List<InventoryItem> items, bool cached})>? allPages;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<InventoryItem>>(
    stream: widget.catalog ?? inventoryFor(context).watchCatalog(),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const EmptyState(
          message: "Couldn't load stock. Check your connection.",
        );
      }
      if (!snapshot.hasData) {
        return const InventoryLoading();
      }
      if (allPages != null) {
        return FutureBuilder(
          future: allPages,
          builder: (context, pages) {
            if (pages.hasError) {
              return const EmptyState(
                message: "Couldn't load more stock. Try again.",
              );
            }
            if (!pages.hasData) {
              return const InventoryLoading();
            }
            final current = {
              for (final item in pages.data!.items) item.id: item,
            };
            for (final item in snapshot.data!) {
              current[item.id] = item;
            }
            return _list(context, current.values.toList(), false);
          },
        );
      }
      return _list(context, snapshot.data!, snapshot.data!.length == 50);
    },
  );

  Widget _list(BuildContext context, List<InventoryItem> source, bool more) {
    final items = source
        .where(
          (item) =>
              (widget.category == null || item.category == widget.category) &&
              (item.name.toLowerCase().contains(widget.search) ||
                  item.id.toLowerCase().contains(widget.search)) &&
              (widget.filter == 'All' ||
                  status(item) == widget.filter ||
                  (widget.filter == 'Low or out' &&
                      status(item) != 'In stock')),
        )
        .toList();
    if (items.isEmpty && !more) {
      return const EmptyState(
        icon: Icons.search_off_outlined,
        message: 'No matching items.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      itemCount: items.length + (more ? 1 : 0),
      separatorBuilder: (_, _) =>
          const Divider(height: 1, thickness: 1, color: Color(0xFFD0D0D0)),
      itemBuilder: (context, index) {
        if (index == items.length) {
          return TextButton(
            onPressed: () =>
                setState(() => allPages = inventoryFor(context).loadCatalog()),
            child: const Text('Load more items'),
          );
        }
        final item = items[index];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 6),
          title: Row(
            children: [
              Expanded(
                child: Text(
                  item.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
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
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${item.id} · ${item.variant.wireValue.replaceAll('_', ' ')}',
              ),
              Text(
                quantity(item.quantityOnHand, item.unit),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(
                status(item),
                style: TextStyle(color: statusColor(item), fontSize: 12),
              ),
            ],
          ),
          onTap: () => widget.onSelected(item),
        );
      },
    );
  }
}

class StockScreen extends StatefulWidget {
  const StockScreen({super.key, this.initialFilter = 'All', this.catalog});
  final String initialFilter;
  final Stream<List<InventoryItem>>? catalog;
  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  String search = '';
  late String filter = widget.initialFilter;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Stock')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            decoration: const InputDecoration(
              hintText: 'Search name or item code',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (value) =>
                setState(() => search = value.toLowerCase().trim()),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final choice in ['All', 'Low or out', 'Low', 'Out'])
                ChoiceChip(
                  label: Text(choice),
                  selected: filter == choice,
                  onSelected: (_) => setState(() => filter = choice),
                ),
            ],
          ),
        ),
        Expanded(
          child: CatalogList(
            catalog: widget.catalog,
            search: search,
            filter: filter,
            onSelected: (item) => open(context, ItemScreen(id: item.id)),
          ),
        ),
      ],
    ),
  );
}

class ItemScreen extends StatefulWidget {
  const ItemScreen({super.key, required this.id});
  final String id;
  @override
  State<ItemScreen> createState() => _ItemScreenState();
}

class _ItemScreenState extends State<ItemScreen> {
  int adjustment = 0;
  bool saving = false;
  final Map<String, Future<FermentationBatch?>> _linkedBatches = {};
  Future<
    ({StockTrend trend, List<SourceLot> lots, List<StockMovement> movements})
  >?
  _detail;
  int? _detailQuantity;

  Future<
    ({StockTrend trend, List<SourceLot> lots, List<StockMovement> movements})
  >
  _loadDetail(InventoryItem item) async {
    final repository = inventoryFor(context);
    final movements = await repository
        .loadAllItemMovements(item.id)
        .timeout(const Duration(seconds: 15));
    final lots = await repository
        .remainingItemLots(item, movements)
        .timeout(const Duration(seconds: 15));
    return (
      trend: buildStockTrend(
        currentQuantity: item.quantityOnHand,
        movements: movements,
        now: DateTime.now(),
      ),
      lots: lots,
      movements: movements,
    );
  }

  Future<void> _openLot(StockMovement? movement) async {
    if (movement == null) return;
    try {
      final repository = inventoryFor(context);
      final drying = movement.dryingRunId == null
          ? null
          : await repository
                .getDryingRun(movement.dryingRunId!)
                .timeout(const Duration(seconds: 10));
      final batch = movement.fermentationBatchId == null
          ? null
          : await repository
                .getFermentationBatch(movement.fermentationBatchId!)
                .timeout(const Duration(seconds: 10));
      if (!mounted || (drying == null && batch == null)) return;
      open(
        context,
        WetBeanLotDetailScreen(
          repository: repository,
          batch: batch,
          drying: drying,
        ),
      );
    } catch (error, stack) {
      debugPrint('Inventory lot detail failed: $error\n$stack');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't open this lot. Try again.")),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<InventoryItem?>(
    stream: inventoryFor(context).watchItem(widget.id),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyState(
            message: "Couldn't load this item. Check your connection.",
          ),
        );
      }
      if (snapshot.connectionState == ConnectionState.waiting) {
        return Scaffold(appBar: AppBar(), body: const InventoryLoading());
      }
      final item = snapshot.data;
      if (item == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const EmptyState(message: 'Item not found.'),
        );
      }
      final step = item.unit == InventoryUnit.g ? 1000 : 1;
      if (_detail == null || _detailQuantity != item.quantityOnHand) {
        _detailQuantity = item.quantityOnHand;
        _detail = _loadDetail(item);
      }
      return Scaffold(
        appBar: AppBar(title: Text(item.name)),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${item.id} · ${item.variant.wireValue.replaceAll('_', ' ')}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (item.variant == InventoryVariant.fermented ||
                    item.variant == InventoryVariant.fermentedTablea)
                  const BatchTag(code: 'FT')
                else if (item.variant == InventoryVariant.dried ||
                    item.variant == InventoryVariant.regularTablea)
                  const BatchTag(code: 'TB'),
              ],
            ),
            StreamBuilder<({InventoryItem? item, bool pending})>(
              stream: inventoryFor(context).watchItemState(item.id),
              builder: (context, writeState) => writeState.data?.pending == true
                  ? const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Pending sync',
                        style: TextStyle(
                          color: AppColors.warning,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('On hand'),
                    const SizedBox(height: 8),
                    StockGauge(
                      quantity: item.quantityOnHand,
                      reorderPoint: item.reorderLevel,
                      unit: item.unit == InventoryUnit.g ? 'kg' : 'pcs',
                      large: true,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            FutureBuilder<
              ({
                StockTrend trend,
                List<SourceLot> lots,
                List<StockMovement> movements,
              })
            >(
              future: _detail,
              builder: (context, detail) {
                if (detail.hasError) {
                  return Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const Text("Couldn't load stock details."),
                          TextButton(
                            onPressed: () =>
                                setState(() => _detail = _loadDetail(item)),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                if (!detail.hasData) return const SkeletonLoader(lines: 4);
                final data = detail.data!;
                final movementById = {
                  for (final movement in data.movements) movement.id: movement,
                };
                final location = item.category == InventoryCategory.bean
                    ? item.variant == InventoryVariant.fermented
                          ? 'Fermented Beans Rack'
                          : 'Storage Rack'
                    : 'Storage';
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: StockTrendChart(
                          trend: data.trend,
                          reorderPoint: item.reorderLevel,
                          unit: item.unit == InventoryUnit.g ? 'kg' : 'pcs',
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Lots on hand',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (data.lots.isEmpty) const Text('No stock on hand.'),
                    for (final lot in data.lots)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(lot.supplier),
                        subtitle: Text(
                          '${lot.id.startsWith('opening_') ? 'Earlier stock' : 'Received ${lot.receivedAt.toDate().toLocal().toString().substring(0, 10)}'} · $location',
                        ),
                        trailing: Text(quantity(lot.quantityG, item.unit)),
                        onTap:
                            movementById[lot.id]?.dryingRunId != null ||
                                movementById[lot.id]?.fermentationBatchId !=
                                    null
                            ? () => _openLot(movementById[lot.id])
                            : null,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    const Text(
                      'Adjust stock',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      onPressed: () => setState(() => adjustment -= step),
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                    Text(
                      '${adjustment >= 0 ? '+' : ''}${quantity(adjustment, item.unit)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    IconButton(
                      onPressed: () => setState(() => adjustment += step),
                      icon: const Icon(Icons.add_circle),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            StreamBuilder<List<StockMovement>>(
              stream: inventoryFor(context).watchItemMovements(item.id),
              builder: (context, movements) {
                if (!movements.hasData) return const LinearProgressIndicator();
                final entries = movements.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Recent movement',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (entries.isEmpty)
                      const EmptyState(
                        icon: Icons.history_outlined,
                        message: 'No stock changes yet.',
                      ),
                    for (final movement in entries)
                      FutureBuilder<FermentationBatch?>(
                        future:
                            movement.fermentationBatchId != null ||
                                movement.reason.startsWith(
                                  'Fermentation batch ',
                                )
                            ? _linkedBatches.putIfAbsent(
                                movement.fermentationBatchId ??
                                    movement.reason.substring(
                                      'Fermentation batch '.length,
                                    ),
                                () => inventoryFor(context)
                                    .getFermentationBatch(
                                      movement.fermentationBatchId ??
                                          movement.reason.substring(
                                            'Fermentation batch '.length,
                                          ),
                                    ),
                              )
                            : Future.value(null),
                        builder: (context, linked) => ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            '${movement.type == StockMovementType.stockIn ? '+' : '-'}${quantity(movement.quantity, item.unit)} ${movement.fermentationBatchId != null || movement.reason.startsWith('Fermentation batch ')
                                ? linked.data == null
                                      ? 'Fermentation record details unavailable'
                                      : 'From ${fermentationBoxLabel(linked.data!.boxNumber)} · ${linked.data!.supplier ?? 'Supplier unknown'}'
                                : inventoryMovementLabel(movement, null)}',
                          ),
                          subtitle: Text(
                            linked.data == null
                                ? movement.createdAt
                                      .toDate()
                                      .toLocal()
                                      .toString()
                                      .substring(0, 16)
                                : '${linked.data!.stageAt(DateTime.now())} · ${quantity(linked.data!.displayWeightG, InventoryUnit.g)} · ${linked.data!.startedAt.toDate().toLocal().toString().substring(0, 10)}',
                          ),
                        ),
                      ),
                    TextButton(
                      onPressed: () =>
                          open(context, MovementHistoryScreen(item: item)),
                      child: const Text('Show more'),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => open(
                      context,
                      MovementScreen(
                        item: item,
                        type: StockMovementType.stockIn,
                      ),
                    ),
                    child: const Text('Receive'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: saving || adjustment == 0
                        ? null
                        : () async {
                            setState(() => saving = true);
                            try {
                              final repository = inventoryFor(context);
                              final actorId = staffUid(context);
                              final movementId = await repository
                                  .recordMovement(
                                    item: item,
                                    userId: actorId,
                                    type: adjustment > 0
                                        ? StockMovementType.stockIn
                                        : StockMovementType.stockOut,
                                    quantity: adjustment.abs(),
                                    reason: 'Manual adjustment',
                                  )
                                  .timeout(inventorySaveTimeout);
                              if (context.mounted) {
                                inventorySuccessHaptic();
                                setState(() => adjustment = 0);
                                final messenger = ScaffoldMessenger.of(context);
                                messenger.showSnackBar(
                                  SnackBar(
                                    content: const Text('Adjustment saved'),
                                    action: SnackBarAction(
                                      label: 'Undo',
                                      onPressed: () async {
                                        try {
                                          await repository
                                              .reverseMovement(
                                                movementId,
                                                actorId,
                                              )
                                              .timeout(inventorySaveTimeout);
                                          inventorySuccessHaptic();
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                'Adjustment undone.',
                                              ),
                                            ),
                                          );
                                        } catch (error, stack) {
                                          logInventorySaveError(
                                            'adjustment undo',
                                            error,
                                            stack,
                                          );
                                          messenger.showSnackBar(
                                            const SnackBar(
                                              content: Text(
                                                "Couldn't undo. Check your connection and try again.",
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                    ),
                                  ),
                                );
                              }
                            } catch (error, stack) {
                              logInventorySaveError('adjustment', error, stack);
                              if (context.mounted) {
                                showInventorySaveError(context);
                              }
                            } finally {
                              if (mounted) setState(() => saving = false);
                            }
                          },
                    child: const Text('Save adjustment'),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class MovementHistoryScreen extends StatefulWidget {
  const MovementHistoryScreen({super.key, required this.item});
  final InventoryItem item;

  @override
  State<MovementHistoryScreen> createState() => _MovementHistoryScreenState();
}

class _MovementHistoryScreenState extends State<MovementHistoryScreen> {
  StockMovementType? filter;
  final entries = <StockMovement>[];
  final Map<String, Future<FermentationBatch?>> batches = {};
  final Map<String, Future<String>> names = {};
  bool loading = false;
  bool more = true;
  int generation = 0;

  String? linkedBatchId(StockMovement movement) =>
      movement.fermentationBatchId ??
      (movement.reason.startsWith('Fermentation batch ')
          ? movement.reason.substring('Fermentation batch '.length)
          : null);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading || !more) return;
    final token = generation;
    setState(() => loading = true);
    try {
      final page = await inventoryFor(context)
          .loadItemMovements(
            widget.item.id,
            type: filter,
            after: entries.isEmpty ? null : entries.last,
          )
          .timeout(const Duration(seconds: 15));
      if (!mounted || token != generation) return;
      setState(() {
        entries.addAll(page);
        more = page.length == 20;
      });
    } catch (error, stack) {
      logInventorySaveError('history load', error, stack);
      if (mounted && token == generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't load history. Try again.")),
        );
      }
    } finally {
      if (mounted && token == generation) setState(() => loading = false);
    }
  }

  void select(StockMovementType? value) {
    setState(() {
      filter = value;
      entries.clear();
      more = true;
      loading = false;
      generation++;
    });
    load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${widget.item.name} history')),
    body: ListView(
      padding: AppSpacing.inset,
      children: [
        Wrap(
          spacing: AppSpacing.small,
          children: [
            for (final choice in <StockMovementType?>[
              null,
              StockMovementType.stockIn,
              StockMovementType.stockOut,
            ])
              ChoiceChip(
                label: Text(
                  choice == null
                      ? 'All'
                      : choice == StockMovementType.stockIn
                      ? 'In'
                      : 'Out',
                ),
                selected: filter == choice,
                onSelected: (_) => select(choice),
              ),
          ],
        ),
        if (entries.isEmpty && !loading)
          const EmptyState(
            icon: Icons.history_outlined,
            message: 'No stock changes found.',
          ),
        for (final movement in entries)
          FutureBuilder<FermentationBatch?>(
            future: linkedBatchId(movement) == null
                ? Future.value(null)
                : batches.putIfAbsent(
                    linkedBatchId(movement)!,
                    () =>
                        inventoryFor(context)
                            .getFermentationBatch(linkedBatchId(movement)!),
                  ),
            builder: (context, batch) => FutureBuilder<String>(
              future: names.putIfAbsent(movement.userId, () async {
                final user =
                    await ProviderScope.containerOf(context, listen: false)
                        .read(inventoryUsersRepositoryProvider)
                        .getUser(movement.userId);
                return user?.name ?? movement.userId;
              }),
              builder: (context, actor) => Card(
                child: ListTile(
                  title: Text(
                    '${movement.type == StockMovementType.stockIn ? '+' : '-'}${quantity(movement.quantity, widget.item.unit)} · ${inventoryMovementLabel(movement, batch.data)}',
                  ),
                  subtitle: Text(
                    '${actor.data ?? movement.userId} · ${movement.createdAt.toDate().toLocal().toString().substring(0, 16)}\n${batch.data == null ? inventoryMovementLabel(movement, null) : '${batch.data!.stageAt(DateTime.now())} · ${quantity(batch.data!.displayWeightG, InventoryUnit.g)} · ${batch.data!.startedAt.toDate().toLocal().toString().substring(0, 10)}'}',
                  ),
                  isThreeLine: true,
                ),
              ),
            ),
          ),
        if (loading) const InventoryLoading(),
        if (more && !loading)
          TextButton(onPressed: load, child: const Text('Load more')),
      ],
    ),
  );
}

class SelectItemScreen extends StatelessWidget {
  const SelectItemScreen({
    super.key,
    required this.title,
    required this.action,
    this.category,
  });
  final String title;
  final String action;
  final InventoryCategory? category;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: CatalogList(
      category: category,
      onSelected: (item) => open(
        context,
        action == 'count'
            ? CountScreen(item: item)
            : MovementScreen(
                item: item,
                type: action == 'receive'
                    ? StockMovementType.stockIn
                    : StockMovementType.stockOut,
              ),
      ),
    ),
  );
}

class MovementScreen extends StatefulWidget {
  const MovementScreen({
    super.key,
    required this.item,
    required this.type,
    this.saveMovement,
  });
  final InventoryItem item;
  final StockMovementType type;
  final Future<String> Function(
    InventoryItem item,
    StockMovementType type,
    int quantity,
    String reason,
  )?
  saveMovement;
  @override
  State<MovementScreen> createState() => _MovementScreenState();
}

class _MovementScreenState extends State<MovementScreen> {
  final amount = TextEditingController();
  final reason = TextEditingController();
  bool saving = false;
  @override
  void dispose() {
    amount.dispose();
    reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.type == StockMovementType.stockIn ? 'Receive' : 'Dispatch',
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(widget.item.name, style: Theme.of(context).textTheme.titleLarge),
        if (widget.type == StockMovementType.stockOut)
          Text(
            'Available: ${quantity(widget.item.quantityOnHand, widget.item.unit)}',
          ),
        StreamBuilder<({InventoryItem? item, bool pending})>(
          stream: widget.saveMovement == null
              ? inventoryFor(context).watchItemState(widget.item.id)
              : Stream.value((item: null, pending: false)),
          builder: (context, state) => state.data?.pending == true
              ? const Text(
                  'Pending sync',
                  style: TextStyle(color: AppColors.warning),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Quantity (${widget.item.unit == InventoryUnit.g ? 'kg' : 'pcs'})',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: reason,
          decoration: const InputDecoration(labelText: 'Reason'),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: saving
              ? null
              : () async {
                  final entered = num.tryParse(amount.text.trim());
                  final count = widget.item.unit == InventoryUnit.g
                      ? entered == null
                            ? null
                            : entered * 1000
                      : entered;
                  if (count == null ||
                      count <= 0 ||
                      count != count.round() ||
                      reason.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Enter a valid quantity and reason.'),
                      ),
                    );
                    return;
                  }
                  if (widget.type == StockMovementType.stockOut &&
                      count.round() > widget.item.quantityOnHand) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          'Only ${quantity(widget.item.quantityOnHand, widget.item.unit)} is available.',
                        ),
                      ),
                    );
                    return;
                  }
                  setState(() => saving = true);
                  try {
                    final repository = widget.saveMovement == null
                        ? inventoryFor(context)
                        : null;
                    final actorId = widget.saveMovement == null
                        ? staffUid(context)
                        : null;
                    final movementId =
                        await (widget.saveMovement?.call(
                                  widget.item,
                                  widget.type,
                                  count.round(),
                                  reason.text,
                                ) ??
                                repository!.recordMovement(
                                  item: widget.item,
                                  userId: actorId!,
                                  type: widget.type,
                                  quantity: count.round(),
                                  reason: reason.text,
                                ))
                            .timeout(inventorySaveTimeout);
                    if (context.mounted) {
                      inventorySuccessHaptic();
                      final messenger = ScaffoldMessenger.of(context);
                      Navigator.pop(context);
                      messenger.showSnackBar(
                        SnackBar(
                          content: const Text('Movement saved'),
                          action: repository == null
                              ? null
                              : SnackBarAction(
                                  label: 'Undo',
                                  onPressed: () async {
                                    try {
                                      await repository
                                          .reverseMovement(movementId, actorId!)
                                          .timeout(inventorySaveTimeout);
                                      inventorySuccessHaptic();
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text('Movement undone.'),
                                        ),
                                      );
                                    } catch (error, stack) {
                                      logInventorySaveError(
                                        'movement undo',
                                        error,
                                        stack,
                                      );
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            "Couldn't undo. Check your connection and try again.",
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                ),
                        ),
                      );
                    }
                  } catch (error, stack) {
                    logInventorySaveError('movement', error, stack);
                    if (context.mounted) {
                      showInventorySaveError(context);
                    }
                  } finally {
                    if (mounted) setState(() => saving = false);
                  }
                },
          child: const Text('Save movement'),
        ),
      ],
    ),
  );
}

class CountScreen extends StatefulWidget {
  const CountScreen({super.key, required this.item});
  final InventoryItem item;
  @override
  State<CountScreen> createState() => _CountScreenState();
}

class _CountScreenState extends State<CountScreen> {
  final amount = TextEditingController();
  final investigation = TextEditingController();
  bool saving = false;
  @override
  void dispose() {
    amount.dispose();
    investigation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Physical count')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(widget.item.name),
        Text(
          'Current ${quantity(widget.item.quantityOnHand, widget.item.unit)}',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Counted quantity (${widget.item.unit == InventoryUnit.g ? 'kg' : 'pcs'})',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: investigation,
          maxLength: 500,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Investigation note when count differs',
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: saving
              ? null
              : () async {
                  final entered = num.tryParse(amount.text.trim());
                  final count = widget.item.unit == InventoryUnit.g
                      ? entered == null
                            ? null
                            : entered * 1000
                      : entered;
                  if (count == null || count < 0 || count != count.round()) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Enter a valid count.')),
                    );
                    return;
                  }
                  setState(() => saving = true);
                  try {
                    await inventoryFor(context)
                        .reconcileCount(
                          item: widget.item,
                          userId: staffUid(context),
                          countedQuantity: count.round(),
                          investigationNote: investigation.text,
                        )
                        .timeout(inventorySaveTimeout);
                    if (context.mounted) {
                      inventorySuccessHaptic();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Count reconciled')),
                      );
                      Navigator.pop(context);
                    }
                  } catch (error, stack) {
                    logInventorySaveError('count', error, stack);
                    if (context.mounted) {
                      showInventorySaveError(context);
                    }
                  } finally {
                    if (mounted) setState(() => saving = false);
                  }
                },
          child: const Text('Reconcile count'),
        ),
      ],
    ),
  );
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final code = TextEditingController();
  bool opening = false;
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Future<void> openCode(String value) async {
    if (opening || value.trim().isEmpty) return;
    setState(() => opening = true);
    try {
      final item = await inventoryFor(context)
          .getInventoryItem(value.trim())
          .timeout(const Duration(seconds: 10));
      if (!mounted) return;
      if (item == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Item code not found')));
      } else {
        open(context, ItemScreen(id: item.id));
      }
    } catch (error, stack) {
      logInventorySaveError('scan lookup', error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text("Couldn't find this item. Try again.")),
        );
      }
    }
    if (mounted) setState(() => opening = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan item')),
    body: Column(
      children: [
        Expanded(
          child: MobileScanner(
            onDetect: (capture) {
              final value = capture.barcodes.firstOrNull?.rawValue;
              if (value != null) openCode(value);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: code,
                  decoration: const InputDecoration(
                    labelText: 'Enter item code',
                  ),
                ),
              ),
              IconButton(
                onPressed: () => openCode(code.text),
                icon: const Icon(Icons.arrow_forward),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

String weightComparison(int variance) {
  if (variance == 0) return 'Weights match';
  final kind = variance < 0 ? 'Shortage' : 'Excess';
  return '$kind: ${quantity(variance.abs(), InventoryUnit.g)}';
}

class BatchScreen extends StatefulWidget {
  const BatchScreen({
    super.key,
    this.activeOnly = false,
    this.readyOnly = false,
    this.discrepancies = false,
    this.selectedBatchId,
  });
  final bool activeOnly;
  final bool readyOnly;
  final bool discrepancies;
  final String? selectedBatchId;
  @override
  State<BatchScreen> createState() => _BatchScreenState();
}

class _BatchScreenState extends State<BatchScreen> {
  Future<List<FermentationBatch>>? allPages;
  late final Timer clockTimer;

  @override
  void initState() {
    super.initState();
    clockTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    clockTimer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.discrepancies
            ? 'Discrepancies'
            : widget.activeOnly
            ? 'Fermenting'
            : 'Fermentation',
      ),
      actions: [
        if (!widget.discrepancies)
          IconButton(
            tooltip: 'Discrepancy reports',
            icon: const Icon(Icons.report_problem_outlined),
            onPressed: () =>
                open(context, const BatchScreen(discrepancies: true)),
          ),
      ],
    ),
    floatingActionButton: widget.discrepancies
        ? null
        : FloatingActionButton.extended(
            onPressed: () =>
                openInventorySheet(context, const StartBatchScreen()),
            label: const Text('Start fermentation'),
            icon: const Icon(Icons.add),
          ),
    body: StreamBuilder<List<FermentationBatch>>(
      stream: widget.activeOnly
          ? inventoryFor(context).watchActiveBatches()
          : inventoryFor(context).watchAllBatches(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const EmptyState(
            message:
                "Couldn't load fermentation records. Check your connection.",
          );
        }
        if (!snapshot.hasData) {
          return const InventoryLoading();
        }
        if (allPages != null) {
          return FutureBuilder<List<FermentationBatch>>(
            future: allPages,
            builder: (context, pages) {
              if (pages.hasError) {
                return const EmptyState(
                  message:
                      "Couldn't load more fermentation records. Try again.",
                );
              }
              if (!pages.hasData) {
                return const InventoryLoading();
              }
              final current = {
                for (final batch in pages.data!) batch.id: batch,
              };
              for (final batch in snapshot.data!) {
                current[batch.id] = batch;
              }
              return _list(context, current.values.toList(), false);
            },
          );
        }
        return _list(context, snapshot.data!, snapshot.data!.length == 50);
      },
    ),
  );

  Widget _list(
    BuildContext context,
    List<FermentationBatch> source,
    bool more,
  ) {
    final batches = source
        .where((batch) => !widget.discrepancies || ((batch.varianceG ?? 0) < 0 || (batch.varianceG ?? 0) > 1))
        .where(
          (batch) =>
              !widget.activeOnly ||
              batch.status == FermentationStatus.fermenting,
        )
        .where(
          (batch) =>
              !widget.readyOnly || batch.stageAt(DateTime.now()) == 'Ready',
        )
        .toList();
    if (widget.selectedBatchId != null) {
      batches.sort(
        (a, b) =>
            (b.id == widget.selectedBatchId ? 1 : 0) -
            (a.id == widget.selectedBatchId ? 1 : 0),
      );
    }
    if (batches.isEmpty && !more) {
      return EmptyState(
        icon: Icons.all_inbox_outlined,
        message: widget.discrepancies
            ? 'No discrepancies.'
            : 'No beans fermenting yet.',
        actionLabel: widget.discrepancies ? null : 'Start fermentation',
        onAction: widget.discrepancies
            ? null
            : () => openInventorySheet(context, const StartBatchScreen()),
      );
    }
    return ListView(
      children: [
        for (final batch in batches) ...[
          InventoryBatchCard(
            batch: batch,
            now: DateTime.now(),
            onComplete: () =>
                openInventorySheet(context, CompleteBatchScreen(batch: batch)),
          ),
          AppSpacing.smallGap,
        ],
        if (more)
          TextButton(
            onPressed: () => setState(
              () =>
                  allPages = inventoryFor(context)
                      .loadBatches(activeOnly: widget.activeOnly),
            ),
            child: const Text('Load more fermentation records'),
          ),
      ],
    );
  }
}

class StartBatchScreen extends ConsumerStatefulWidget {
  const StartBatchScreen({super.key, this.batches});
  final Stream<List<FermentationBatch>>? batches;
  @override
  ConsumerState<StartBatchScreen> createState() => _StartBatchScreenState();
}

class _StartBatchScreenState extends ConsumerState<StartBatchScreen> {
  final supplier = TextEditingController();
  final purchase = TextEditingController();
  final box = TextEditingController();
  final expected = TextEditingController();
  int? grams(String text) {
    if (!RegExp(r'^\d+(\.\d{1,3})?$').hasMatch(text.trim())) return null;
    final parts = text.trim().split('.');
    final fraction = parts.length == 1 ? '000' : parts.last.padRight(3, '0');
    return int.tryParse('${parts.first}$fraction');
  }

  final weight = TextEditingController();
  final hours = TextEditingController(text: '144');
  bool saving = false;
  @override
  void dispose() {
    supplier.dispose();
    purchase.dispose();
    box.dispose();
    expected.dispose();
    weight.dispose();
    hours.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Start fermentation')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'For a wet-bean requisition purchase, record the delivery in Receiving. It creates the fermentation batch from the receipt.',
        ),
        InventoryQuantityField(
          controller: weight,
          label: 'Wet weight (kg)',
          unit: 'kg',
          decimalPlaces: 3,
          onChanged: (_) => setState(() {}),
        ),
        AppSpacing.smallGap,
        for (final (controller, label) in [
          (supplier, 'Supplier'),
          (purchase, 'Purchase receipt reference'),
        ])
          TextField(
            controller: controller,
            enabled: !saving,
            maxLength: 120,
            decoration: InputDecoration(labelText: label),
          ),
        Text(
          'Choose a fermentation box',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        StreamBuilder<List<FermentationBatch>>(
          stream: widget.batches ?? inventoryFor(context).watchActiveBatches(),
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Text('Could not load boxes. Try again.');
            }
            if (!snapshot.hasData) return const SkeletonLoader(lines: 1);
            final occupied = {
              for (final batch in snapshot.data!)
                if (batch.status == FermentationStatus.fermenting)
                  fermentationBoxNumber(batch.boxNumber),
            };
            return Row(
              children: [
                for (final number in ['1', '2'])
                  Expanded(
                    child: ChoiceCard(
                      icon: Icons.all_inbox_outlined,
                      title: 'Box $number',
                      subtitle: occupied.contains(number) ? 'In use' : 'Free',
                      selected: box.text == number,
                      onTap: occupied.contains(number)
                          ? () {}
                          : () => setState(() => box.text = number),
                    ),
                  ),
              ],
            );
          },
        ),
        for (final (controller, label) in [
          (expected, 'Weight on purchase receipt (kg)'),
        ])
          TextField(
            controller: controller,
            enabled: !saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: label),
            onChanged: (_) => setState(() {}),
          ),
        if (grams(expected.text) case final purchased?)
          if (grams(weight.text) case final received?)
            if (purchased > 0 && received > 0)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(weightComparison(received - purchased)),
              ),
        const SizedBox(height: 12),
        Wrap(
          spacing: AppSpacing.small,
          children: [
            for (final days in [5, 6, 7])
              ChoiceChip(
                label: Text('$days days'),
                selected: hours.text == '${days * 24}',
                onSelected: (_) => setState(() => hours.text = '${days * 24}'),
              ),
          ],
        ),
        TextField(
          controller: hours,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Duration (hours)'),
          onChanged: (_) => setState(() {}),
        ),
        if (int.tryParse(hours.text) != null)
          Text(
            'Ends ${DateTime.now().add(Duration(hours: int.parse(hours.text))).toLocal().toString().substring(0, 16)}',
          ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: saving
              ? null
              : () async {
                  final received = grams(weight.text);
                  final purchased = grams(expected.text);
                  final duration = int.tryParse(hours.text) ?? 0;
                  final missingDetails = [
                    supplier,
                    purchase,
                    box,
                  ].any((field) => field.text.trim().isEmpty);
                  if (received == null ||
                      received <= 0 ||
                      purchased == null ||
                      purchased <= 0 ||
                      duration <= 0 ||
                      missingDetails) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Enter supplier, receipt, box, positive weights and duration.',
                        ),
                      ),
                    );
                    return;
                  }
                  setState(() => saving = true);
                  try {
                    final repository = inventoryFor(context);
                    final actorId = staffUid(context);
                    final startedAt = DateTime.now();
                    final batchCode = await ref
                        .read(batchCodesProvider)
                        .next(startedAt: startedAt)
                        .timeout(inventorySaveTimeout);
                    await repository
                        .startBatch(
                          userId: actorId,
                          supplier: supplier.text,
                          purchaseRef: purchase.text,
                          boxNumber: box.text,
                          purchaseWeightG: purchased,
                          wetWeightG: received,
                          durationHours: duration,
                          startedAt: startedAt,
                          batchCode: batchCode,
                          scheduleNotification: (id, endsAt) async {
                            try {
                              await ref
                                  .read(fermentationNotificationsProvider)
                                  .schedule(
                                    id,
                                    fermentationBoxLabel(box.text),
                                    endsAt,
                                    userId: actorId,
                                  );
                            } catch (error, stack) {
                              logInventorySaveError(
                                'fermentation reminder',
                                error,
                                stack,
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'The reminder could not be scheduled.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                          cancelNotification: ref
                              .read(fermentationNotificationsProvider)
                              .cancel,
                        )
                        .timeout(inventorySaveTimeout);
                    if (context.mounted) {
                      inventorySuccessHaptic();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Fermentation started.')),
                      );
                      Navigator.pop(context);
                    }
                  } catch (error, stack) {
                    logInventorySaveError('fermentation start', error, stack);
                    if (context.mounted) {
                      showInventorySaveError(context);
                    }
                  } finally {
                    if (mounted) setState(() => saving = false);
                  }
                },
          child: const Text('Start fermentation'),
        ),
      ],
    ),
  );
}

class CompleteBatchScreen extends ConsumerStatefulWidget {
  const CompleteBatchScreen({super.key, required this.batch});
  final FermentationBatch batch;
  @override
  ConsumerState<CompleteBatchScreen> createState() =>
      _CompleteBatchScreenState();
}

class _CompleteBatchScreenState extends ConsumerState<CompleteBatchScreen> {
  final weight = TextEditingController();
  String? rackNumber;
  bool saving = false;
  @override
  void dispose() {
    weight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Move to sun drying')),
    body: StreamBuilder<List<InventoryItem>>(
      stream: inventoryFor(context).watchCatalog(),
      builder: (context, stock) => StreamBuilder<List<DryingRun>>(
        stream: inventoryFor(context).watchDryingRuns(),
        builder: (context, runs) {
          if (stock.hasError || runs.hasError) {
            return const Center(
              child: Text('Could not load the drying racks. Try again.'),
            );
          }
          if (!stock.hasData || !runs.hasData) {
            return const Padding(
              padding: EdgeInsets.all(16),
              child: SkeletonLoader(),
            );
          }
          final options =
              stock.data!
                  .where(
                    (item) =>
                        item.category == InventoryCategory.bean &&
                        item.variant == InventoryVariant.fermented &&
                        item.unit == InventoryUnit.g,
                  )
                  .toList()
                ..sort((a, b) => a.name.compareTo(b.name));
          final destination =
              options
                  .where((i) => i.name.toLowerCase() == 'fermented beans')
                  .firstOrNull ??
              options.firstOrNull;
          final occupied = {
            for (final run in runs.data!)
              if (run.status == DryingStatus.drying && run.rackNumber != null)
                run.rackNumber!: run,
          };
          final available = [
            '1',
            '2',
          ].where((rack) => !occupied.containsKey(rack)).toList();
          final selected = available.contains(rackNumber)
              ? rackNumber
              : available.firstOrNull;
          final grams = oneDecimalKgToGrams(weight.text);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'From ${fermentationBoxLabel(widget.batch.boxNumber)} · ${widget.batch.supplier ?? 'Supplier unknown'}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${quantity(widget.batch.wetWeightG, InventoryUnit.g)} wet beans',
                      ),
                      const SizedBox(height: 12),
                      StageTracker(
                        stage: BeanStage.fermentation,
                        startedAt: widget.batch.startedAt.toDate(),
                        dueAt: widget.batch.endsAt.toDate(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'To Sun Drying Rack',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              for (final rack in ['1', '2'])
                ChoiceCard(
                  icon: Icons.wb_sunny_outlined,
                  title: 'Sun Drying Rack $rack',
                  subtitle: occupied[rack] == null ? 'Free' : 'In use',
                  selected: selected == rack,
                  onTap: occupied[rack] == null
                      ? () => setState(() => rackNumber = rack)
                      : () {},
                ),
              const SizedBox(height: 12),
              InventoryQuantityField(
                controller: weight,
                label: 'Weight after fermentation',
                unit: 'kg',
                onChanged: (_) => setState(() {}),
              ),
              if (grams != null)
                Text(
                  '${quantity(widget.batch.wetWeightG, InventoryUnit.g)} → ${quantity(grams, InventoryUnit.g)} · lost ${quantity(widget.batch.wetWeightG - grams, InventoryUnit.g)}',
                ),
              if (destination == null)
                const Text(
                  'Fermented Beans Rack stock item is missing. Ask an administrator to add it.',
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: saving || selected == null || destination == null
                    ? null
                    : () async {
                        if (grams == null ||
                            grams <= 0 ||
                            grams > widget.batch.wetWeightG) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Enter a weight up to the wet weight.',
                              ),
                            ),
                          );
                          return;
                        }
                        setState(() => saving = true);
                        try {
                          final actorId = staffUid(context);
                          final runId = await inventoryFor(context)
                              .moveBatchToDrying(
                                source: widget.batch,
                                destination: destination,
                                rackNumber: selected,
                                afterFermentationG: grams,
                                userId: actorId,
                              )
                              .timeout(const Duration(seconds: 20));
                          try {
                            final notifications = ref.read(
                              fermentationNotificationsProvider,
                            );
                            await notifications.cancel(widget.batch.id);
                            await notifications.scheduleDrying(
                              runId,
                              selected,
                              DateTime.now().add(const Duration(days: 7)),
                              userId: actorId,
                            );
                          } catch (error) {
                            debugPrint(
                              'Inventory drying reminder failed: $error',
                            );
                          }
                          if (context.mounted) {
                            inventorySuccessHaptic();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Beans moved to sun drying.'),
                              ),
                            );
                            Navigator.pop(context);
                          }
                        } catch (error, stack) {
                          debugPrint(
                            'Inventory fermentation move failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stack',
                          );
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  "Couldn't save. Check your connection and try again.",
                                ),
                              ),
                            );
                          }
                        } finally {
                          if (mounted) setState(() => saving = false);
                        }
                      },
                child: const Text('Move to sun drying'),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class InventorySettingsScreen extends StatelessWidget {
  const InventorySettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Inventory settings')),
    body: FutureBuilder(
      future: ProviderScope.containerOf(
        context,
        listen: false,
      ).read(inventoryUsersRepositoryProvider).getUser(staffUid(context)),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const EmptyState(
            message: "Couldn't load Inventory settings. Check your connection.",
          );
        }
        if (!snapshot.hasData) {
          return const InventoryLoading();
        }
        if (snapshot.data!.role != UserRole.admin) {
          return Column(
            children: [
              ListTile(
                title: const Text('Scan item'),
                onTap: () => open(context, const ScanScreen()),
              ),
              ListTile(
                title: const Text('Count history'),
                onTap: () => open(
                  context,
                  CountHistoryScreen(
                    repository: inventoryFor(context),
                    onMonthlyCount: () => open(
                      context,
                      MonthlyCountScreen(
                        repository: inventoryFor(context),
                        onCountItem: (item) =>
                            open(context, CountScreen(item: item)),
                      ),
                    ),
                    onNewCount: () => open(
                      context,
                      const SelectItemScreen(
                        title: 'Count stock',
                        action: 'count',
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return Column(
          children: [
            ListTile(
              title: const Text('Scan item'),
              onTap: () => open(context, const ScanScreen()),
            ),
            ListTile(
              title: const Text('Count history'),
              onTap: () => open(
                context,
                CountHistoryScreen(
                  repository: inventoryFor(context),
                  onMonthlyCount: () => open(
                    context,
                    MonthlyCountScreen(
                      repository: inventoryFor(context),
                      onCountItem: (item) =>
                          open(context, CountScreen(item: item)),
                    ),
                  ),
                  onNewCount: () => open(
                    context,
                    const SelectItemScreen(
                      title: 'Count stock',
                      action: 'count',
                    ),
                  ),
                ),
              ),
            ),
            ListTile(
              title: const Text('Add item'),
              trailing: const Icon(Icons.add),
              onTap: () => open(context, const AddItemScreen()),
            ),
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Choose an item to edit its reorder point'),
            ),
            Expanded(
              child: CatalogList(
                onSelected: (item) => open(context, ReorderScreen(item: item)),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class AddItemScreen extends StatefulWidget {
  const AddItemScreen({super.key});
  @override
  State<AddItemScreen> createState() => _AddItemScreenState();
}

class _AddItemScreenState extends State<AddItemScreen> {
  final code = TextEditingController();
  final name = TextEditingController();
  final reorder = TextEditingController();
  int? sizeG;
  InventoryVariant? stickerProduct;
  InventoryCategory category = InventoryCategory.bean;
  InventoryVariant variant = InventoryVariant.dried;
  InventoryUnit unit = InventoryUnit.g;
  bool saving = false;
  @override
  void dispose() {
    code.dispose();
    name.dispose();
    reorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Add item')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: code,
          decoration: const InputDecoration(labelText: 'Item code'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: name,
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 12),
        Text('Category', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final value in InventoryCategory.values) ...[
          ChoiceCard(
            icon: switch (value) {
              InventoryCategory.bean => Icons.spa_outlined,
              InventoryCategory.tablea => Icons.grid_view_rounded,
              InventoryCategory.packaging => Icons.inventory_2_outlined,
            },
            title: switch (value) {
              InventoryCategory.bean => 'Beans',
              InventoryCategory.tablea => 'Tablea',
              InventoryCategory.packaging => 'Packaging and stickers',
            },
            subtitle: switch (value) {
              InventoryCategory.bean => 'Stored by weight',
              InventoryCategory.tablea => 'Finished packs',
              InventoryCategory.packaging => 'Pouches and labels',
            },
            selected: category == value,
            onTap: () => setState(() {
              category = value;
              variant = switch (value) {
                InventoryCategory.bean => InventoryVariant.dried,
                InventoryCategory.tablea => InventoryVariant.regularTablea,
                InventoryCategory.packaging => InventoryVariant.pouch,
              };
              unit = value == InventoryCategory.bean
                  ? InventoryUnit.g
                  : InventoryUnit.pcs;
              sizeG = value == InventoryCategory.bean ? null : 120;
              stickerProduct = null;
            }),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 12),
        Text('Type', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        for (final value in InventoryVariant.values.where(
          (value) => category == InventoryCategory.bean
              ? value == InventoryVariant.dried ||
                    value == InventoryVariant.fermented
              : category == InventoryCategory.tablea
              ? value == InventoryVariant.regularTablea ||
                    value == InventoryVariant.fermentedTablea
              : value == InventoryVariant.pouch ||
                    value == InventoryVariant.sticker,
        )) ...[
          ChoiceCard(
            icon: switch (value) {
              InventoryVariant.dried => Icons.dry_outlined,
              InventoryVariant.fermented => Icons.shelves,
              InventoryVariant.regularTablea => Icons.grid_view_rounded,
              InventoryVariant.fermentedTablea => Icons.grid_view_rounded,
              InventoryVariant.pouch => Icons.inventory_2_outlined,
              InventoryVariant.sticker => Icons.label_outline,
            },
            title: switch (value) {
              InventoryVariant.dried => 'Dried beans · TB',
              InventoryVariant.fermented => 'Fermented beans · FT',
              InventoryVariant.regularTablea => 'Tablea · TB',
              InventoryVariant.fermentedTablea => 'Fermented tablea · FT',
              InventoryVariant.pouch => 'Pouch',
              InventoryVariant.sticker => 'Sticker',
            },
            subtitle: category == InventoryCategory.bean
                ? 'Stored on the rack'
                : category == InventoryCategory.tablea
                ? 'Finished product'
                : 'Used when packing tablea',
            selected: variant == value,
            onTap: () => setState(() {
              variant = value;
              stickerProduct = value == InventoryVariant.sticker
                  ? InventoryVariant.regularTablea
                  : null;
            }),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 12),
        Text('Counted in ${unit == InventoryUnit.g ? 'kg' : 'pieces'}'),
        if (category == InventoryCategory.tablea ||
            (category == InventoryCategory.packaging &&
                (variant == InventoryVariant.pouch ||
                    variant == InventoryVariant.sticker))) ...[
          const SizedBox(height: 12),
          Text('Product size', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final size in [120, 75]) ...[
            ChoiceCard(
              icon: Icons.grid_view_rounded,
              title: '$size g',
              subtitle: 'Packs of $size grams',
              selected: sizeG == size,
              onTap: () => setState(() => sizeG = size),
            ),
            const SizedBox(height: 8),
          ],
        ],
        if (variant == InventoryVariant.sticker &&
            category == InventoryCategory.packaging) ...[
          const SizedBox(height: 12),
          Text('Sticker for', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final product in [
            InventoryVariant.regularTablea,
            InventoryVariant.fermentedTablea,
          ]) ...[
            ChoiceCard(
              icon: Icons.label_outline,
              title: product == InventoryVariant.regularTablea
                  ? 'Tablea · TB'
                  : 'Fermented tablea · FT',
              subtitle: 'Use on matching packs',
              selected: stickerProduct == product,
              onTap: () => setState(() => stickerProduct = product),
            ),
            const SizedBox(height: 8),
          ],
        ],
        const SizedBox(height: 12),
        TextField(
          controller: reorder,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'Reorder point (${unit == InventoryUnit.g ? 'kg' : 'pcs'})',
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: saving
              ? null
              : () async {
                  final raw = num.tryParse(reorder.text.trim());
                  final level = unit == InventoryUnit.g
                      ? raw == null
                            ? null
                            : raw * 1000
                      : raw;
                  final id = code.text.trim();
                  final sizedProduct =
                      category == InventoryCategory.tablea ||
                      (category == InventoryCategory.packaging &&
                          (variant == InventoryVariant.pouch ||
                              variant == InventoryVariant.sticker));
                  if (id.isEmpty ||
                      id.contains('/') ||
                      name.text.trim().isEmpty ||
                      level == null ||
                      level < 0 ||
                      level != level.round() ||
                      (category == InventoryCategory.bean &&
                          unit != InventoryUnit.g) ||
                      (category != InventoryCategory.bean &&
                          unit != InventoryUnit.pcs) ||
                      (sizedProduct && sizeG == null) ||
                      (category == InventoryCategory.packaging &&
                          variant == InventoryVariant.sticker &&
                          stickerProduct == null)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Enter a valid code, name and reorder point.',
                        ),
                      ),
                    );
                    return;
                  }
                  setState(() => saving = true);
                  try {
                    await inventoryFor(context)
                        .createItem(
                          InventoryItem(
                            id: id,
                            name: name.text.trim(),
                            category: category,
                            variant: variant,
                            unit: unit,
                            quantityOnHand: 0,
                            reorderLevel: level.round(),
                            sizeG: sizedProduct ? sizeG : null,
                            productVariant: variant == InventoryVariant.sticker
                                ? stickerProduct
                                : null,
                          ),
                          userId: staffUid(context),
                        )
                        .timeout(inventorySaveTimeout);
                    if (context.mounted) {
                      inventorySuccessHaptic();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Item created.')),
                      );
                      Navigator.pop(context);
                    }
                  } catch (error, stack) {
                    logInventorySaveError('item create', error, stack);
                    if (context.mounted) {
                      showInventorySaveError(context);
                    }
                  } finally {
                    if (mounted) setState(() => saving = false);
                  }
                },
          child: const Text('Create item'),
        ),
      ],
    ),
  );
}

class ReorderScreen extends StatefulWidget {
  const ReorderScreen({super.key, required this.item});
  final InventoryItem item;
  @override
  State<ReorderScreen> createState() => _ReorderScreenState();
}

class _ReorderScreenState extends State<ReorderScreen> {
  final level = TextEditingController();
  bool saving = false;
  @override
  void dispose() {
    level.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.item.name)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Current reorder point ${quantity(widget.item.reorderLevel, widget.item.unit)}',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: level,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText:
                'New reorder point (${widget.item.unit == InventoryUnit.g ? 'kg' : 'pcs'})',
          ),
        ),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: saving
              ? null
              : () async {
                  final raw = num.tryParse(level.text.trim());
                  final amount = widget.item.unit == InventoryUnit.g
                      ? raw == null
                            ? null
                            : raw * 1000
                      : raw;
                  if (amount == null ||
                      amount < 0 ||
                      amount != amount.round()) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Enter a valid reorder point.'),
                      ),
                    );
                    return;
                  }
                  setState(() => saving = true);
                  try {
                    await inventoryFor(context)
                        .updateReorderLevel(
                          widget.item.id,
                          amount.round(),
                          itemName: widget.item.name,
                          userId: staffUid(context),
                        )
                        .timeout(inventorySaveTimeout);
                    if (context.mounted) {
                      inventorySuccessHaptic();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Reorder point saved.')),
                      );
                      Navigator.pop(context);
                    }
                  } catch (error, stack) {
                    logInventorySaveError('reorder point', error, stack);
                    if (context.mounted) {
                      showInventorySaveError(context);
                    }
                  } finally {
                    if (mounted) setState(() => saving = false);
                  }
                },
          child: const Text('Save reorder point'),
        ),
      ],
    ),
  );
}
