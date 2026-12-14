import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/staff_session.dart';
import '../../../models/purchase_evidence.dart';
import '../../../models/requisition_assignment.dart';
import '../requisition_providers.dart';
import '../scan_capture_service.dart';

class PurchaseEvidenceButton extends StatelessWidget {
  const PurchaseEvidenceButton({
    required this.requisitionId,
    required this.assignment,
    required this.kind,
    this.receiptId,
    super.key,
  });

  final String requisitionId;
  final RequisitionAssignment assignment;
  final PurchaseEvidenceKind kind;
  final String? receiptId;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.description_outlined),
    label: Text(kind.label),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (_) => _EvidenceDialog(this),
    ),
  );
}

class _EvidenceDialog extends ConsumerStatefulWidget {
  const _EvidenceDialog(this.entry);
  final PurchaseEvidenceButton entry;

  @override
  ConsumerState<_EvidenceDialog> createState() => _EvidenceDialogState();
}

class _EvidenceDialogState extends ConsumerState<_EvidenceDialog> {
  final _signer = TextEditingController();
  Uint8List? _image;
  String? _error;
  bool _busy = false;
  late final _saved = ref
      .read(requisitionsProvider)
      .loadPurchaseEvidence(
        widget.entry.requisitionId,
        widget.entry.assignment.id,
        widget.entry.kind,
        receiptId: widget.entry.receiptId,
      );

  @override
  void dispose() {
    _signer.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: source);
      if (file == null) return;
      final jpeg = await ScanCaptureService.compressPage(file.path);
      if (mounted) setState(() => _image = jpeg);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not prepare this image.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final actor = ref.read(staffProvider).value;
    final image = _image;
    if (actor == null || image == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final entry = widget.entry;
      await ref
          .read(requisitionsProvider)
          .recordPurchaseEvidence(
            entry.requisitionId,
            entry.assignment,
            actor,
            entry.kind,
            image,
            receiptId: entry.receiptId,
            signer: _signer.text,
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not save the evidence. Check the required fields and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _saved,
    builder: (context, snapshot) {
      final saved = snapshot.data;
      final loading = snapshot.connectionState != ConnectionState.done;
      final canAdd = saved == null && !loading && !snapshot.hasError;
      final image = saved?.image ?? _image;
      return PopScope(
        canPop: !_busy,
        child: AlertDialog(
          scrollable: true,
          title: Text(widget.entry.kind.label),
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (snapshot.hasError)
                const Text('Could not load the saved evidence.'),
              if (saved?.signer case final signer?) Text('Signed by $signer'),
              if (image != null) Image.memory(image),
              if (canAdd) ...[
                if (widget.entry.kind != PurchaseEvidenceKind.receipt)
                  TextField(
                    controller: _signer,
                    enabled: !_busy,
                    maxLength: 120,
                    decoration: const InputDecoration(
                      labelText: 'Signer’s name',
                    ),
                  ),
                Wrap(
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => _pick(ImageSource.camera),
                      child: const Text('Take photo'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _pick(ImageSource.gallery),
                      child: const Text('Choose photo'),
                    ),
                  ],
                ),
              ],
              if (_error case final error?) Text(error),
            ],
          ),
          actions: [
            TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            if (canAdd)
              FilledButton(
                onPressed: _busy || image == null ? null : _save,
                child: const Text('Save evidence'),
              ),
          ],
        ),
      );
    },
  );
}
