import 'package:cacao_app_prototype/core/app_providers.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/features/inventory/inventory_palette.dart';
import 'package:cacao_app_prototype/features/inventory/presentation/inventory_components.dart';
import 'package:cacao_app_prototype/features/inventory/presentation/inventory_screen.dart';
import 'package:cacao_app_prototype/models/app_alert.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/stock_movement.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Add item uses large choices and derives the unit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: AddItemScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField), findsNothing);
    await tester.ensureVisible(find.text('Packaging and stickers'));
    await tester.tap(find.text('Packaging and stickers'));
    await tester.pumpAndSettle();
    expect(find.text('Counted in pieces'), findsOneWidget);
    await tester.ensureVisible(find.text('Sticker'));
    await tester.tap(find.text('Sticker'));
    await tester.pumpAndSettle();
    expect(find.text('Sticker for'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Alerts and History fit dark 360dp and reduced motion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(null)),
          visibleAlertsProvider.overrideWith(
            (_) => AsyncData([
              AppAlert(
                id: 'drying-alert',
                userId: 'officer',
                type: AlertType.fermentation,
                title: 'Drying is due',
                message: 'Move the beans to the rack.',
                targetType: 'dryingRun',
                targetId: 'drying-1',
                isRead: false,
                createdAt: Timestamp.fromDate(DateTime.utc(2026, 12, 11)),
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: const [InventoryPalette.dark],
          ),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: InventoryScreen(
              catalog: Stream.value(const []),
              batches: Stream.value(const []),
              drying: Stream.value(const []),
              runs: Stream.value(const []),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).duration,
      Duration.zero,
    );
    final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    tabs.animateTo(2);
    await tester.pumpAndSettle();
    expect(find.text('Drying is due'), findsOneWidget);
    expect(find.text('Move to Fermented Beans Rack'), findsOneWidget);
    tabs.animateTo(3);
    await tester.pumpAndSettle();
    expect(find.text('No stock history yet.'), findsOneWidget);
    expect(find.byType(EmptyState), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('History shows a tagged FT run and movement icon', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const item = InventoryItem(
      id: 'beans',
      name: 'Fermented beans',
      category: InventoryCategory.bean,
      variant: InventoryVariant.fermented,
      unit: InventoryUnit.g,
      quantityOnHand: 5000,
      reorderLevel: 3000,
    );
    const code = 'FT-2026-12-11-01';
    final movement = StockMovement(
      id: '${code}_beans',
      itemId: 'beans',
      itemName: 'Fermented beans',
      userId: 'officer',
      type: StockMovementType.stockOut,
      quantity: 3000,
      reason: 'Production run $code',
      productionRunId: code,
      createdAt: Timestamp.fromDate(DateTime.utc(2026, 12, 11)),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(null)),
          visibleAlertsProvider.overrideWith((_) => const AsyncData([])),
        ],
        child: MaterialApp(
          home: InventoryScreen(
            catalog: Stream.value(const [item]),
            batches: Stream.value(const []),
            drying: Stream.value(const []),
            runs: Stream.value(const []),
            movements: Stream.value([movement]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    tester.widget<TabBar>(find.byType(TabBar)).controller!.animateTo(3);
    await tester.pumpAndSettle();
    expect(find.byType(BatchTag), findsOneWidget);
    expect(find.text(code), findsOneWidget);
    await tester.tap(find.text('Production run'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.precision_manufacturing_outlined), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
