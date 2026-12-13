import 'package:cacao_app_prototype/features/inventory/presentation/production_run_screens.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/production_run.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'finish preview explains weight and packaging limits on a phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final run = ProductionRun(
        id: 'FT-2026-12-11-01',
        userId: 'staff',
        createdAt: Timestamp.now(),
        driedBeanItemId: 'ft',
        driedBeanWeightG: 200,
        pouchItemId: '',
        pouchCount: 0,
        stickerItemId: '',
        stickerCount: 0,
        tableaItemId: '',
        tableaCount: 0,
        movementIds: const [],
        status: 'in_progress',
        beanVariant: 'fermented',
        batchCode: 'FT-2026-12-11-01',
      );
      const items = [
        InventoryItem(
          id: 'tablea120',
          name: 'FT 120 g',
          category: InventoryCategory.tablea,
          variant: InventoryVariant.fermentedTablea,
          sizeG: 120,
          unit: InventoryUnit.pcs,
          quantityOnHand: 0,
          reorderLevel: 1,
        ),
        InventoryItem(
          id: 'pouch120',
          name: 'Packaging 120 g',
          category: InventoryCategory.packaging,
          variant: InventoryVariant.pouch,
          sizeG: 120,
          unit: InventoryUnit.pcs,
          quantityOnHand: 1,
          reorderLevel: 2,
        ),
        InventoryItem(
          id: 'sticker120',
          name: 'Sticker 120 g',
          category: InventoryCategory.packaging,
          variant: InventoryVariant.sticker,
          productVariant: InventoryVariant.fermentedTablea,
          sizeG: 120,
          unit: InventoryUnit.pcs,
          quantityOnHand: 5,
          reorderLevel: 2,
        ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProductionFinishPreview(
                run: run,
                items: items,
                count120: 2,
                count75: 0,
                onChanged: (_, _) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Expected 0.24 kg of 0.20 kg'),
        findsOneWidget,
      );
      expect(find.textContaining('Finished packs weigh more'), findsOneWidget);
      expect(find.textContaining('Not enough packaging'), findsOneWidget);
      expect(find.textContaining('2 pcs will be used'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
}
