import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/core/theme/app_theme.dart';
import 'package:cacao_app_prototype/core/widgets/app_feedback.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_form_screen.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_list_screen.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_item_picker.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_values.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/inventory_item.dart';
import 'package:cacao_app_prototype/models/requisition.dart';

final officer = AppUser(
  uid: 'u',
  name: 'Buyer',
  username: 'buyer',
  email: 'buyer@example.test',
  role: UserRole.procurementOfficer,
  createdAt: Timestamp.now(),
);
InventoryItem stock(String id, int onHand) => InventoryItem(
  id: id,
  name: 'Stock $id',
  category: InventoryCategory.packaging,
  variant: InventoryVariant.sticker,
  unit: InventoryUnit.pcs,
  quantityOnHand: onHand,
  reorderLevel: 10,
);

void main() {
  testWidgets(
    'searchable item sheet fits a small phone with large text and keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const sticker = InventoryItem(
        id: 'sticker-75',
        name: 'Fermented Tablea sticker 75 g',
        category: InventoryCategory.packaging,
        variant: InventoryVariant.sticker,
        unit: InventoryUnit.pcs,
        quantityOnHand: 0,
        reorderLevel: 0,
      );
      String? chosen;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async => chosen = await chooseRequisitionItem(
                  context,
                  [sticker],
                  used: {},
                ),
                child: const Text('Choose item'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Choose item'));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, 'Search items');
      await tester.enterText(search, 'fermented');
      await tester.showKeyboard(search);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(find.text('Stickers'), findsOneWidget);
      expect(find.text('Fermented Tablea sticker 75 g'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('Fermented Tablea sticker 75 g'));
      await tester.tap(find.text('Fermented Tablea sticker 75 g'));
      await tester.pumpAndSettle();
      expect(chosen, 'sticker-75');
    },
  );

  test(
    'catalog keeps operational dried beans and excludes finished Tablea',
    () {
      const items = [
        InventoryItem(
          id: 'dry-demo',
          name: 'Dried cacao beans',
          category: InventoryCategory.bean,
          variant: InventoryVariant.dried,
          unit: InventoryUnit.g,
          quantityOnHand: 42000,
          reorderLevel: 0,
          isDemo: true,
        ),
        InventoryItem(
          id: 'dry-operational',
          name: 'Dried cacao beans',
          category: InventoryCategory.bean,
          variant: InventoryVariant.dried,
          unit: InventoryUnit.g,
          quantityOnHand: 0,
          reorderLevel: 0,
        ),
        InventoryItem(
          id: 'finished',
          name: 'Fermented Tablea 75 g',
          category: InventoryCategory.tablea,
          variant: InventoryVariant.fermentedTablea,
          unit: InventoryUnit.pcs,
          quantityOnHand: 0,
          reorderLevel: 0,
        ),
        InventoryItem(
          id: 'sticker',
          name: 'Fermented Tablea sticker 75 g',
          category: InventoryCategory.packaging,
          variant: InventoryVariant.sticker,
          unit: InventoryUnit.pcs,
          quantityOnHand: 0,
          reorderLevel: 0,
        ),
      ];
      expect(requisitionCatalogItems(items).map((item) => item.id), [
        'dry-operational',
        'sticker',
      ]);
    },
  );

  testWidgets('finished Tablea from an alert is not preselected for purchase', (
    tester,
  ) async {
    const finished = InventoryItem(
      id: 'finished',
      name: 'Fermented Tablea 75 g',
      category: InventoryCategory.tablea,
      variant: InventoryVariant.fermentedTablea,
      unit: InventoryUnit.pcs,
      quantityOnHand: 0,
      reorderLevel: 0,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(officer)),
          catalogProvider.overrideWith(
            (_) async => (items: [finished], cached: false),
          ),
        ],
        child: const MaterialApp(
          home: RequisitionFormScreen(initialItemId: 'finished'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Fermented Tablea 75 g'), findsNothing);
    expect(find.text('Inventory item *'), findsOneWidget);
  });

  testWidgets('missing required fields show inline errors', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(officer)),
          catalogProvider.overrideWith(
            (_) async => (items: <InventoryItem>[], cached: false),
          ),
        ],
        child: const MaterialApp(home: RequisitionFormScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save draft'));
    await tester.pumpAndSettle();
    expect(find.text('Select a trigger type.'), findsOneWidget);
    expect(find.text('Select an inventory item.'), findsOneWidget);
    expect(find.text('Enter a positive whole quantity.'), findsOneWidget);
    expect(
      find.text('Enter a peso amount with up to two decimals.'),
      findsOneWidget,
    );
  });
  test('peso parsing is exact down to a centavo', () {
    expect(parseCentavos(' 0.01 '), 1);
    expect(parseCentavos('12.3'), 1230);
    expect(parseCentavos('2500000'), 250000000);
    for (final invalid in ['', '1.001', '-1', '3e3', '0xA', 'NaN']) {
      expect(parseCentavos(invalid), isNull);
    }
    expect(pesos(123), '₱1.23');
  });

  testWidgets('wet bean request shows kilograms and calculates its cost', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(officer)),
          catalogProvider.overrideWith(
            (_) async => (items: <InventoryItem>[], cached: false),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RequisitionFormScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Inventory item *'));
    await tester.tap(find.text('Inventory item *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wet cacao beans').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Wet beans needed (kg) *'),
      '12.5',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Estimated price per kg *'),
      '120',
    );
    await tester.pumpAndSettle();
    expect(find.text('Estimated cost: ₱1,500.00'), findsOneWidget);
    expect(find.text('₱1,500.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dried stock stays a separate kilogram purchase option', (
    tester,
  ) async {
    const dried = InventoryItem(
      id: 'dried',
      name: 'Dried cacao beans',
      category: InventoryCategory.bean,
      variant: InventoryVariant.dried,
      unit: InventoryUnit.g,
      quantityOnHand: 2000,
      reorderLevel: 1000,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(officer)),
          catalogProvider.overrideWith(
            (_) async => (items: [dried], cached: false),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RequisitionFormScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Inventory item *'));
    await tester.tap(find.text('Inventory item *'));
    await tester.pumpAndSettle();
    expect(find.text('Wet cacao beans'), findsOneWidget);
    await tester.tap(find.text('Dried cacao beans'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Quantity (kg) *'),
      '2.5',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Estimated price per kg *'),
      '120',
    );
    await tester.pumpAndSettle();
    expect(find.text('₱300.00'), findsOneWidget);
    expect(find.text('Wet cacao beans'), findsNothing);
  });

  testWidgets('low-stock alert opens a draft with the affected item selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(officer)),
          catalogProvider.overrideWith(
            (_) async => (items: [stock('equal', 10)], cached: false),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RequisitionFormScreen(initialItemId: 'equal'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Low stock alert'), findsOneWidget);
    expect(find.text('Stock equal'), findsOneWidget);
  });

  testWidgets(
    'prefill includes equality once and keeps quantity and price editable with keyboard open',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            staffProvider.overrideWith((_) => Stream.value(officer)),
            catalogProvider.overrideWith(
              (_) async => (
                items: [stock('equal', 10), stock('high', 11)],
                cached: true,
              ),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            scaffoldMessengerKey: appMessenger,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: const RequisitionFormScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reason for request *'));
      await tester.tap(find.text('Reason for request *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Low stock alert').last);
      await tester.pumpAndSettle();
      final prefill = find.text('Prefill low-stock items');
      await tester.ensureVisible(prefill);
      await tester.tap(prefill);
      await tester.pumpAndSettle();
      await tester.tap(prefill);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove item'), findsOneWidget);
      expect(find.text('Stock equal'), findsOneWidget);
      expect(find.text('Showing cached inventory.'), findsOneWidget);
      final quantity = find.widgetWithText(TextFormField, 'Quantity (pcs) *');
      await tester.ensureVisible(quantity);
      await tester.tap(quantity);
      await tester.showKeyboard(quantity);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      final save = find.text('Save draft');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Enter a positive whole quantity.'), findsOneWidget);
      expect(
        find.text('Enter a peso amount with up to two decimals.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('status filtering switches requisition streams', (tester) async {
    final filters = <RequisitionStatus?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(officer)),
          deviceReadyProvider.overrideWith((_) async => 'ABCD2345'),
          listProvider.overrideWith((_, status) {
            filters.add(status);
            final h = Requisition(
              id: 'id',
              requisitionNo: 'REQ-example',
              triggerType: RequisitionTriggerType.urgentRequest,
              preparedBy: 'u',
              preparedByName: 'Buyer',
              status: status ?? RequisitionStatus.draft,
              notes: '',
              createdAt: Timestamp.now(),
            );
            return Stream.value([(requisition: h, pending: status == null)]);
          }),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RequisitionListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Submitted 1'));
    await tester.tap(find.text('Submitted 1'));
    await tester.pumpAndSettle();
    expect(filters, contains(RequisitionStatus.submitted));
  });
}
