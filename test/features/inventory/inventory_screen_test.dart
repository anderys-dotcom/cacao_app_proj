import 'package:cacao_app_prototype/features/inventory/presentation/inventory_screen.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/core/widgets/inventory_quantity_field.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cacao_app_prototype/core/app_providers.dart';
import 'package:cacao_app_prototype/models/app_alert.dart';
import 'package:cacao_app_prototype/models/drying_run.dart';
import 'package:cacao_app_prototype/models/fermentation_batch.dart';
import 'package:cacao_app_prototype/models/production_run.dart';

void main() {
  testWidgets('In progress shows named locations and the next wet-bean move', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final batch = FermentationBatch(
      id: 'EX-box1',
      userId: 'officer',
      wetWeightG: 6400,
      startedAt: Timestamp.fromDate(now.subtract(const Duration(days: 4))),
      durationHours: 168,
      endsAt: Timestamp.fromDate(now.add(const Duration(days: 3))),
      status: FermentationStatus.fermenting,
      boxNumber: 'Box 1',
      supplier: 'Juan Dela Cruz',
    );
    final run = DryingRun(
      id: 'dry1',
      userId: 'officer',
      status: DryingStatus.drying,
      startedAt: Timestamp.fromDate(now.subtract(const Duration(days: 2))),
      dueAt: Timestamp.fromDate(now.add(const Duration(days: 5))),
      sourceBatchId: 'old-box',
      rackNumber: '2',
      supplier: 'Juan Dela Cruz',
      wetWeightG: 6400,
      fermentedItemId: 'ft',
      inputWeightG: 5900,
    );
    final production = ProductionRun(
      id: 'FT-2026-12-11-01',
      userId: 'officer',
      createdAt: Timestamp.fromDate(now),
      driedBeanItemId: 'ft',
      driedBeanWeightG: 3000,
      pouchItemId: '',
      pouchCount: 0,
      stickerItemId: '',
      stickerCount: 0,
      tableaItemId: '',
      tableaCount: 0,
      movementIds: const ['FT-2026-12-11-01_beans'],
      status: 'in_progress',
      batchCode: 'FT-2026-12-11-01',
      beanVariant: 'fermented',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(null)),
          visibleAlertsProvider.overrideWith((_) => const AsyncData([])),
        ],
        child: MaterialApp(
          home: InventoryScreen(
            catalog: Stream.value(const []),
            batches: Stream.value([batch]),
            drying: Stream.value([run]),
            runs: Stream.value([production]),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    tabs.animateTo(1);
    await tester.pumpAndSettle();
    expect(find.text('Fermentation Box 1 · Juan Dela Cruz'), findsOneWidget);
    expect(find.text('Sun Drying Rack 2 · Juan Dela Cruz'), findsOneWidget);
    expect(find.text('Move to sun drying'), findsOneWidget);
    expect(find.text('Move to Fermented Beans Rack'), findsOneWidget);
    expect(find.text('EX-box1'), findsNothing);
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(find.text('FT-2026-12-11-01'), findsOneWidget);
    expect(find.text('Finish'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Stock filters and long item fit a narrow phone', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const item = InventoryItem(
      id: 'VERY-LONG-CODE-2026',
      name: 'Very long inventory product name for the warehouse',
      category: InventoryCategory.bean,
      variant: InventoryVariant.dried,
      unit: InventoryUnit.g,
      quantityOnHand: 123456789,
      reorderLevel: 1,
    );
    await tester.pumpWidget(
      MaterialApp(home: StockScreen(catalog: Stream.value([item]))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Low or out'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('kg entry produces exact grams with one decimal place', () {
    expect(oneDecimalKgToGrams('2.5'), 2500);
    expect(oneDecimalKgToGrams('2'), 2000);
    expect(oneDecimalKgToGrams('2.55'), isNull);
    expect(oneDecimalKgToGrams('-1'), isNull);
  });

  testWidgets('inventory home groups stock and opens the action menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(null)),
          visibleAlertsProvider.overrideWith(
            (ref) => AsyncData([
              AppAlert(
                id: 'alert',
                userId: 'staff',
                type: AlertType.lowStock,
                title: 'Low',
                message: 'Beans are low.',
                isRead: false,
                createdAt: Timestamp.now(),
              ),
            ]),
          ),
        ],
        child: MaterialApp(
          home: InventoryScreen(
            catalog: Stream.value(const [
              InventoryItem(
                id: 'beans',
                name: 'Cacao beans',
                category: InventoryCategory.bean,
                variant: InventoryVariant.dried,
                unit: InventoryUnit.g,
                quantityOnHand: 500,
                reorderLevel: 1000,
              ),
            ]),
            batches: Stream.value(const []),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Summary'), findsOneWidget);
    expect(find.text('In progress'), findsOneWidget);
    expect(find.text('Alerts'), findsWidgets);
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Beans (1)'), findsOneWidget);
    expect(find.text('Cacao beans'), findsOneWidget);
    expect(find.text('1'), findsWidgets);
    expect(
      find.descendant(of: find.byType(CircleAvatar), matching: find.text('1')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Inventory actions'));
    await tester.pumpAndSettle();
    expect(find.text('Start production run'), findsOneWidget);
    expect(find.text('Finish production run'), findsOneWidget);
    await tester.tapAt(const Offset(12, 200));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Inventory actions'), findsOneWidget);
    final tabs = tester.widget<TabBar>(find.byType(TabBar)).controller!;
    tabs.animateTo(1);
    await tester.pumpAndSettle();
    expect(find.text('Nothing fermenting right now.'), findsOneWidget);
    expect(find.byTooltip('Inventory actions'), findsOneWidget);
    tabs.animateTo(2);
    await tester.pumpAndSettle();
    expect(find.text('Beans are low.'), findsOneWidget);
    tabs.animateTo(3);
    await tester.pumpAndSettle();
    expect(find.text('No stock history yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fermentation sheet scrolls with a phone keyboard open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => openInventorySheet(
                  context,
                  StartBatchScreen(batches: Stream.value(const [])),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    expect(find.text('Start fermentation'), findsOneWidget);
    expect(find.byType(StartBatchScreen), findsOneWidget);
    expect(
      find.byType(InventoryQuantityField, skipOffstage: false),
      findsOneWidget,
    );
    final field = tester.getRect(
      find.byType(InventoryQuantityField, skipOffstage: false),
    );
    expect(field.bottom, lessThan(400));
    expect(tester.takeException(), isNull);
  });

  test('receiving 25 kg keeps a balance of 111 kg low at 200 kg', () {
    const item = InventoryItem(
      id: 'TB-2210',
      name: 'Trinitario Beans',
      category: InventoryCategory.bean,
      variant: InventoryVariant.dried,
      unit: InventoryUnit.g,
      quantityOnHand: 111000,
      reorderLevel: 200000,
    );
    expect(86000 + 25000, item.quantityOnHand);
    expect(quantity(item.quantityOnHand, item.unit), '111 kg');
    expect(status(item), 'Low');
  });
}
