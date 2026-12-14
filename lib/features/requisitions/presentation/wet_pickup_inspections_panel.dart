import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/grading.dart';
import '../../../core/staff_session.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../data/suppliers_repository.dart';
import '../../../models/assignment_receipt.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/requisition_assignment.dart';
import '../../../models/wet_pickup_inspection.dart';
import '../requisition_providers.dart';
import '../requisition_values.dart';

class WetPickupInspectionsPanel extends ConsumerWidget {
  const WetPickupInspectionsPanel({
    required this.requisitionId,
    required this.assignment,
    required this.canRecord,
    required this.wetReceipts,
    this.wetLineId,
    super.key,
  });

  final String requisitionId;
  final RequisitionAssignment assignment;
  final bool canRecord;
  final List<AssignmentReceipt> wetReceipts;
  final String? wetLineId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inspectionId = assignment.wetPickupInspectionId;
    final namedSupplier =
        assignment.supplierId.trim().isNotEmpty &&
        assignment.supplierId != SuppliersRepository.walkInId;
    final actor = ref.watch(staffProvider).value;
    final key = (id: requisitionId, assignmentId: assignment.id);
    final history = inspectionId == null
        ? null
        : ref.watch(pickupInspectionsProvider(key));
    final inspection = history?.value
        ?.where((entry) => entry.id == inspectionId)
        .firstOrNull;
    final weights = inspection?.wetPickup?.weights;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Wet-bean pickup inspection',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (inspection != null && weights != null) ...[
          Text('Inspected ${dateLabel(inspection.inspectedAt.toDate())}'),
          Text('Initially good pods ${formatKg(weights.goodPodWeightG)} kg'),
          Text(
            'Initially defective pods ${formatKg(weights.defectivePodWeightG)} kg',
          ),
          Text('Hidden defects ${formatKg(weights.hiddenDefectWeightG)} kg'),
          Text('Extracted beans ${formatKg(weights.extractedBeanWeightG)} kg'),
          _WetWeightSummary(weights),
          Text('Grade ${inspection.grade.wireValue}'),
        ] else if (inspectionId != null)
          history?.isLoading == true
              ? const AppAsyncState(
                  'Loading the pickup inspection.',
                  loading: true,
                )
              : AppAsyncState(
                  'Could not load the pickup inspection.',
                  retry: () => ref.invalidate(pickupInspectionsProvider(key)),
                )
        else if (canRecord && assignment.status != AssignmentStatus.reconciled)
          if (namedSupplier)
            OutlinedButton(
              onPressed: actor == null
                  ? null
                  : () {
                      final repository = ref.read(requisitionsProvider);
                      showDialog<void>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => _WetPickupForm(
                          wetReceipts: wetReceipts,
                          onSave: (weights, receiptId) =>
                              repository.recordWetPickupInspection(
                                requisitionId,
                                assignment,
                                actor,
                                weights,
                                wetLineId: receiptId == null ? wetLineId : null,
                                receiptId: receiptId,
                              ),
                        ),
                      );
                    },
              child: const Text('Record wet-bean pickup inspection'),
            )
          else
            const Text('A named supplier is required to record pickup QA.')
        else
          const Text('No pickup inspection recorded.'),
        AppSpacing.gap,
      ],
    );
  }
}

class _WetWeightSummary extends StatelessWidget {
  const _WetWeightSummary(this.weights);

  final WetPickupWeights weights;

  @override
  Widget build(BuildContext context) {
    final rate = defectRateBps(weights.defectiveWeightG, weights.totalWeightG);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Total pods ${formatKg(weights.totalWeightG)} kg'),
        Text(
          'Good pods after opening ${formatKg(weights.adjustedGoodWeightG)} kg',
        ),
        Text('Final defective pods ${formatKg(weights.defectiveWeightG)} kg'),
        Text('Defect rate ${(rate / 100).toStringAsFixed(2)}%'),
      ],
    );
  }
}

class _WetPickupForm extends StatefulWidget {
  const _WetPickupForm({required this.wetReceipts, required this.onSave});

  final List<AssignmentReceipt> wetReceipts;
  final Future<void> Function(WetPickupWeights, String?) onSave;

  @override
  State<_WetPickupForm> createState() => _WetPickupFormState();
}

class _WetPickupFormState extends State<_WetPickupForm> {
  late String? _receiptId = widget.wetReceipts.length == 1
      ? widget.wetReceipts.single.id
      : null;
  int? _good, _beans;
  int? _visible = 0, _hidden = 0;
  String? _error;
  bool _saving = false;

  Future<void> _save(WetPickupWeights? weights, String? problem) async {
    if (_saving) return;
    if (weights == null ||
        problem != null ||
        (widget.wetReceipts.isNotEmpty && _receiptId == null)) {
      setState(
        () => _error =
            problem ??
            (weights == null
                ? 'Enter each weight in kg with up to three decimal places.'
                : 'Select the wet-bean receipt.'),
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(weights, _receiptId);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the wet-bean pickup inspection. Try again.';
        });
      }
    }
  }

  Widget _weightField(
    String label,
    ValueChanged<int?> onChanged, {
    String? initial,
  }) => TextFormField(
    initialValue: initial,
    enabled: !_saving,
    maxLength: 10,
    decoration: InputDecoration(labelText: label, counterText: ''),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: (text) => setState(() {
      _error = null;
      onChanged(parseKgToGrams(text));
    }),
  );

  @override
  Widget build(BuildContext context) {
    final good = _good;
    final visible = _visible;
    final hidden = _hidden;
    final beans = _beans;
    final weights =
        good != null && visible != null && hidden != null && beans != null
        ? WetPickupWeights(
            goodPodWeightG: good,
            defectivePodWeightG: visible,
            hiddenDefectWeightG: hidden,
            extractedBeanWeightG: beans,
          )
        : null;
    final problem = weights?.validate();
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: const Text('Wet-bean pickup inspection'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.wetReceipts.length > 1)
              DropdownButtonFormField<String>(
                initialValue: _receiptId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Wet-bean receipt',
                ),
                items: [
                  for (final receipt in widget.wetReceipts)
                    DropdownMenuItem(
                      value: receipt.id,
                      child: Text(receipt.receiptNo),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (id) => setState(() => _receiptId = id),
              ),
            _weightField(
              'Initially good pods (kg)',
              (weight) => _good = weight,
            ),
            _weightField(
              'Initially defective pods (kg)',
              (weight) => _visible = weight,
              initial: '0',
            ),
            _weightField(
              'Hidden defects (kg)',
              (weight) => _hidden = weight,
              initial: '0',
            ),
            _weightField('Extracted beans (kg)', (weight) => _beans = weight),
            if (weights != null && problem == null) ...[
              AppSpacing.gap,
              _WetWeightSummary(weights),
            ],
            if (_error case final message?) ...[
              AppSpacing.smallGap,
              Text(
                message,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _saving ? null : () => _save(weights, problem),
            child: Text(_saving ? 'Saving…' : 'Save inspection'),
          ),
        ],
      ),
    );
  }
}
