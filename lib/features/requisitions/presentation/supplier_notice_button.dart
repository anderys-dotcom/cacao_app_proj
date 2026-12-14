import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/staff_session.dart';
import '../../../models/requisition_assignment.dart';
import '../../../models/supplier_notice.dart';
import '../requisition_providers.dart';

class SupplierNoticeButton extends StatelessWidget {
  const SupplierNoticeButton({
    required this.requisitionId,
    required this.assignment,
    required this.kind,
    required this.message,
    this.phone,
    super.key,
  });
  final String requisitionId;
  final RequisitionAssignment assignment;
  final SupplierNoticeKind kind;
  final String message;
  final String? phone;

  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.contact_phone_outlined),
    label: Text(kind.label),
    onPressed: () =>
        showDialog<void>(context: context, builder: (_) => _NoticeDialog(this)),
  );
}

class _NoticeDialog extends ConsumerStatefulWidget {
  const _NoticeDialog(this.notice);
  final SupplierNoticeButton notice;

  @override
  ConsumerState<_NoticeDialog> createState() => _NoticeDialogState();
}

class _NoticeDialogState extends ConsumerState<_NoticeDialog> {
  final _name = TextEditingController();
  SupplierContactMethod _method = SupplierContactMethod.call;
  bool _saving = false;
  String? _error;
  late final _existing = ref
      .read(requisitionsProvider)
      .loadSupplierNotice(
        widget.notice.requisitionId,
        widget.notice.assignment.id,
        widget.notice.kind,
      );

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final actor = ref.read(staffProvider).value;
    if (actor == null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final notice = widget.notice;
      await ref
          .read(requisitionsProvider)
          .recordSupplierNotice(
            notice.requisitionId,
            notice.assignment,
            actor,
            notice.kind,
            _method,
            _name.text,
          );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not log the notice. Confirm the purchase and any required signature first.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _existing,
    builder: (context, snapshot) {
      final saved = snapshot.data;
      final loading = snapshot.connectionState != ConnectionState.done;
      final canSave = saved == null && !loading && !snapshot.hasError;
      return PopScope(
        canPop: !_saving,
        child: AlertDialog(
          title: Text(widget.notice.kind.label),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (loading) const LinearProgressIndicator(),
              if (snapshot.hasError)
                const Text('Could not read the supplier notice.'),
              if (saved != null)
                Text(
                  '${saved.name} · ${saved.method.label} · ${saved.at.toDate().toLocal()}',
                ),
              if (canSave) ...[
                const Text(
                  'Contact the supplier, then record who received the notice.',
                ),
                if (widget.notice.phone case final number?
                    when number.isNotEmpty)
                  Text(number),
                SelectableText(widget.notice.message),
                TextButton(
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: widget.notice.message),
                  ),
                  child: const Text('Copy message'),
                ),
                TextField(
                  controller: _name,
                  enabled: !_saving,
                  maxLength: 120,
                  decoration: const InputDecoration(labelText: 'Contact name'),
                ),
                DropdownButtonFormField<SupplierContactMethod>(
                  initialValue: _method,
                  decoration: const InputDecoration(
                    labelText: 'How they were notified',
                  ),
                  items: [
                    for (final method in SupplierContactMethod.values)
                      DropdownMenuItem(
                        value: method,
                        child: Text(method.label),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (method) => setState(() => _method = method!),
                ),
                if (_error case final error?) Text(error),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: _saving ? null : () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            if (canSave)
              FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Mark supplier notified'),
              ),
          ],
        ),
      );
    },
  );
}
