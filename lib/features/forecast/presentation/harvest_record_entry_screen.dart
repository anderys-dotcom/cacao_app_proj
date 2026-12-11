import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/forecasting_repository.dart';
import '../../../models/harvest_record.dart';
import 'harvest_palette.dart';

String? _currentUid() => FirebaseAuth.instance.currentUser?.uid;

ForecastingRepository get _repository =>
    ForecastingRepository(FirebaseFirestore.instance);

String _newRecordId() => _repository.harvestRecords.doc().id;

Future<void> _saveRecord(HarvestRecord record) =>
    _repository.createHarvestRecord(record);

Stream<List<HarvestRecord>> _recentRecords() {
  try {
    return _repository.watchHarvestRecords(limit: 5);
  } catch (_) {
    return const Stream.empty();
  }
}

class HarvestRecordEntryScreen extends StatefulWidget {
  const HarvestRecordEntryScreen({
    super.key,
    this.currentUid = _currentUid,
    this.newRecordId = _newRecordId,
    this.saveRecord = _saveRecord,
    this.recentRecords = _recentRecords,
  });

  final String? Function() currentUid;
  final String Function() newRecordId;
  final Future<void> Function(HarvestRecord) saveRecord;
  final Stream<List<HarvestRecord>> Function() recentRecords;

  @override
  State<HarvestRecordEntryScreen> createState() => _HarvestRecordEntryState();
}

class _HarvestRecordEntryState extends State<HarvestRecordEntryScreen> {
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();
  late final TextEditingController _year;
  late int _month;
  bool _saving = false;
  String? _error;
  HarvestRecord? _pending;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = TextEditingController(text: now.year.toString());
    _month = now.month;
  }

  @override
  void dispose() {
    _year.dispose();
    _weight.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final period = '${_year.text.trim()}-${_month.toString().padLeft(2, '0')}';
    final grams = _gramsFromKg(_weight.text)!;

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final uid = widget.currentUid();
      if (uid == null) {
        setState(() => _error = 'Sign in to record a harvest.');
        return;
      }
      final pending = _pending;
      final record =
          pending != null &&
              pending.periodMonth == period &&
              pending.weightG == grams &&
              pending.recordedBy == uid
          ? pending
          : HarvestRecord(
              id: widget.newRecordId(),
              periodMonth: period,
              weightG: grams,
              recordedBy: uid,
              recordedAt: Timestamp.now(),
            );
      _pending = record;

      await widget.saveRecord(record);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error =
              'Could not save the harvest record. Check your connection '
              'and account access, then try again.';
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Record harvest')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Icon(
                  Icons.eco_outlined,
                  size: 48,
                  color: context.harvestPalette.leaf,
                ),
                Text(
                  'Every harvest tells a story',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                Text(
                  'Add the combined weight for one month.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                DropdownButtonFormField<int>(
                  initialValue: _month,
                  decoration: const InputDecoration(labelText: 'Harvest month'),
                  items: [
                    for (final (index, name) in _monthNames.indexed)
                      DropdownMenuItem(value: index + 1, child: Text(name)),
                  ],
                  onChanged: _saving ? null : (value) => _month = value!,
                ),
                TextFormField(
                  controller: _year,
                  enabled: !_saving,
                  decoration: const InputDecoration(labelText: 'Harvest year'),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final year = value?.trim() ?? '';
                    return !_yearFormat.hasMatch(year) || year == '0000'
                        ? 'Enter a four-digit year.'
                        : null;
                  },
                ),
                TextFormField(
                  controller: _weight,
                  enabled: !_saving,
                  decoration: const InputDecoration(
                    labelText: 'Actual weight (kg)',
                    helperText: 'Enter the combined monthly total.',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Enter the actual weight.';
                    }
                    return _gramsFromKg(value) == null
                        ? 'Enter 0 or more kg, using up to 3 decimal places.'
                        : null;
                  },
                ),
                if (_error case final error?)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving…' : 'Save'),
                ),
                const SizedBox(height: 12),
                Text(
                  'Recent harvests',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                StreamBuilder<List<HarvestRecord>>(
                  stream: widget.recentRecords(),
                  builder: (context, snapshot) => Column(
                    children: [
                      for (final record in snapshot.data ?? <HarvestRecord>[])
                        Card(
                          child: ListTile(
                            leading: Icon(
                              Icons.eco_outlined,
                              color: context.harvestPalette.leaf,
                            ),
                            title: Text(record.periodMonth),
                            trailing: Text(
                              '${(record.weightG / 1000).toStringAsFixed(1)} kg',
                              style: TextStyle(
                                color: context.harvestPalette.amber,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

final _yearFormat = RegExp(r'^[0-9]{4}$');
final _kgFormat = RegExp(r'^(?:[0-9]+(?:\.[0-9]{1,3})?|\.[0-9]{1,3})$');

int? _gramsFromKg(String input) {
  final kg = input.trim();
  if (!_kgFormat.hasMatch(kg)) return null;
  final parts = kg.split('.');
  final fraction = parts.length == 2 ? parts.last.padRight(3, '0') : '000';
  return int.tryParse('${parts.first}$fraction', radix: 10);
}

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
