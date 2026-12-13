import 'package:cacao_app_prototype/features/inventory/inventory_detail_data.dart';
import 'package:cacao_app_prototype/features/inventory/presentation/inventory_charts.dart';
import 'package:cacao_app_prototype/features/inventory/presentation/inventory_detail_screens.dart';
import 'package:cacao_app_prototype/models/production_run.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('stock trend and weight stages fit a 360dp phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final trend = StockTrend([
      for (var i = 0; i < 30; i++)
        StockDay(DateTime.utc(2026, 11, 12 + i), 3000 + i * 100),
    ], 1200);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              StockTrendChart(trend: trend, reorderPoint: 3500, unit: 'kg'),
              const WeightStagesChart(
                stages: [
                  WeightStage('Wet', 6400),
                  WeightStage('After fermentation', 5900),
                  WeightStage('After drying', 5200),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LineChart), findsOneWidget);
    expect(find.byType(BarChart), findsOneWidget);
    expect(find.text('Used this week: 1.20 kg'), findsOneWidget);
    expect(find.textContaining('After drying: 5.20 kg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('older run detail does not invent a finished weight', (
    tester,
  ) async {
    final run = ProductionRun(
      id: 'old-run',
      userId: 'officer',
      createdAt: Timestamp.fromDate(DateTime.utc(2025)),
      driedBeanItemId: 'beans',
      driedBeanWeightG: 3000,
      pouchItemId: 'pouch',
      pouchCount: 10,
      stickerItemId: 'sticker',
      stickerCount: 10,
      tableaItemId: 'tablea',
      tableaCount: 10,
      movementIds: const [],
    );
    await tester.pumpWidget(
      MaterialApp(home: ProductionRunDetailScreen(run: run)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('weight is unavailable'), findsOneWidget);
    expect(find.text('Finished packs: 0.00 kg'), findsNothing);
    expect(find.textContaining('10 packs recorded'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
