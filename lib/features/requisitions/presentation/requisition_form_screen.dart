import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/procurement_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/app_form_fields.dart';
import '../../../data/requisitions_repository.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/inventory_item.dart';
import '../../../models/requisition_item.dart';
import '../requisition_providers.dart';
import '../requisition_values.dart';
import 'requisition_item_picker.dart';

class _FormLine {
  _FormLine({this.original, this.selected})
    : quantity = TextEditingController(
        text: original?.quantityRequested.toString(),
      ),
      price = TextEditingController(
        text: original == null
            ? null
            : decimalPesos(original.estimatedUnitPrice),
      );
  final RequisitionItem? original;
  String? selected;
  bool hydrated = false;
  final TextEditingController quantity, price;
  void dispose() {
    quantity.dispose();
    price.dispose();
  }
}

class RequisitionFormScreen extends ConsumerStatefulWidget {
  const RequisitionFormScreen({
    super.key,
    this.original,
    this.initialItemId,
    this.initialTrigger,
    this.triggerSourceId,
  });
  final SavedRequisition? original;
  final String? initialItemId;
  final RequisitionTriggerType? initialTrigger;
  final String? triggerSourceId;
  @override
  ConsumerState<RequisitionFormScreen> createState() => _FormState();
}

class _FormState extends ConsumerState<RequisitionFormScreen> {
  final form = GlobalKey<FormState>();
  late final notes = TextEditingController(text: widget.original?.header.notes);
  late RequisitionTriggerType? trigger =
      widget.original?.header.triggerType ??
      widget.initialTrigger ??
      (widget.initialItemId == null
          ? null
          : RequisitionTriggerType.lowStockAlert);
  late final lines = [
    for (final line in widget.original?.lines ?? <RequisitionItem>[])
      _FormLine(original: line, selected: line.itemId),
    if (widget.original == null) _FormLine(selected: widget.initialItemId),
  ];
  bool busy = false;

  @override
  void dispose() {
    notes.dispose();
    for (final line in lines) {
      line.dispose();
    }
    super.dispose();
  }

  void prefill(List<InventoryItem> matches) {
    matches = requisitionCatalogItems(matches);
    setState(() {
      for (final item in matches) {
        final id = item.category == InventoryCategory.bean && !item.isDriedBeans
            ? wetBeansItemId
            : item.id;
        if (lines.any(
          (line) =>
              line.selected == id ||
              (id == wetBeansItemId &&
                  catalogBeanSelection(line.selected, matches)),
        )) {
          continue;
        }
        final blank = lines
            .where(
              (l) =>
                  l.selected == null &&
                  l.quantity.text.isEmpty &&
                  l.price.text.isEmpty,
            )
            .firstOrNull;
        if (blank == null) {
          lines.add(_FormLine(selected: id));
        } else {
          blank.selected = id;
        }
      }
    });
  }

  bool catalogBeanSelection(String? id, List<InventoryItem> matches) =>
      matches.any(
        (item) =>
            item.id == id &&
            item.category == InventoryCategory.bean &&
            !item.isDriedBeans,
      );

  Future<void> save(Map<String, InventoryItem> catalog) async {
    if (busy || form.currentState?.validate() != true) return;
    if (lines.isEmpty) {
      appMessage('Add at least one item.');
      return;
    }
    setState(() => busy = true);
    try {
      final actor = ref.read(staffProvider).requireValue!;
      final repo = ref.read(requisitionsProvider);
      final original = widget.original;
      final items = [
        for (final line in lines)
          RequisitionItem(
            id: line.original?.id ?? repo.newLineId(),
            itemId: isWetSelection(line.selected, catalog[line.selected])
                ? wetBeansItemId
                : line.selected!,
            itemName: isWetSelection(line.selected, catalog[line.selected])
                ? wetBeansName
                : catalog[line.selected]!.name,
            quantityRequested:
                line.selected == wetBeansItemId ||
                    catalog[line.selected]?.unit == InventoryUnit.g
                ? parseKgToGrams(line.quantity.text)!
                : int.parse(line.quantity.text.trim()),
            estimatedUnitPrice: parseCentavos(line.price.text)!,
            pricingUnit:
                line.selected == wetBeansItemId ||
                    catalog[line.selected]?.unit == InventoryUnit.g
                ? 'kg'
                : 'pcs',
            kind: isWetSelection(line.selected, catalog[line.selected])
                ? 'wetBeans'
                : catalog[line.selected]?.isDriedBeans == true
                ? 'dryBeans'
                : null,
          ),
      ];
      final number =
          original?.header.requisitionNo ??
          await ref.read(numbersProvider).next();
      if (!mounted) return;
      final commit = original == null
          ? repo.createDraft(
              number: number,
              actor: actor,
              trigger: trigger!,
              notes: notes.text.trim(),
              lines: items,
              triggerSourceId: widget.triggerSourceId,
            )
          : repo.editDraft(original, actor, trigger!, notes.text.trim(), items);
      final messenger = ScaffoldMessenger.of(context);
      unawaited(
        commit.catchError((Object _) {
          if (messenger.mounted) {
            messenger.showSnackBar(
              SnackBar(
                content: Text(
                  'Could not sync $number. Reopen the requisition before retrying.',
                ),
              ),
            );
          }
        }),
      );
      Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        appMessage('Could not save the draft. Try again.', context: context);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  bool isWetSelection(String? id, InventoryItem? item) =>
      id == wetBeansItemId ||
      (item?.category == InventoryCategory.bean && !item!.isDriedBeans);

  Widget lineCard(_FormLine line, Map<String, InventoryItem> catalog) {
    final item = catalog[line.selected];
    final wet = isWetSelection(line.selected, item);
    final weight = wet || item?.unit == InventoryUnit.g;
    if (!line.hydrated && line.original != null && weight) {
      line.quantity.text = formatKg(line.original!.quantityRequested);
      line.price.text = decimalPesos(
        line.original!.pricingUnit == 'kg'
            ? line.original!.estimatedUnitPrice
            : line.original!.estimatedUnitPrice * 1000,
      );
      line.hydrated = true;
    }
    final used = lines
        .where((other) => other != line)
        .map((other) => other.selected)
        .toSet();
    return Card(
      key: ObjectKey(line),
      child: Padding(
        padding: AppSpacing.inset,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              'Item ${lines.indexOf(line) + 1}',
              action: IconButton(
                tooltip: 'Remove item',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  lines.remove(line);
                  line.dispose();
                }),
              ),
            ),
            AppSpacing.smallGap,
            FormField<String>(
              initialValue: line.selected,
              validator: (_) =>
                  line.selected == null ? 'Select an inventory item.' : null,
              builder: (field) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.search),
                    label: Text(
                      line.selected == null
                          ? 'Inventory item *'
                          : line.selected == wetBeansItemId
                          ? wetBeansName
                          : item?.name ??
                                line.original?.itemName ??
                                'Inventory item',
                    ),
                    onPressed: () async {
                      final selected = await chooseRequisitionItem(
                        context,
                        catalog.values,
                        used: used,
                      );
                      if (selected == null || !mounted) return;
                      setState(() {
                        line.selected = selected;
                        line.quantity.clear();
                        line.price.clear();
                      });
                      field.didChange(selected);
                    },
                  ),
                  if (field.errorText != null)
                    Text(
                      field.errorText!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
            AppSpacing.smallGap,
            AppFormField(
              label: wet
                  ? 'Wet beans needed (kg)'
                  : weight
                  ? 'Quantity (kg)'
                  : 'Quantity (pcs)',
              readOnly: line.selected == null,
              requiredField: true,
              controller: line.quantity,
              keyboardType: TextInputType.numberWithOptions(decimal: weight),
              onChanged: (_) => setState(() {}),
              validator: (value) {
                final text = value?.trim() ?? '';
                return weight
                    ? (parseKgToGrams(text) ?? 0) <= 0
                          ? 'Enter a positive weight in kg (up to 3 decimals).'
                          : null
                    : !RegExp(r'^\d+$').hasMatch(text) ||
                          (int.tryParse(text) ?? 0) <= 0
                    ? 'Enter a positive whole quantity.'
                    : null;
              },
            ),
            AppSpacing.smallGap,
            AppFormField(
              label: weight
                  ? 'Estimated price per kg'
                  : 'Estimated price per pcs',
              readOnly: line.selected == null,
              requiredField: true,
              prefix: '₱ ',
              controller: line.price,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              validator: (value) => parseCentavos(value ?? '') == null
                  ? 'Enter a peso amount with up to two decimals.'
                  : null,
            ),
            if (line.selected != null &&
                (weight
                    ? (parseKgToGrams(line.quantity.text) ?? 0) > 0
                    : (int.tryParse(line.quantity.text) ?? 0) > 0) &&
                parseCentavos(line.price.text) != null)
              Text(
                'Estimated cost: ${amountPesos(pricedAmount(weight ? parseKgToGrams(line.quantity.text)! : int.parse(line.quantity.text), parseCentavos(line.price.text)!, weight ? 'kg' : 'pcs'))}',
              ),
            if (item == null &&
                line.selected != null &&
                line.selected != wetBeansItemId)
              const Text(
                'The inventory unit is unavailable. Reload inventory to change this quantity or price.',
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(staffProvider).value;
    if (actor?.role != UserRole.procurementOfficer) {
      return const Scaffold(
        body: AppAsyncState('A procurement officer is required.'),
      );
    }
    final inventory = ref.watch(catalogProvider);
    final loadedCatalog = inventory.value;
    final loadedById = loadedCatalog == null
        ? <String, InventoryItem>{}
        : {for (final item in loadedCatalog.items) item.id: item};
    final estimatedTotal = lines.fold(BigInt.zero, (sum, line) {
      final item = loadedById[line.selected];
      final weight =
          line.selected == wetBeansItemId || item?.unit == InventoryUnit.g;
      final quantity = weight
          ? parseKgToGrams(line.quantity.text)
          : int.tryParse(line.quantity.text);
      final price = parseCentavos(line.price.text);
      return quantity == null || quantity <= 0 || price == null
          ? sum
          : sum + pricedAmount(quantity, price, weight ? 'kg' : 'pcs');
    });
    return Scaffold(
      bottomNavigationBar: loadedCatalog == null
          ? null
          : StickyBottomBar(
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Estimated total',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        Text(
                          amountPesos(estimatedTotal),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: busy ? null : () => save(loadedById),
                      child: Text(busy ? 'Saving…' : 'Save draft'),
                    ),
                  ),
                ],
              ),
            ),
      appBar: AppBar(
        title: Text(
          widget.original == null ? 'Create requisition' : 'Edit draft',
        ),
      ),
      body: SafeArea(
        child: inventory.when(
          loading: () =>
              const AppAsyncState('Loading inventory…', loading: true),
          error: (_, _) => AppAsyncState(
            'Could not load inventory. Try again.',
            retry: () => ref.invalidate(catalogProvider),
          ),
          data: (catalog) {
            final byId = {for (final item in catalog.items) item.id: item};
            if (widget.original == null) {
              for (final line in lines) {
                if (byId[line.selected]?.category == InventoryCategory.tablea) {
                  line.selected = null;
                }
              }
            }
            final selected = lines.map((line) => line.selected).toSet();
            final lowStock = requisitionCatalogItems(byId.values)
                .where(
                  (item) =>
                      item.quantityOnHand <= item.reorderLevel &&
                      !selected.contains(item.id),
                )
                .toList();
            return AbsorbPointer(
              absorbing: busy,
              child: Form(
                key: form,
                child: SingleChildScrollView(
                  padding: AppSpacing.page,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Choose what is needed and enter the amount. Save the draft, then submit it for manager review.',
                      ),
                      AppSpacing.gap,
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const SectionHeader('Request details'),
                            AppSpacing.gap,
                            DropdownButtonFormField<RequisitionTriggerType>(
                              initialValue: trigger,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Reason for request *',
                              ),
                              items: [
                                for (final t in RequisitionTriggerType.values)
                                  DropdownMenuItem(
                                    value: t,
                                    child: Text(triggerLabel(t)),
                                  ),
                              ],
                              validator: (v) =>
                                  v == null ? 'Select a trigger type.' : null,
                              onChanged:
                                  widget.triggerSourceId != null ||
                                      widget.original?.header.triggerSourceId !=
                                          null
                                  ? null
                                  : (v) => setState(() => trigger = v),
                            ),
                            AppSpacing.gap,
                            AppFormField(
                              label: 'Notes',
                              controller: notes,
                              maxLines: 3,
                            ),
                          ],
                        ),
                      ),
                      AppSpacing.gap,
                      AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Items to purchase',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (catalog.cached)
                              const Text('Showing cached inventory.'),
                            if (trigger == RequisitionTriggerType.lowStockAlert)
                              TextButton(
                                onPressed: lowStock.isEmpty
                                    ? null
                                    : () => prefill(lowStock),
                                child: const Text('Prefill low-stock items'),
                              ),
                            for (final line in lines) ...[
                              AppSpacing.smallGap,
                              lineCard(line, byId),
                            ],
                            OutlinedButton.icon(
                              onPressed: () =>
                                  setState(() => lines.add(_FormLine())),
                              icon: const Icon(Icons.add),
                              label: const Text('Add item'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 120),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
