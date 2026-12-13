import 'package:material_ui/material_ui.dart';

import '../../../core/app_services.dart';
import '../../../core/grading.dart';
import '../../../core/app_spacing.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/grade_chip.dart';
import '../../../data/inspection_write_plan.dart';
import '../../../models/supplier.dart';

/// Records a defective-pod check for one delivery.
class NewInspectionScreen extends StatefulWidget {
  const NewInspectionScreen({super.key, this.initialSupplierId});

  final String? initialSupplierId;

  @override
  State<NewInspectionScreen> createState() => _NewInspectionScreenState();
}

class _NewInspectionScreenState extends State<NewInspectionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _totalController = TextEditingController();
  final _defectiveController = TextEditingController();

  AppServices? _services;
  Stream<List<Supplier>>? _suppliers;
  final Map<String, Supplier> _suppliersById = {};
  String? _supplierId;
  DateTime _inspectedAt = DateTime.now();
  GradeCutoffs _cutoffs = GradeCutoffs.standard;
  bool _saving = false;
  String? _saveError;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _supplierId = widget.initialSupplierId;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final services = AppScope.maybeOf(context);
    _services = services;
    if (services == null) return;
    _suppliers = services.suppliers.watchSuppliers();
    services.suppliers.ensureWalkIn();
    services.quality.loadGradeCutoffs().then((cutoffs) {
      if (mounted) setState(() => _cutoffs = cutoffs);
    });
  }

  @override
  void dispose() {
    _totalController.dispose();
    _defectiveController.dispose();
    super.dispose();
  }

  int? get _totalG => parseKgToGrams(_totalController.text);
  int? get _defectiveG => parseKgToGrams(_defectiveController.text);

  String? _validateTotal(String? _) {
    return switch (validateInspectionWeights(
      totalWeightG: _totalG,
      defectiveWeightG: 0,
    )) {
      InspectionWeightError.totalRequired =>
        _totalController.text.trim().isEmpty
            ? 'Enter the total weight in kg'
            : 'Enter a number in kg, up to 3 decimals',
      InspectionWeightError.totalNotPositive =>
        'Total weight must be greater than 0',
      _ => null,
    };
  }

  String? _validateDefective(String? _) {
    final total = _totalG;
    if (total == null || total <= 0) {
      // The total field reports its own problem first.
      if (_defectiveController.text.trim().isEmpty) {
        return 'Enter the defective weight in kg';
      }
    }
    return switch (validateInspectionWeights(
      totalWeightG: total != null && total > 0 ? total : 1 << 40,
      defectiveWeightG: _defectiveG,
    )) {
      InspectionWeightError.defectiveRequired =>
        _defectiveController.text.trim().isEmpty
            ? 'Enter the defective weight in kg'
            : 'Enter a number in kg, up to 3 decimals',
      InspectionWeightError.defectiveNegative =>
        'Defective weight cannot be negative',
      InspectionWeightError.defectiveExceedsTotal =>
        'Defective weight cannot be more than the total',
      _ => null,
    };
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _inspectedAt,
      firstDate: DateTime(now.year - 2),
      lastDate: now,
    );
    if (picked == null) return;
    // Keep the current time of day; never go into the future.
    final withTime = DateTime(
      picked.year,
      picked.month,
      picked.day,
      now.hour,
      now.minute,
    );
    setState(() => _inspectedAt = withTime.isAfter(now) ? now : withTime);
  }

  Future<void> _save() async {
    final services = _services;
    if (services == null || !_formKey.currentState!.validate()) return;
    final userId = services.currentUserId;
    final supplier = _suppliersById[_supplierId];
    if (userId == null) {
      setState(() => _saveError = 'You are logged out. Please log in again.');
      return;
    }
    if (supplier == null) return;

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final result = await services.quality.saveInspection(
        supplier: supplier,
        inspectedBy: userId,
        totalWeightG: _totalG!,
        defectiveWeightG: _defectiveG!,
        inspectedAt: _inspectedAt,
        cutoffs: _cutoffs,
      );
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            result.pendingSync
                ? 'Saved on this device. It will sync when you are online.'
                : 'Inspection saved: grade ${result.deliveryGrade.wireValue}.',
          ),
        ),
      );
      navigator.pop();
    } on InspectionValidationException {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = 'Check the weights and try again.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = 'Could not save the inspection. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final services = _services;

    return Scaffold(
      appBar: AppBar(title: const Text('New inspection')),
      body: services == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Text(
                  'Firebase is not available on this platform.',
                  style: theme.textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenHorizontal,
                  vertical: AppSpacing.lg,
                ),
                children: [
                  StreamBuilder<List<Supplier>>(
                    stream: _suppliers,
                    builder: (context, snapshot) {
                      final suppliers = snapshot.data ?? const <Supplier>[];
                      _suppliersById
                        ..clear()
                        ..addEntries(suppliers.map((s) => MapEntry(s.id, s)));
                      return DropdownButtonFormField<String>(
                        key: ValueKey(suppliers.length),
                        initialValue: _suppliersById.containsKey(_supplierId)
                            ? _supplierId
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Supplier',
                        ),
                        items: [
                          for (final supplier in suppliers)
                            DropdownMenuItem(
                              value: supplier.id,
                              child: Text(
                                supplier.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _saving
                            ? null
                            : (id) => setState(() => _supplierId = id),
                        validator: (id) =>
                            id == null ? 'Choose a supplier' : null,
                      );
                    },
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextFormField(
                    controller: _totalController,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Total weight inspected (kg)',
                    ),
                    validator: _validateTotal,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  TextFormField(
                    controller: _defectiveController,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'Defective weight (kg)',
                    ),
                    validator: _validateDefective,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  _Preview(totalG: _totalG, defectiveG: _defectiveG, cutoffs: _cutoffs),
                  const SizedBox(height: AppSpacing.lg),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _pickDate,
                    icon: const Icon(Icons.event_rounded),
                    label: Text('Inspected on ${_formatDate(_inspectedAt)}'),
                  ),
                  if (_saveError != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      _saveError!,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSpacing.xl),
                  ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            height: AppSpacing.xl,
                            width: AppSpacing.xl,
                            child: CircularProgressIndicator(strokeWidth: 2.5),
                          )
                        : const Text('Save inspection'),
                  ),
                ],
              ),
            ),
    );
  }
}

/// Live defect rate and grade for the weights typed so far.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.totalG,
    required this.defectiveG,
    required this.cutoffs,
  });

  final int? totalG;
  final int? defectiveG;
  final GradeCutoffs cutoffs;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = totalG;
    final defective = defectiveG;
    final valid =
        total != null &&
        defective != null &&
        validateInspectionWeights(
              totalWeightG: total,
              defectiveWeightG: defective,
            ) ==
            null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Defect rate', style: theme.textTheme.bodySmall),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    valid ? formatDefectPercent(defective, total) : '—',
                    style: theme.textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            GradeChip(
              grade: valid
                  ? gradeForWeights(
                      totalWeightG: total,
                      defectiveWeightG: defective,
                      cutoffs: cutoffs,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

String _formatDate(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
