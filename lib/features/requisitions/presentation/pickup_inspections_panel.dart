import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../models/app_user.dart';
import '../../../models/inspection.dart';
import '../../../models/pickup_inspection.dart';
import '../../../models/requisition_assignment.dart';
import '../requisition_providers.dart';
import '../scan_capture_service.dart';

class PickupInspectionsPanel extends ConsumerWidget {
  const PickupInspectionsPanel({
    super.key,
    required this.requisitionId,
    required this.assignment,
  });

  final String requisitionId;
  final RequisitionAssignment assignment;

  Future<void> _record(
    BuildContext context,
    WidgetRef ref,
    AppUser actor,
    Inspection? previous,
  ) async {
    final repository = ref.read(requisitionsProvider);
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PickupInspectionForm(
        agreedWeightG: assignment.agreedQuantityG!,
        replacementLimit: previous?.pickup?.result.rejectedWeightG,
        onSave: (result) => repository.recordPickupInspection(
          requisitionId,
          assignment,
          actor,
          result,
        ),
      ),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pickup inspection recorded.')),
      );
    }
  }

  Future<void> _showEvidence(
    BuildContext context,
    WidgetRef ref,
    String inspectionId,
  ) async {
    final evidence = ref
        .read(requisitionsProvider)
        .loadPickupAcknowledgment(inspectionId);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Signed acknowledgment'),
        content: FutureBuilder<Uint8List?>(
          future: evidence,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const AppAsyncState('Loading signature.', loading: true);
            }
            final bytes = snapshot.data;
            if (snapshot.hasError || bytes == null) {
              return const Text('Could not load the signed acknowledgment.');
            }
            return Image.memory(bytes, fit: BoxFit.contain);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (id: requisitionId, assignmentId: assignment.id);
    final history = ref.watch(pickupInspectionsProvider(key));
    final actor = ref.watch(staffProvider).value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSpacing.gap,
        Text(
          'Pickup quality inspection',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        history.when(
          loading: () =>
              const AppAsyncState('Loading pickup history.', loading: true),
          error: (_, _) => AppAsyncState(
            'Could not load pickup history.',
            retry: () => ref.invalidate(pickupInspectionsProvider(key)),
          ),
          data: (inspections) {
            final latestId = assignment.latestPickupInspectionId;
            final latest = inspections
                .where((entry) => entry.id == latestId)
                .firstOrNull;
            final canStart = latestId == null && inspections.isEmpty;
            final canReinspect =
                latest?.pickup?.result.replacementRequired == true;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (inspections.isEmpty)
                  const Text('No pickup inspections recorded.'),
                for (final entry in inspections)
                  _inspectionCard(context, ref, entry),
                if (assignment.canRecordPickupInspection &&
                    assignment.agreedQuantityG != null &&
                    (canStart || canReinspect))
                  OutlinedButton(
                    onPressed: actor == null
                        ? null
                        : () => _record(context, ref, actor, latest),
                    child: Text(
                      canStart
                          ? 'Record pickup inspection'
                          : 'Re-inspect replacement',
                    ),
                  ),
              ],
            );
          },
        ),
        AppSpacing.gap,
      ],
    );
  }

  Widget _inspectionCard(
    BuildContext context,
    WidgetRef ref,
    Inspection entry,
  ) {
    final pickup = entry.pickup!;
    final result = pickup.result;
    final at = entry.inspectedAt.toDate().toLocal();
    final localizations = MaterialLocalizations.of(context);
    final issues = [
      if (result.moldWeightG > 0) 'Mold ${formatKg(result.moldWeightG)} kg',
      if (result.insectWeightG > 0)
        'Insects ${formatKg(result.insectWeightG)} kg',
      if (result.foreignMatterWeightG > 0)
        'Foreign matter ${formatKg(result.foreignMatterWeightG)} kg',
      if (result.moistureIssue) 'Moisture issue',
    ];
    return Card(
      child: Padding(
        padding: AppSpacing.page,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              pickup.reinspectionOf == null
                  ? 'Original pickup'
                  : 'Replacement re-inspection',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(
              '${localizations.formatMediumDate(at)} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(at))}',
            ),
            Text('Consolidator: ${pickup.consolidatorName}'),
            Text(result.outcome.label),
            Text('Inspected ${formatKg(result.totalWeightG)} kg'),
            Text(
              'Accepted ${formatKg(result.acceptedWeightG)} kg · Rejected ${formatKg(result.rejectedWeightG)} kg',
            ),
            Text(
              issues.isEmpty ? 'No listed issues observed' : issues.join(' · '),
            ),
            if (result.replacementRequired)
              Text(
                'Replacement requested for ${formatKg(result.rejectedWeightG)} kg',
              ),
            if (result.notes.isNotEmpty) Text(result.notes),
            if (result.supplierSignatureName case final name?)
              Text('Acknowledged by $name'),
            if (pickup.signatureScanId != null)
              TextButton(
                onPressed: () => _showEvidence(context, ref, entry.id),
                child: const Text('View signed acknowledgment'),
              ),
          ],
        ),
      ),
    );
  }
}

class _PickupInspectionForm extends StatefulWidget {
  const _PickupInspectionForm({
    required this.agreedWeightG,
    required this.replacementLimit,
    required this.onSave,
  });

  final int agreedWeightG;
  final int? replacementLimit;
  final Future<void> Function(PickupInspectionResult) onSave;

  @override
  State<_PickupInspectionForm> createState() => _PickupInspectionFormState();
}

class _PickupInspectionFormState extends State<_PickupInspectionForm> {
  final _form = GlobalKey<FormState>();
  String _total = '';
  String _rejected = '0';
  String _mold = '0';
  String _insects = '0';
  String _foreignMatter = '0';
  bool _moistureIssue = false;
  bool _request = false;
  String _notes = '';
  String _signatureName = '';
  Uint8List? _signatureJpeg;
  String? _error;
  bool _busy = false;

  Future<void> _attachSignature(ImageSource source) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: source);
      if (file == null) return;
      final jpeg = await ScanCaptureService.compressPage(file.path);
      if (mounted) setState(() => _signatureJpeg = jpeg);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not attach the signed acknowledgment.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(PickupInspectionResult result) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(result);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not record the inspection. Check your connection and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _weightField(
    String label,
    String initialValue,
    ValueChanged<String> onChanged, {
    String? Function(int?)? validate,
  }) => TextFormField(
    initialValue: initialValue,
    decoration: InputDecoration(labelText: label, counterText: ''),
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    maxLength: 10,
    enabled: !_busy,
    onChanged: (value) => setState(() => onChanged(value)),
    validator: (value) {
      final grams = parseKgToGrams(value);
      if (validate != null) return validate(grams);
      return grams == null || grams < 0
          ? 'Enter zero or a weight in kg.'
          : null;
    },
  );

  @override
  Widget build(BuildContext context) {
    final total = parseKgToGrams(_total);
    final rejected = parseKgToGrams(_rejected);
    final mold = parseKgToGrams(_mold);
    final insects = parseKgToGrams(_insects);
    final foreignMatter = parseKgToGrams(_foreignMatter);
    final maxWeightG =
        widget.replacementLimit ?? PickupInspectionResult.maxInspectedWeightG;
    final result =
        total == null ||
            rejected == null ||
            mold == null ||
            insects == null ||
            foreignMatter == null
        ? null
        : PickupInspectionResult(
            totalWeightG: total,
            rejectedWeightG: rejected,
            moldWeightG: mold,
            insectWeightG: insects,
            foreignMatterWeightG: foreignMatter,
            moistureIssue: _moistureIssue,
            replacementRequired: _request,
            notes: _notes,
            supplierSignatureName: _signatureName,
            signatureJpeg: _signatureJpeg,
          );
    final resultError = result?.validate(maxWeightG: maxWeightG);
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        title: Text(
          widget.replacementLimit == null
              ? 'Record pickup inspection'
              : 'Re-inspect replacement',
        ),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.replacementLimit == null
                    ? 'Agreed quote: ${formatKg(widget.agreedWeightG)} kg'
                    : 'Replacement request: up to ${formatKg(maxWeightG)} kg',
              ),
              _weightField(
                'Inspected weight (kg)',
                '',
                (value) => _total = value,
                validate: (grams) =>
                    grams == null || grams <= 0 || grams > maxWeightG
                    ? 'Enter a positive weight up to ${formatKg(maxWeightG)} kg.'
                    : null,
              ),
              _weightField(
                'Rejected weight (kg)',
                '0',
                (value) {
                  _rejected = value;
                  if ((parseKgToGrams(value) ?? 0) <= 0) _request = false;
                },
                validate: (grams) =>
                    grams == null ||
                        grams < 0 ||
                        (total != null && grams > total)
                    ? 'Enter a weight from zero to the inspected weight.'
                    : null,
              ),
              if (result != null && resultError == null)
                Text(
                  'Accepted ${formatKg(result.acceptedWeightG)} kg · ${result.outcome.label}',
                ),
              AppSpacing.smallGap,
              _weightField('Mold weight (kg)', '0', (value) => _mold = value),
              _weightField(
                'Insect weight (kg)',
                '0',
                (value) => _insects = value,
              ),
              _weightField(
                'Foreign matter weight (kg)',
                '0',
                (value) => _foreignMatter = value,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Moisture issue'),
                value: _moistureIssue,
                onChanged: _busy
                    ? null
                    : (checked) =>
                          setState(() => _moistureIssue = checked == true),
              ),
              if ((rejected ?? 0) > 0)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Request replacement for rejected beans'),
                  value: _request,
                  onChanged: _busy
                      ? null
                      : (checked) => setState(() => _request = checked == true),
                ),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                ),
                maxLength: 500,
                maxLines: 2,
                enabled: !_busy,
                onChanged: (value) => setState(() => _notes = value),
              ),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Supplier acknowledgment name (optional)',
                ),
                maxLength: 120,
                enabled: !_busy,
                onChanged: (value) => setState(() => _signatureName = value),
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PopupMenuButton<ImageSource>(
                    enabled: !_busy,
                    onSelected: _attachSignature,
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: ImageSource.camera,
                        child: Text('Take photo'),
                      ),
                      PopupMenuItem(
                        value: ImageSource.gallery,
                        child: Text('Choose photo'),
                      ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.small,
                      ),
                      child: Text(
                        _signatureJpeg == null
                            ? 'Attach signed acknowledgment'
                            : 'Replace attached signature',
                      ),
                    ),
                  ),
                  if (_signatureJpeg != null)
                    IconButton(
                      tooltip: 'Remove attachment',
                      onPressed: _busy
                          ? null
                          : () => setState(() => _signatureJpeg = null),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          if (_error case final message?)
            Text(
              message,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (_busy) const CircularProgressIndicator(),
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _busy
                ? null
                : () {
                    if (!_form.currentState!.validate() || result == null) {
                      return;
                    }
                    if (resultError != null) {
                      setState(() => _error = resultError);
                      return;
                    }
                    _save(result);
                  },
            child: const Text('Save inspection'),
          ),
        ],
      ),
    );
  }
}
