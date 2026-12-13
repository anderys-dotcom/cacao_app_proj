import 'package:material_ui/material_ui.dart';
import 'package:firebase_core/firebase_core.dart';

import '../../../core/app_spacing.dart';
import '../../../core/widgets/inventory_quantity_field.dart';
import '../../../data/inventory_repository.dart';
import '../../../models/drying_run.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/inventory_item.dart';
import '../../../models/stock_count.dart';
import '../today_tasks.dart';
import 'inventory_components.dart';

Set<String> countedItemsForMonth(List<StockCount> counts, DateTime month) => {
  for (final count in counts)
    if (manilaTime(count.countedAt.toDate()).year == month.year &&
        manilaTime(count.countedAt.toDate()).month == month.month)
      count.itemId,
};

class MonthlyCountScreen extends StatelessWidget {
  const MonthlyCountScreen({
    super.key,
    required this.repository,
    required this.onCountItem,
  });

  final InventoryRepository repository;
  final ValueChanged<InventoryItem> onCountItem;

  @override
  Widget build(BuildContext context) {
    final month = manilaTime(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Monthly physical count')),
      body: StreamBuilder<List<InventoryItem>>(
        stream: repository.watchCatalog(),
        builder: (context, catalog) {
          if (catalog.hasError) {
            return Center(
              child: Text('Could not load stock: ${catalog.error}'),
            );
          }
          if (!catalog.hasData) {
            return const InventoryLoading();
          }
          final items = catalog.data!;
          return StreamBuilder<List<StockCount>>(
            stream: repository.watchMonthlyCounts(month),
            builder: (context, history) {
              if (history.hasError) {
                return Center(
                  child: Text('Could not load counts: ${history.error}'),
                );
              }
              if (!history.hasData) {
                return const InventoryLoading();
              }
              final counted = countedItemsForMonth(history.data!, month);
              final complete =
                  items.isNotEmpty &&
                  items.every((item) => counted.contains(item.id));
              return ListView(
                padding: AppSpacing.inset,
                children: [
                  Text(
                    '${month.year}-${month.month.toString().padLeft(2, '0')} · '
                    '${items.where((item) => counted.contains(item.id)).length} of ${items.length} items counted',
                  ),
                  if (complete) const Text('Month count complete'),
                  for (final item in items)
                    ListTile(
                      title: Text(item.name),
                      subtitle: Text(
                        counted.contains(item.id) ? 'Counted' : 'Count pending',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onCountItem(item),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

int? _grams(String raw) {
  final value = raw.trim();
  if (!RegExp(r'^\d+(?:\.\d)?$').hasMatch(value)) return null;
  final parts = value.split('.');
  return int.parse(parts[0]) * 1000 +
      (parts.length == 2 ? int.parse(parts[1]) * 100 : 0);
}

String _kg(int grams) => '${(grams / 1000).toStringAsFixed(1)} kg';

class CountHistoryScreen extends StatelessWidget {
  const CountHistoryScreen({
    super.key,
    required this.repository,
    required this.onNewCount,
    required this.onMonthlyCount,
  });
  final InventoryRepository repository;
  final VoidCallback onNewCount;
  final VoidCallback onMonthlyCount;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Stock counts'),
      actions: [
        TextButton(
          onPressed: onMonthlyCount,
          child: const Text('Monthly count'),
        ),
      ],
    ),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: onNewCount,
      icon: const Icon(Icons.add),
      label: const Text('Count stock'),
    ),
    body: StreamBuilder(
      stream: repository.watchStockCounts(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Could not load counts: ${snapshot.error}'),
          );
        }
        if (!snapshot.hasData) {
          return const InventoryLoading();
        }
        final counts = snapshot.data!;
        if (counts.isEmpty) {
          return Center(
            child: TextButton(
              onPressed: onNewCount,
              child: const Text('Count your first item'),
            ),
          );
        }
        return ListView.builder(
          padding: AppSpacing.inset,
          itemCount: counts.length,
          itemBuilder: (context, index) {
            final count = counts[index];
            return FutureBuilder<InventoryItem?>(
              future: repository.getInventoryItem(count.itemId),
              builder: (context, item) {
                final unit = item.data?.unit;
                String amount(int value) => unit == InventoryUnit.g
                    ? _kg(value)
                    : unit == InventoryUnit.pcs
                    ? '$value pcs'
                    : '$value';
                return Card(
                  child: ListTile(
                    title: Text(item.data?.name ?? count.itemId),
                    subtitle: Text(
                      count.countedAt.toDate().toLocal().toString().substring(
                        0,
                        16,
                      ),
                    ),
                    trailing: Text(
                      '${amount(count.countedQuantity)} (${count.difference >= 0 ? '+' : ''}${amount(count.difference)})',
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    ),
  );
}

class CompleteDryingScreen extends StatefulWidget {
  const CompleteDryingScreen({
    super.key,
    required this.repository,
    required this.userId,
    required this.run,
  });
  final InventoryRepository repository;
  final String userId;
  final DryingRun run;
  @override
  State<CompleteDryingScreen> createState() => _CompleteDryingScreenState();
}

class _CompleteDryingScreenState extends State<CompleteDryingScreen> {
  final output = TextEditingController();
  bool saving = false;
  @override
  void dispose() {
    output.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.run.sourceBatchId == null
            ? 'Finish older drying run'
            : 'Move to Fermented Beans Rack',
      ),
    ),
    body: StreamBuilder<List<InventoryItem>>(
      stream: widget.repository.watchCatalog(),
      builder: (context, stock) {
        if (stock.hasError) {
          return const Center(child: Text('Could not load stock. Try again.'));
        }
        if (!stock.hasData) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: SkeletonLoader(),
          );
        }
        final wetStage = widget.run.sourceBatchId != null;
        final options =
            stock.data!
                .where(
                  (item) =>
                      item.category == InventoryCategory.bean &&
                      item.variant ==
                          (wetStage
                              ? InventoryVariant.fermented
                              : InventoryVariant.dried) &&
                      item.unit == InventoryUnit.g,
                )
                .toList()
              ..sort((a, b) => a.name.compareTo(b.name));
        final destination = wetStage
            ? options
                  .where((item) => item.id == widget.run.fermentedItemId)
                  .firstOrNull
            : options.firstOrNull;
        final source = stock.data!
            .where((item) => item.id == widget.run.fermentedItemId)
            .firstOrNull;
        final grams = _grams(output.text);
        final due =
            widget.run.dueAt?.toDate() ??
            widget.run.startedAt.toDate().add(const Duration(days: 7));
        return ListView(
          padding: AppSpacing.inset,
          children: [
            Card(
              child: Padding(
                padding: AppSpacing.inset,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wetStage
                          ? 'From Sun Drying Rack ${widget.run.rackNumber ?? '—'}'
                          : 'Older drying run',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('${_kg(widget.run.inputWeightG)} after fermentation'),
                    if (wetStage)
                      StageTracker(
                        stage: BeanStage.drying,
                        startedAt: widget.run.startedAt.toDate(),
                        dueAt: due,
                        rainExtensionDays: widget.run.rainExtensionDays,
                      ),
                  ],
                ),
              ),
            ),
            AppSpacing.gap,
            Text(
              wetStage ? 'To Fermented Beans Rack' : 'To dried bean stock',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (destination != null)
              ChoiceCard(
                icon: Icons.shelves,
                title: destination.name,
                subtitle: 'Set automatically',
                selected: true,
                onTap: () {},
              ),
            if (destination == null)
              const Text(
                'The rack stock item is missing. Ask an administrator to add it.',
              ),
            InventoryQuantityField(
              controller: output,
              label: 'Weight after drying',
              unit: 'kg',
              onChanged: (_) => setState(() {}),
            ),
            if (grams != null)
              Text(
                '${_kg(widget.run.inputWeightG)} → ${_kg(grams)} · lost ${_kg(widget.run.inputWeightG - grams)}',
              ),
            AppSpacing.gap,
            FilledButton(
              onPressed: saving || destination == null
                  ? null
                  : () async {
                      if (grams == null ||
                          grams <= 0 ||
                          grams > widget.run.inputWeightG) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Enter a weight up to the weight after fermentation.',
                            ),
                          ),
                        );
                        return;
                      }
                      setState(() => saving = true);
                      try {
                        if (wetStage) {
                          await widget.repository
                              .moveDryingToRack(
                                run: widget.run,
                                destination: destination,
                                afterDryingG: grams,
                                userId: widget.userId,
                              )
                              .timeout(const Duration(seconds: 20));
                        } else {
                          if (source == null) {
                            throw StateError(
                              'The source stock item is missing.',
                            );
                          }
                          await widget.repository
                              .completeDryingRun(
                                run: widget.run,
                                fermented: source,
                                dried: destination,
                                outputG: grams,
                                userId: widget.userId,
                              )
                              .timeout(const Duration(seconds: 20));
                        }
                        if (context.mounted) {
                          inventorySuccessHaptic();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Beans moved to the rack.'),
                            ),
                          );
                          Navigator.pop(context);
                        }
                      } catch (error, stack) {
                        debugPrint(
                          'Inventory drying move failed: ${error is FirebaseException ? error.code : error.runtimeType}: $error\n$stack',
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
              child: Text(
                wetStage
                    ? 'Move to Fermented Beans Rack'
                    : 'Finish older drying run',
              ),
            ),
          ],
        );
      },
    ),
  );
}
