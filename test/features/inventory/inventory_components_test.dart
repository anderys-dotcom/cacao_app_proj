import 'package:cacao_app_prototype/core/theme/app_theme.dart';
import 'package:cacao_app_prototype/features/inventory/inventory_palette.dart';
import 'package:cacao_app_prototype/features/inventory/presentation/inventory_components.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('stock gauge labels the quantity, threshold and status', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme,
      home: const Scaffold(body: StockGauge(quantity: 2400, reorderPoint: 3000, unit: 'kg'))));
    await tester.pumpAndSettle();
    expect(find.text('2.40 kg'), findsOneWidget);
    expect(find.text('Low'), findsOneWidget);
    expect(find.text('Reorder point: 3.00 kg'), findsOneWidget);
    expect(InventoryPalette.of(tester.element(find.byType(StockGauge))).ft,
      InventoryPalette.light.ft);
  });

  testWidgets('stage tracker includes day and rain extension text', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme,
      home: Scaffold(body: StageTracker(stage: BeanStage.drying,
        startedAt: DateTime(2026, 12, 1), dueAt: DateTime(2026, 12, 8),
        now: DateTime(2026, 12, 4), rainExtensionDays: 2))));
    expect(find.text('Day 4 of 7'), findsOneWidget);
    expect(find.text('+2 days for rain'), findsOneWidget);
    expect(find.text('Sun drying'), findsOneWidget);
  });

  testWidgets('quantity stepper respects zero and maximum', (tester) async {
    var value = 0;
    await tester.pumpWidget(MaterialApp(theme: AppTheme.lightTheme,
      home: StatefulBuilder(builder: (context, setState) => Scaffold(
        body: QtyStepper(value: value, maximum: 1,
          onChanged: (next) => setState(() => value = next))))));
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.remove)).onPressed, isNull);
    await tester.tap(find.widgetWithIcon(IconButton, Icons.add));
    await tester.pump();
    expect(find.text('1 pcs'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add)).onPressed, isNull);
  });

  testWidgets('FT and TB tags remain distinct and dark palette resolves', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: ThemeData.dark(),
      home: const Scaffold(body: Column(children: [
        BatchTag(code: 'FT-2026-12-11-01'),
        BatchTag(code: 'TB-2026-12-11-01'),
      ]))));
    final palette = InventoryPalette.of(tester.element(find.byType(BatchTag).first));
    expect(palette.ft, isNot(palette.tb));
    expect(palette, InventoryPalette.dark);
    expect(find.text('FT-2026-12-11-01'), findsOneWidget);
    expect(find.text('TB-2026-12-11-01'), findsOneWidget);
  });
}
