import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:printing/printing.dart';

import '../../../core/theme/app_colors.dart';
import '../../../data/forecasting_repository.dart';
import '../../../data/users_repository.dart';
import '../../../models/app_user.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/forecast.dart';
import '../../../models/harvest_record.dart';
import '../domain/harvest_forecast_calculator.dart';
import 'edit_planning_demand_dialog.dart';
import 'edit_prediction_dialog.dart';
import 'harvest_record_entry_screen.dart';
import 'harvest_palette.dart';
import 'harvest_outlook_pdf.dart';
import '../debug/harvest_history_tools.dart';

ForecastingRepository get _repository =>
    ForecastingRepository(FirebaseFirestore.instance);

bool get _showHistoryTools {
  if (!kDebugMode) return false;
  try {
    return FirebaseFirestore.instance.app.options.projectId ==
        'demo-cacao-harvest';
  } catch (_) {
    return false;
  }
}

Future<List<HarvestRecord>> _loadHarvestHistory() async => _repository
    .getHarvestHistory()
    .catchError((_) => _repository.getCachedHarvestHistory());

Future<Forecast?> _loadStoredForecast(String month) async =>
    _repository.getForecast(month);

Future<AppUser?> _loadStaffProfile() async {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return null;
  return UsersRepository(FirebaseFirestore.instance).getUser(uid);
}

Future<ForecastBaselineUpdate> _saveCalculated(String month, int grams) async =>
    _repository.saveCalculatedForecast(
      periodMonth: month,
      calculatedSupplyG: grams,
    );

Future<void> _saveManual(String month, int grams, String? note) async =>
    _repository.setManualForecastPrediction(
      periodMonth: month,
      predictedSupplyG: grams,
      adjustmentNote: note,
    );

Future<void> _savePlanningDemand(
  String month,
  int grams,
  SeasonType season,
) async {
  await _repository.setPlanningDemand(month, grams, season);
}

Widget _buildRecordEntry(BuildContext context) =>
    const HarvestRecordEntryScreen();

class ForecastScreen extends StatefulWidget {
  const ForecastScreen({
    super.key,
    this.loadHistory = _loadHarvestHistory,
    this.loadStoredForecast = _loadStoredForecast,
    this.loadStaffProfile = _loadStaffProfile,
    this.saveCalculated = _saveCalculated,
    this.saveManual = _saveManual,
    this.savePlanningDemand = _savePlanningDemand,
    this.now = DateTime.now,
    this.recordEntryBuilder = _buildRecordEntry,
  });

  final Future<List<HarvestRecord>> Function() loadHistory;
  final Future<Forecast?> Function(String month) loadStoredForecast;
  final Future<AppUser?> Function() loadStaffProfile;
  final Future<ForecastBaselineUpdate> Function(String month, int grams)
  saveCalculated;
  final Future<void> Function(String month, int grams, String? note) saveManual;
  final Future<void> Function(String month, int grams, SeasonType season)
  savePlanningDemand;
  final DateTime Function() now;
  final WidgetBuilder recordEntryBuilder;

  @override
  State<ForecastScreen> createState() => _ForecastScreenState();
}

typedef _Outlook = ({String referenceMonth, List<_OutlookMonth> months});

class _OutlookMonth {
  const _OutlookMonth(this.calculation, this.stored);

  final HarvestForecast calculation;
  final Forecast? stored;

  String get periodMonth => calculation.periodMonth;
  bool get isManual => stored?.source == ForecastSource.manual;
  int? get effectiveSupplyG =>
      isManual ? stored!.predictedSupplyG : calculation.calculatedSupplyG;
}

class _StoredForecastLoadFailure implements Exception {
  const _StoredForecastLoadFailure();
}

class _ForecastScreenState extends State<ForecastScreen> {
  late Future<_Outlook> _outlook;
  late Future<AppUser?> _profile;
  bool _savingForecast = false;
  bool _actionsOpen = false;

  @override
  void initState() {
    super.initState();
    _outlook = _calculateOutlook();
    _profile = _readProfile();
  }

  @override
  void didUpdateWidget(ForecastScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loadHistory != oldWidget.loadHistory ||
        widget.loadStoredForecast != oldWidget.loadStoredForecast ||
        widget.now != oldWidget.now) {
      _outlook = _calculateOutlook();
    }
    if (widget.loadStaffProfile != oldWidget.loadStaffProfile) {
      _profile = _readProfile();
    }
  }

  Future<AppUser?> _readProfile() async {
    try {
      return await widget.loadStaffProfile();
    } catch (_) {
      // A missing or unavailable profile cannot expose admin controls.
      return null;
    }
  }

  Future<_Outlook> _calculateOutlook() async {
    final date = widget.now();
    final referenceMonth =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}';
    final records = await widget.loadHistory();
    final calculations = calculateHarvestForecast(
      history: records.map(
        (record) => (periodMonth: record.periodMonth, weightG: record.weightG),
      ),
      referenceMonth: referenceMonth,
    );
    try {
      final stored = await Future.wait([
        for (final month in calculations)
          widget.loadStoredForecast(month.periodMonth),
      ]);
      return (
        referenceMonth: referenceMonth,
        months: [
          for (final (index, month) in calculations.indexed)
            _OutlookMonth(month, stored[index]),
        ],
      );
    } catch (_) {
      throw const _StoredForecastLoadFailure();
    }
  }

  Future<bool> _saveMonth(String month, int grams) async {
    try {
      return switch (await widget.saveCalculated(month, grams)) {
        ForecastBaselineUpdate.created ||
        ForecastBaselineUpdate.updated ||
        ForecastBaselineUpdate.unchanged => true,
        ForecastBaselineUpdate.missingBaseline ||
        ForecastBaselineUpdate.missingDocument => false,
      };
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveOutlook(List<_OutlookMonth> months) async {
    if (_savingForecast) return;
    final eligible = [
      for (final month in months)
        if (month.calculation.calculatedSupplyG case final grams?)
          (period: month.periodMonth, grams: grams),
    ];
    if (eligible.isEmpty) return;
    setState(() => _savingForecast = true);
    final results = await Future.wait([
      for (final month in eligible) _saveMonth(month.period, month.grams),
    ]);
    if (!mounted) return;
    setState(() => _savingForecast = false);

    final failed = [
      for (final (index, month) in eligible.indexed)
        if (!results[index]) _monthLabel(context, month.period),
    ];
    final saved = eligible.length - failed.length;
    final message = failed.isEmpty
        ? 'Forecast saved for $saved ${saved == 1 ? 'month' : 'months'}.'
        : saved == 0
        ? 'Could not save forecast for ${failed.join(', ')}.'
        : 'Saved $saved of ${eligible.length} forecast months. Could not save: ${failed.join(', ')}.';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
    // The outlook continues to show the calculated values if every write failed.
    if (saved > 0) _refresh();
  }

  Future<void> _editPrediction(_OutlookMonth month) async {
    final stored = month.stored!;
    final saved = await showEditPredictionDialog(
      context,
      month: _monthLabel(context, month.periodMonth),
      initialWeight: _kilogramValue(
        month.effectiveSupplyG ?? stored.predictedSupplyG,
      ),
      initialNote: stored.adjustmentNote,
      save: (grams, note) => widget.saveManual(month.periodMonth, grams, note),
    );
    if (saved != true || !mounted) return;
    _refresh();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Manual prediction saved.')));
  }

  Future<void> _editPlanningDemand(_OutlookMonth month) async {
    final stored = month.stored!;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => EditPlanningDemandDialog(
        month: _monthLabel(context, month.periodMonth),
        initialWeight: stored.expectedDemandG == null
            ? ''
            : _kilogramValue(stored.expectedDemandG!),
        initialSeason:
            stored.seasonType ??
            switch (month.calculation.season) {
              HarvestSeason.lean => SeasonType.lean,
              HarvestSeason.peak => SeasonType.peak,
              _ => SeasonType.normal,
            },
        save: (grams, season) =>
            widget.savePlanningDemand(month.periodMonth, grams, season),
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  void _refresh() {
    final nextOutlook = _calculateOutlook();
    setState(() {
      _outlook = nextOutlook;
    });
  }

  Future<void> _openRecord() async {
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: widget.recordEntryBuilder));
    if (saved == true && mounted) {
      _refresh();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Harvest record saved.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: _actionsOpen
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'harvest-record',
                        tooltip: 'Record harvest',
                        onPressed: () {
                          setState(() => _actionsOpen = false);
                          _openRecord();
                        },
                        child: const Icon(Icons.add),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton.small(
                        heroTag: 'harvest-save',
                        tooltip: 'Save forecast',
                        onPressed: () async {
                          setState(() => _actionsOpen = false);
                          final outlook = await _outlook;
                          if (mounted) await _saveOutlook(outlook.months);
                        },
                        child: const Icon(Icons.save_outlined),
                      ),
                      const SizedBox(height: 8),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
          FloatingActionButton(
            heroTag: 'harvest-actions',
            tooltip: 'Harvest actions',
            onPressed: () => setState(() => _actionsOpen = !_actionsOpen),
            child: AnimatedRotation(
              turns: _actionsOpen ? .125 : 0,
              duration: const Duration(milliseconds: 220),
              child: const Icon(Icons.add),
            ),
          ),
        ],
      ),
      appBar: AppBar(
        title: const Text('Harvest Outlook'),
        actions: [
          if (_showHistoryTools)
            IconButton(
              tooltip: 'Harvest history tools',
              icon: const Icon(Icons.tune),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const _HarvestToolsScreen(),
                  ),
                );
                if (mounted) _refresh();
              },
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton.icon(
              onPressed: _openRecord,
              icon: const Icon(Icons.add),
              label: const Text('Record harvest'),
            ),
            const SizedBox(height: 12),
            FutureBuilder<_Outlook>(
              future: _outlook,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const _OutlookSkeleton();
                }
                if (snapshot.hasError) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        snapshot.error is _StoredForecastLoadFailure
                            ? 'Could not load saved forecasts from Firestore.'
                            : 'Could not load harvest history from Firestore.',
                      ),
                      TextButton(
                        onPressed: _refresh,
                        child: const Text('Retry'),
                      ),
                    ],
                  );
                }
                final outlook = snapshot.requireData;
                return FutureBuilder<AppUser?>(
                  future: _profile,
                  builder: (context, profile) => _OutlookPreview(
                    outlook: outlook,
                    saving: _savingForecast,
                    onRecord: _openRecord,
                    onSave: () => _saveOutlook(outlook.months),
                    onEdit:
                        profile.connectionState == ConnectionState.done &&
                            profile.data?.role == UserRole.admin
                        ? _editPrediction
                        : null,
                    onPlan:
                        profile.connectionState == ConnectionState.done &&
                            profile.data?.role == UserRole.admin
                        ? _editPlanningDemand
                        : null,
                  ),
                );
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }
}

class _OutlookPreview extends StatelessWidget {
  const _OutlookPreview({
    required this.outlook,
    required this.saving,
    required this.onRecord,
    required this.onSave,
    this.onEdit,
    this.onPlan,
  });

  final _Outlook outlook;
  final bool saving;
  final VoidCallback onRecord;
  final VoidCallback onSave;
  final void Function(_OutlookMonth)? onEdit;
  final void Function(_OutlookMonth)? onPlan;

  @override
  Widget build(BuildContext context) {
    final months = outlook.months;
    final total = months.fold<int>(
      0,
      (totalSoFar, month) => totalSoFar + (month.effectiveSupplyG ?? 0),
    );
    final palette = context.harvestPalette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [palette.cacao, palette.cacaoLight],
            ),
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.eco_outlined,
                    color: Color(0xFFFFD68C),
                    size: 36,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'As of ${_monthLabel(context, outlook.referenceMonth)}',
                      textAlign: TextAlign.end,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                months.every((m) => m.effectiveSupplyG == null)
                    ? 'Your harvest outlook'
                    : _kilograms(total),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 36,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                months.every((m) => m.effectiveSupplyG == null)
                    ? 'Record a harvest to get started'
                    : months.any((m) => m.effectiveSupplyG == null)
                    ? 'expected across months with history'
                    : 'expected over the next 3 months',
                style: const TextStyle(color: Colors.white, fontSize: 14),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (months.every((m) => m.effectiveSupplyG == null))
          Center(
            child: Column(
              children: [
                Icon(Icons.agriculture_outlined, size: 80, color: palette.leaf),
                const SizedBox(height: 8),
                const Text(
                  'Your harvest story starts here',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const Text('Record your first harvest to see an outlook.'),
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: onRecord,
                  icon: const Icon(Icons.add),
                  label: const Text('Record your first harvest'),
                ),
              ],
            ),
          ),
        const Text(
          'Next 3 months',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed:
              saving ||
                  months.every(
                    (month) => month.calculation.calculatedSupplyG == null,
                  )
              ? null
              : onSave,
          child: Text(saving ? 'Saving forecast…' : 'Save forecast'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: months.every((m) => m.effectiveSupplyG == null)
              ? null
              : () async {
                  final bytes = await harvestOutlookPdf(
                    referenceMonth: _monthLabel(
                      context,
                      outlook.referenceMonth,
                    ),
                    months: [
                      for (final m in months)
                        HarvestPdfMonth(
                          month: _monthLabel(context, m.periodMonth),
                          supplyG: m.effectiveSupplyG,
                          confidence: m.calculation.matchingYears == 0
                              ? 'Insufficient history'
                              : m.calculation.matchingYears >= 3
                              ? 'High'
                              : m.calculation.matchingYears == 2
                              ? 'Medium'
                              : 'Low',
                          edited: m.isManual,
                          demandG: m.stored?.expectedDemandG,
                        ),
                    ],
                  );
                  await Printing.sharePdf(
                    bytes: bytes,
                    filename: 'harvest-outlook.pdf',
                  );
                },
          icon: const Icon(Icons.picture_as_pdf_outlined),
          label: const Text('Export PDF'),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final minRowWidth = onEdit == null ? 300 : 410;
            Widget card(_OutlookMonth month) => _MonthCard(
              month: month,
              showEdit: onEdit != null && month.stored != null,
              onEdit: saving ? null : () => onEdit?.call(month),
              onPlan: onPlan != null && month.stored != null && !saving
                  ? () => onPlan!(month)
                  : null,
            );
            Widget animatedCard(_OutlookMonth month, int index) {
              final reduced = MediaQuery.disableAnimationsOf(context);
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: reduced
                    ? Duration.zero
                    : Duration(milliseconds: 280 + index * 60),
                builder: (context, value, child) => Opacity(
                  opacity: value,
                  child: Transform.translate(
                    offset: Offset(0, 12 * (1 - value)),
                    child: child,
                  ),
                ),
                child: card(month),
              );
            }

            if (constraints.maxWidth < minRowWidth * scale) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  for (final (index, month) in months.indexed)
                    animatedCard(month, index),
                ],
              );
            }
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  for (final (index, month) in months.indexed)
                    Expanded(child: animatedCard(month, index)),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        if (months.any((month) => month.effectiveSupplyG != null))
          _SupplyChart(outlook: months),
      ],
    );
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.month,
    required this.showEdit,
    this.onEdit,
    this.onPlan,
  });

  final _OutlookMonth month;
  final bool showEdit;
  final VoidCallback? onEdit;
  final VoidCallback? onPlan;

  @override
  Widget build(BuildContext context) {
    final weightG = month.effectiveSupplyG;
    final baselineG = month.calculation.calculatedSupplyG;
    final seasonLabel = switch (month.calculation.season) {
      HarvestSeason.lean => 'Lean season',
      HarvestSeason.normal => 'Normal season',
      HarvestSeason.peak => 'Peak season',
      null => null,
    };

    final palette = context.harvestPalette;
    final years = month.calculation.matchingYears;
    final confidence = years >= 3
        ? 'High'
        : years == 2
        ? 'Medium'
        : 'Low';
    final confidenceColor = years >= 3
        ? palette.leaf
        : years == 2
        ? palette.amber
        : palette.muted;
    return Container(
      key: ValueKey(month.periodMonth),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: const [
          BoxShadow(
            color: Color(0x183E2312),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          const Icon(Icons.eco_outlined, size: 20),
          Text(
            _monthLabel(context, month.periodMonth),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          Text(
            weightG == null ? 'Insufficient history' : _kilograms(weightG),
            style: TextStyle(
              fontSize: weightG == null ? 14 : 17,
              fontWeight: FontWeight.w700,
              color: weightG == null ? palette.muted : palette.amber,
            ),
          ),
          if (month.isManual) ...[
            const Text('Edited', style: _detailStyle),
            const Text('Manual override', style: _detailStyle),
            Text(
              'Calculated baseline: ${baselineG == null ? 'Insufficient history' : _kilograms(baselineG)}',
              style: _detailStyle,
            ),
          ],
          if (seasonLabel != null) Text(seasonLabel, style: _detailStyle),
          if (month.stored?.expectedDemandG case final demand?)
            Text('Planned demand: ${_kilograms(demand)}', style: _detailStyle),
          if (month.stored?.seasonType case final season?)
            Text('Purchasing season: ${season.name}', style: _detailStyle),
          if (weightG != null)
            Chip(
              avatar: Icon(
                Icons.verified_outlined,
                size: 18,
                color: confidenceColor,
              ),
              label: Text(
                '$confidence confidence',
                style: TextStyle(color: confidenceColor),
              ),
            ),
          if (month.stored?.expectedDemandG case final demand?)
            if (weightG != null)
              Text(
                demand > weightG
                    ? 'Demand exceeds supply'
                    : 'Supply covers demand',
                style: TextStyle(
                  color: demand > weightG
                      ? Theme.of(context).colorScheme.error
                      : palette.leaf,
                ),
              ),
          if (showEdit)
            TextButton(onPressed: onEdit, child: const Text('Edit prediction')),
          if (onPlan != null)
            TextButton(
              onPressed: onPlan,
              child: const Text('Set purchasing demand'),
            ),
        ],
      ),
    );
  }
}

class _SupplyChart extends StatelessWidget {
  const _SupplyChart({required this.outlook});

  final List<_OutlookMonth> outlook;

  @override
  Widget build(BuildContext context) {
    final palette = context.harvestPalette;
    final highestG = outlook.fold<int>(
      0,
      (highest, month) => math.max(
        highest,
        math.max(
          month.effectiveSupplyG ?? 0,
          month.stored?.expectedDemandG ?? 0,
        ),
      ),
    );
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: _panelDecoration,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Estimated supply (kg)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 185,
              child: TweenAnimationBuilder<double>(
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 500),
                tween: Tween(begin: 0, end: 1),
                builder: (context, progress, _) => BarChart(
                  BarChartData(
                    maxY: math.max(10, highestG / 1000 * 1.25),
                    alignment: BarChartAlignment.spaceAround,
                    barTouchData: BarTouchData(enabled: false),
                    borderData: FlBorderData(show: false),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) => FlLine(
                        color: Theme.of(context).colorScheme.outlineVariant,
                        strokeWidth: .7,
                      ),
                    ),
                    titlesData: const FlTitlesData(show: false),
                    barGroups: [
                      for (final (index, month) in outlook.indexed)
                        BarChartGroupData(
                          x: index,
                          barsSpace: 4,
                          barRods: [
                            BarChartRodData(
                              toY:
                                  (month.effectiveSupplyG ?? 0) /
                                  1000 *
                                  progress,
                              width: 22,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(7),
                              ),
                              gradient: LinearGradient(
                                begin: Alignment.bottomCenter,
                                end: Alignment.topCenter,
                                colors: month.calculation.isLowConfidence
                                    ? [
                                        palette.cacaoLight.withValues(
                                          alpha: .35,
                                        ),
                                        palette.cacaoLight.withValues(
                                          alpha: .6,
                                        ),
                                      ]
                                    : [palette.cacao, palette.amber],
                              ),
                            ),
                            if (month.stored?.expectedDemandG
                                case final demand?)
                              BarChartRodData(
                                toY: demand / 1000 * progress,
                                width: 12,
                                color: palette.leaf,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(5),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final month in outlook)
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          month.effectiveSupplyG == null
                              ? '—'
                              : _kilogramValue(month.effectiveSupplyG!),
                          style: TextStyle(
                            color: palette.amber,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          _monthLabel(context, month.periodMonth),
                          style: _detailStyle,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 14,
              children: [
                Text(
                  '● Predicted supply',
                  style: TextStyle(color: palette.cacaoLight),
                ),
                if (outlook.any((m) => m.stored?.expectedDemandG != null))
                  Text(
                    '● Purchasing demand',
                    style: TextStyle(color: palette.leaf),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _monthLabel(BuildContext context, String periodMonth) =>
    MaterialLocalizations.of(context)
        .formatMonthYear(DateTime.parse('$periodMonth-01'));

String _kilograms(int grams) => '${_kilogramValue(grams)} kg';

String _kilogramValue(int grams) {
  final whole = grams ~/ 1000;
  final fraction = grams % 1000;
  if (fraction == 0) return '$whole';
  final decimals = fraction
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '$whole.$decimals';
}

const _detailStyle = TextStyle(fontSize: 12, color: AppColors.textSecondary);

final _panelDecoration = BoxDecoration(
  color: AppColors.surface,
  borderRadius: BorderRadius.circular(16),
  border: Border.all(color: AppColors.border),
  boxShadow: const [
    BoxShadow(color: AppColors.shadow, blurRadius: 6, offset: Offset(0, 2)),
  ],
);

class _OutlookSkeleton extends StatelessWidget {
  const _OutlookSkeleton();
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading harvest history',
    child: Column(
      children: [
        const Center(child: CircularProgressIndicator()),
        for (final height in [145.0, 90.0, 90.0, 90.0])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Container(
              width: double.infinity,
              height: height,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(24),
              ),
            ),
          ),
      ],
    ),
  );
}

class _HarvestToolsScreen extends StatefulWidget {
  const _HarvestToolsScreen();
  @override
  State<_HarvestToolsScreen> createState() => _HarvestToolsScreenState();
}

class _HarvestToolsScreenState extends State<_HarvestToolsScreen> {
  bool busy = false;
  String status = 'Local emulator';
  Future<void> run(bool purge) async {
    setState(() => busy = true);
    try {
      final tools = HarvestHistoryTools(
        FirebaseFirestore.instance,
        FirebaseAuth.instance,
      );
      if (purge) {
        await tools.purgeHarvestHistory();
      } else {
        await tools.seedHarvestHistory();
      }
      setState(() => status = purge ? 'History cleared.' : 'History loaded.');
    } catch (error) {
      setState(() => status = 'Could not complete: $error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Harvest history tools')),
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(status),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: busy ? null : () => run(false),
            child: const Text('Load history'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: busy ? null : () => run(true),
            child: const Text('Clear loaded history'),
          ),
        ],
      ),
    ),
  );
}
