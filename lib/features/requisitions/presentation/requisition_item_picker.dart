import 'package:material_ui/material_ui.dart';

import '../../../models/firestore_enums.dart';
import '../../../models/inventory_item.dart';
import '../requisition_values.dart';

List<InventoryItem> requisitionCatalogItems(Iterable<InventoryItem> items) {
  final all = items
      .where((item) => item.category != InventoryCategory.tablea)
      .toList();
  final operationalDry = all
      .where((item) => item.isDriedBeans && !item.isDemo)
      .firstOrNull;
  return all
      .where(
        (item) =>
            !item.isDriedBeans ||
            item.id ==
                (operationalDry?.id ??
                    all
                        .where((candidate) => candidate.isDriedBeans)
                        .firstOrNull
                        ?.id),
      )
      .toList();
}

Future<String?> chooseRequisitionItem(
  BuildContext context,
  Iterable<InventoryItem> items, {
  required Set<String?> used,
}) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheetContext) => Padding(
    padding: EdgeInsets.only(
      bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
    ),
    child: _ItemPicker(
      items: requisitionCatalogItems(items)
          .where((item) => !used.contains(item.id))
          .toList(),
      wetAvailable: !used.contains(wetBeansItemId),
    ),
  ),
);

class _ItemPicker extends StatefulWidget {
  const _ItemPicker({required this.items, required this.wetAvailable});
  final List<InventoryItem> items;
  final bool wetAvailable;

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String search = '';

  @override
  Widget build(BuildContext context) {
    final query = search.trim().toLowerCase();
    final groups = <(String, List<(String, String)>)>[
      (
        'Cacao beans',
        [
          if (widget.wetAvailable) (wetBeansItemId, wetBeansName),
          for (final item in widget.items)
            if (item.isDriedBeans) (item.id, item.name),
        ],
      ),
      (
        'Packaging',
        [
          for (final item in widget.items)
            if (item.category == InventoryCategory.packaging &&
                item.variant != InventoryVariant.sticker)
              (item.id, item.name),
        ],
      ),
      (
        'Stickers',
        [
          for (final item in widget.items)
            if (item.variant == InventoryVariant.sticker) (item.id, item.name),
        ],
      ),
    ];
    return FractionallySizedBox(
      heightFactor: .82,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (MediaQuery.viewInsetsOf(context).bottom == 0) ...[
              Text(
                'Choose inventory item',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search items',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (value) => setState(() => search = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final (heading, entries) in groups)
                    if (entries.any(
                      (entry) => entry.$2.toLowerCase().contains(query),
                    )) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
                        child: Text(
                          heading,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      for (final (id, label) in entries)
                        if (label.toLowerCase().contains(query))
                          ListTile(
                            title: Text(
                              label,
                              style: Theme.of(context).textTheme.bodySmall,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () => Navigator.pop(context, id),
                          ),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
