import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/app_form_fields.dart';
import '../../../core/widgets/scan_page_list.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/requisition.dart';
import '../../../models/scan.dart';
import '../requisition_providers.dart';
import '../scan_capture_service.dart';
import 'requisition_scan_screen.dart';

class RequisitionReviewScreen extends ConsumerStatefulWidget {
  const RequisitionReviewScreen(this.header, {super.key});
  final Requisition header;
  @override
  ConsumerState<RequisitionReviewScreen> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<RequisitionReviewScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController(), remarks = TextEditingController();
  ReviewDecision? decision;
  DateTime date = DateTime.now();
  List<Uint8List> pages = [];
  bool busy = true;
  bool saved = false;
  bool saving = false;
  String? message;
  late final String uid, origin;
  late final ScanCaptureService capture;

  @override
  void initState() {
    super.initState();
    uid = ref.read(staffProvider).requireValue!.uid;
    origin = jsonEncode([uid, widget.header.id, widget.header.revision]);
    capture = ref.read(captureProvider);
    restore();
  }

  Future<void> restore() async {
    try {
      final recovered = await capture.restore(origin);
      if (!mounted) return;
      final draft = recovered.draft;
      if (draft != null) {
        decision = draft.decision;
        name.text = draft.name;
        remarks.text = draft.remarks;
        date = draft.date;
        pages = draft.pages;
      }
      message = recovered.error;
    } catch (_) {
      message =
          'Could not restore the previous capture. You can retake the page.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    remarks.dispose();
    super.dispose();
  }

  Future<void> pick(ImageSource source, {int? replaceAt}) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final draft = ReviewFormData(
        decision: decision,
        name: name.text,
        remarks: remarks.text,
        date: date,
        pages: pages,
      );
      final result = await capture.capture(
        origin,
        draft,
        source,
        replaceAt: replaceAt,
      );
      if (mounted) {
        setState(() {
          pages = result.pages;
          message = Scan.payloadError(pages, name.text, remarks.text);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Could not attach the image. Choose it again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> chooseDate() async {
    final day = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(1900),
      lastDate: DateTime(2199),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(date),
    );
    if (time != null && mounted) {
      setState(
        () => date = DateTime(
          day.year,
          day.month,
          day.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> save() async {
    if (busy || saving || saved || !form.currentState!.validate()) return;
    saving = true;
    try {
      await _saveDecision();
    } finally {
      saving = false;
    }
  }

  Future<void> _saveDecision() async {
    final actor = ref.read(staffProvider).value;
    final recordingForManager = actor?.role == UserRole.procurementOfficer;
    final problem =
        (decision == ReviewDecision.approved || recordingForManager) &&
            pages.isEmpty
        ? 'Attach the manager’s signed decision page.'
        : Scan.payloadError(pages, name.text, remarks.text);
    if (problem != null) {
      setState(() => message = problem);
      return;
    }
    if (!await confirmAction(
          context,
          'Record this decision?',
          'The decision and attached pages become a permanent review record.',
          'Record decision',
        ) ||
        !mounted) {
      return;
    }
    if (actor?.uid != uid) return;
    final header = widget.header;
    final current = ref.read(entryProvider(header.id)).value?.requisition;
    if (current != null &&
        (current.status != RequisitionStatus.submitted ||
            current.revision != header.revision)) {
      setState(
        () => message =
            'This requisition changed. Reopen it before recording a decision.',
      );
      return;
    }
    setState(() => busy = true);
    try {
      await ref
          .read(requisitionsProvider)
          .recordDecision(
            widget.header,
            actor!,
            decision: decision!,
            reviewerName: name.text,
            decidedAt: date,
            remarks: remarks.text,
            pages: pages,
          );
      saved = true;
    } catch (_) {
      if (mounted) {
        setState(
          () => message = 'Could not record the decision. Check your connection and try again.',
        );
      }
      return;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    try {
      await capture.discard(origin);
    } catch (_) {
      // Local draft cleanup does not change the committed decision.
    }
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final actor = ref.watch(staffProvider).value;
    if (actor == null ||
        actor.uid != uid ||
        !actor.role.canReviewRequisitions &&
            actor.role != UserRole.procurementOfficer) {
      return const Scaffold(
        body: AppAsyncState(
          'Staff access is required to record a manager decision.',
        ),
      );
    }
    final local = MaterialLocalizations.of(context);
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (popped, _) {
        if (popped && !saved) {
          unawaited(capture.discard(origin).catchError((Object _) {}));
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Record manager decision')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: AppSpacing.page,
            child: AbsorbPointer(
              absorbing: busy,
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.header.requisitionNo,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (actor.role == UserRole.procurementOfficer)
                      const Text(
                        'Record the manager’s decision from a signed page. Your account will be listed as the person who entered it.',
                      ),
                    AppSpacing.gap,
                    DropdownButtonFormField<ReviewDecision>(
                      key: ValueKey(decision),
                      initialValue:
                          decision == ReviewDecision.denied ||
                              (decision == ReviewDecision.approved &&
                                  actor.uid == widget.header.preparedBy &&
                                  actor.role != UserRole.procurementOfficer)
                          ? null
                          : decision,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Decision *',
                      ),
                      items: [
                        for (final d in ReviewDecision.values)
                          if (d != ReviewDecision.denied &&
                              (d != ReviewDecision.approved ||
                                  actor.uid != widget.header.preparedBy ||
                                  actor.role == UserRole.procurementOfficer))
                            DropdownMenuItem(value: d, child: Text(d.label)),
                      ],
                      onChanged: (d) => setState(() {
                        decision = d;
                        message = null;
                      }),
                      validator: (v) => v == null ? 'Select a decision.' : null,
                    ),
                    AppSpacing.gap,
                    AppFormField(
                      label: 'Manager’s name',
                      requiredField: true,
                      controller: name,
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Enter the manager’s name.'
                          : null,
                    ),
                    AppSpacing.gap,
                    InkWell(
                      onTap: chooseDate,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Decision date and time *',
                          suffixIcon: Icon(Icons.event),
                        ),
                        child: Text(
                          '${local.formatMediumDate(date)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}',
                        ),
                      ),
                    ),
                    AppSpacing.gap,
                    AppFormField(
                      label: 'Remarks',
                      controller: remarks,
                      maxLines: 3,
                      validator: (value) =>
                          decision != ReviewDecision.approved &&
                              (value ?? '').trim().isEmpty
                          ? 'Enter a reason.'
                          : null,
                    ),
                    AppSpacing.gap,
                    Text(
                      decision == ReviewDecision.approved ||
                              actor.role == UserRole.procurementOfficer
                          ? 'Scanned pages *'
                          : 'Scanned pages',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    ScanPageList(
                      count: pages.length,
                      previewBytes: (i) => pages[i],
                      sizeBytes: (i) => pages[i].length,
                      open: (i) => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RequisitionScanScreen.preview(
                            page: i + 1,
                            preview: pages[i],
                          ),
                        ),
                      ),
                      remove: (i) => setState(() {
                        pages.removeAt(i);
                        message = null;
                      }),
                      move: (from, to) => setState(() {
                        pages.insert(to, pages.removeAt(from));
                      }),
                      retake: (i) => pick(ImageSource.camera, replaceAt: i),
                    ),
                    Wrap(
                      spacing: AppSpacing.small,
                      children: [
                        TextButton.icon(
                          icon: const Icon(Icons.camera_alt_outlined),
                          onPressed: () => pick(ImageSource.camera),
                          label: const Text('Take photo'),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.photo_library_outlined),
                          onPressed: () => pick(ImageSource.gallery),
                          label: const Text('Choose from gallery'),
                        ),
                      ],
                    ),
                    if (busy)
                      const AppAsyncState(
                        'Preparing scanned pages…',
                        loading: true,
                      ),
                    if (message != null)
                      Text(
                        message!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    AppSpacing.gap,
                    ElevatedButton(
                      onPressed: busy || saving || saved ? null : save,
                      child: const Text('Record decision'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
