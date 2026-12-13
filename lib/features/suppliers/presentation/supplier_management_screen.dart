import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/staff_session.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/procurement_ui.dart';
import '../../../core/widgets/record_ui.dart';
import '../../../data/suppliers_repository.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/supplier.dart';
import '../supplier_validation.dart';
import 'supplier_type_chip.dart';

Future<String?> openSupplierForm(
  BuildContext context,
  SuppliersRepository repository, {
  Supplier? supplier,
  bool sheet = false,
}) {
  final form = SupplierEditForm(repository: repository, supplier: supplier);
  if (sheet) {
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => FractionallySizedBox(heightFactor: .9, child: form),
    );
  }
  return Navigator.push<String>(
    context,
    MaterialPageRoute(builder: (_) => form),
  );
}

Future<String?> promptSupplierApprovalReason(
  BuildContext context,
  Supplier supplier,
) {
  final form = GlobalKey<FormState>();
  var reason = '';
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        supplier.isApproved
            ? 'Revoke seller approval'
            : 'Approve dry-bean seller',
      ),
      content: Form(
        key: form,
        child: TextFormField(
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Reason'),
          onChanged: (value) => reason = value.trim(),
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Enter a reason.' : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            if (form.currentState?.validate() == true) {
              Navigator.pop(dialogContext, reason);
            }
          },
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class SupplierManagementScreen extends ConsumerStatefulWidget {
  const SupplierManagementScreen(this.repository, {super.key});
  final SuppliersRepository repository;
  @override
  ConsumerState<SupplierManagementScreen> createState() =>
      _SupplierManagementState();
}

class _SupplierManagementState extends ConsumerState<SupplierManagementScreen> {
  final _searchController = TextEditingController();
  String search = '';
  String filter = 'All';
  late final Stream<List<Supplier>> suppliers = widget.repository.suppliers
      .orderBy('name')
      .snapshots()
      .map(
        (s) =>
            s.docs.map((d) => d.data()).where((s) => s.id != 'walkin').toList(),
      );

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(staffProvider).value?.role != UserRole.admin) {
      return const Scaffold(
        body: Center(child: Text('Administrator access required.')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Suppliers')),
      bottomNavigationBar: StickyBottomBar(
        child: PrimaryButton(
          'Add supplier',
          icon: Icons.person_add_outlined,
          onPressed: () => openSupplierForm(context, widget.repository),
        ),
      ),
      body: StreamBuilder<List<Supplier>>(
        stream: suppliers,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const EmptyState(message: 'Could not load suppliers');
          }
          if (!snapshot.hasData) {
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (var i = 0; i < 4; i++)
                  const AppCard(child: SizedBox(height: 72)),
              ],
            );
          }
          final all = snapshot.requireData;
          int count(String type) => all
              .where(
                (s) => switch (type) {
                  'Regular' => s.isActive && !s.isNonRegular,
                  'Non-regular' => s.isActive && s.isNonRegular,
                  'Inactive' => !s.isActive,
                  _ => true,
                },
              )
              .length;
          final searchTerm = normalizedSupplierName(search);
          final shown = all
              .where(
                (s) =>
                    normalizedSupplierName(s.name).contains(searchTerm) &&
                    (filter == 'All' ||
                        switch (filter) {
                          'Regular' => s.isActive && !s.isNonRegular,
                          'Non-regular' => s.isActive && s.isNonRegular,
                          _ => !s.isActive,
                        }),
              )
              .toList();
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: shown.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _searchController,
                      decoration: const InputDecoration(
                        labelText: 'Search by name',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (value) => setState(() => search = value),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final option in [
                          'All',
                          'Regular',
                          'Non-regular',
                          'Inactive',
                        ])
                          ChoiceChip(
                            label: Text('$option (${count(option)})'),
                            selected: filter == option,
                            onSelected: (_) => setState(() => filter = option),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (shown.isEmpty)
                      EmptyState(
                        message: search.isEmpty
                            ? 'No ${filter == 'All' ? '' : '$filter '}suppliers yet'
                            : 'No matching suppliers',
                        detail: 'Try another search or filter.',
                      ),
                  ],
                );
              }
              final supplier = shown[index - 1];
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppCard(
                    child: InkWell(
                      onTap: () => openSupplierForm(
                        context,
                        widget.repository,
                        supplier: supplier,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            supplier.name,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 7),
                          Wrap(
                            spacing: 6,
                            children: [
                              SupplierTypeChip(supplier),
                              if (!supplier.isActive)
                                const StatusChip(
                                  status: RecordStatus.cancelled,
                                  labelOverride: 'Inactive',
                                ),
                            ],
                          ),
                          if (supplier.displayContact?.isNotEmpty == true)
                            Text(
                              supplier.displayContact!,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                              ),
                            ),
                          if (supplier.address?.isNotEmpty == true)
                            Text(
                              supplier.address!,
                              style: const TextStyle(
                                color: AppColors.textMuted,
                              ),
                            ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: () => _approval(supplier),
                              child: Text(
                                supplier.isApproved
                                    ? 'Revoke seller approval'
                                    : 'Approve dry-bean seller',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _approval(Supplier supplier) async {
    final reason = await promptSupplierApprovalReason(context, supplier);
    if (reason == null || !mounted) return;
    try {
      await widget.repository.setSellerApproval(
        supplier: supplier,
        approved: !supplier.isApproved,
        note: reason,
        actorId: ref.read(staffProvider).value!.uid,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save seller approval. Please try again.'),
          ),
        );
      }
    }
  }
}

class SupplierEditForm extends ConsumerStatefulWidget {
  const SupplierEditForm({super.key, required this.repository, this.supplier});
  final SuppliersRepository repository;
  final Supplier? supplier;
  @override
  ConsumerState<SupplierEditForm> createState() => _SupplierEditFormState();
}

class _SupplierEditFormState extends ConsumerState<SupplierEditForm> {
  late final name = TextEditingController(text: widget.supplier?.name ?? '');
  late final address = TextEditingController(
    text: widget.supplier?.address ?? '',
  );
  late final notes = TextEditingController(text: widget.supplier?.notes ?? '');
  late String type = widget.supplier?.supplierType ?? 'non_regular';
  late bool active = widget.supplier?.isActive ?? true;
  bool saving = false;
  String? duplicate;

  @override
  void dispose() {
    name.dispose();
    address.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final actor = ref.read(staffProvider).value;
    if (actor?.role != UserRole.admin || saving) return;
    if (widget.supplier?.isActive == true && !active) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Deactivate supplier?'),
          content: const Text(
            'Past purchases keep this name. It will no longer appear when choosing a supplier.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Deactivate'),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    setState(() => saving = true);
    try {
      final id = await widget.repository.saveSupplier(
        id: widget.supplier?.id,
        name: name.text,
        supplierType: type,
        isActive: active,
        actorId: actor!.uid,
        address: address.text,
        notes: notes.text,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Supplier saved.')));
      Navigator.pop(context, id);
    } on DuplicateSupplierException catch (error) {
      if (mounted) {
        setState(() {
          saving = false;
          duplicate = error.name;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not save supplier. $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final authorized = ref.watch(staffProvider).value?.role == UserRole.admin;
    final error =
        validateSupplierName(name.text) ??
        (notes.text.length > 300 ? 'Keep notes under 300 characters.' : null) ??
        (duplicate == null
            ? null
            : 'A supplier named $duplicate already exists.');
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.supplier == null ? 'Add supplier' : 'Edit supplier'),
      ),
      bottomNavigationBar: authorized
          ? StickyBottomBar(
              reason: error,
              child: PrimaryButton(
                'Save supplier',
                onPressed: error == null && !saving ? save : null,
              ),
            )
          : null,
      body: !authorized
          ? const Center(child: Text('Administrator access required.'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader('Supplier details'),
                      TextField(
                        controller: name,
                        maxLength: 80,
                        decoration: InputDecoration(
                          labelText: 'Supplier name *',
                          errorText: duplicate == null
                              ? null
                              : 'Already exists: $duplicate',
                        ),
                        onChanged: (_) => setState(() => duplicate = null),
                      ),
                      SegmentedButton<String>(
                        segments: const [
                          ButtonSegment(
                            value: 'regular',
                            label: Text('Regular'),
                          ),
                          ButtonSegment(
                            value: 'non_regular',
                            label: Text('Non-regular'),
                          ),
                        ],
                        selected: {type},
                        onSelectionChanged: (values) =>
                            setState(() => type = values.first),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SectionHeader('Area and notes'),
                      TextField(
                        controller: address,
                        maxLength: 250,
                        decoration: const InputDecoration(
                          labelText: 'Address / area',
                        ),
                      ),
                      TextField(
                        controller: notes,
                        maxLength: 300,
                        decoration: const InputDecoration(labelText: 'Notes'),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
                if (widget.supplier != null)
                  AppCard(
                    child: SwitchListTile(
                      title: const Text('Active'),
                      value: active,
                      onChanged: (value) => setState(() => active = value),
                    ),
                  ),
              ],
            ),
    );
  }
}
