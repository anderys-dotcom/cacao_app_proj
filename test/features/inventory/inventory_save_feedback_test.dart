import 'dart:async';

import 'package:cacao_app_prototype/features/inventory/presentation/inventory_screen.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'failed save stops loading, shows plain feedback, and keeps input',
    (tester) async {
      final pending = Completer<String>();
      const item = InventoryItem(
        id: 'pouches',
        name: 'Packaging 120 g',
        category: InventoryCategory.packaging,
        variant: InventoryVariant.pouch,
        unit: InventoryUnit.pcs,
        quantityOnHand: 50,
        reorderLevel: 10,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MovementScreen(
            item: item,
            type: StockMovementType.stockIn,
            saveMovement: (_, _, _, _) => pending.future,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), '12');
      await tester.enterText(find.byType(TextField).at(1), 'New delivery');
      await tester.tap(find.text('Save movement'));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      pending.completeError(
        FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text("Couldn't save. Check your connection and try again."),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNotNull,
      );
      expect(find.text('12'), findsOneWidget);
      expect(find.text('New delivery'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
