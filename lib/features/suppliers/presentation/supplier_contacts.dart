import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/staff_session.dart';
import '../../../data/suppliers_repository.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/supplier.dart';
import 'supplier_management_screen.dart';

class SupplierContacts extends ConsumerStatefulWidget {
  const SupplierContacts(this.repository, {super.key});
  final SuppliersRepository repository;

  @override
  ConsumerState<SupplierContacts> createState() => _SupplierContactsState();
}

class _SupplierContactsState extends ConsumerState<SupplierContacts> {
  late Stream<List<Supplier>> contacts = _watchContacts();

  Stream<List<Supplier>> _watchContacts() => widget.repository.suppliers
      .orderBy('name')
      .snapshots()
      .map((snapshot) => snapshot.docs.map((doc) => doc.data()).toList());

  @override
  void didUpdateWidget(SupplierContacts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.repository != oldWidget.repository) contacts = _watchContacts();
  }

  @override
  Widget build(BuildContext context) {
    final repository = widget.repository;
    final staff = ref.watch(staffProvider).value;
    final adminId = staff?.role == UserRole.admin ? staff?.uid : null;
    if (adminId != null) return SupplierManagementScreen(repository);
    void edit([Supplier? supplier]) {
      Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => _ContactForm(repository, supplier),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Supplier contacts')),
      floatingActionButton: adminId == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => edit(),
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Add supplier'),
            ),
      body: StreamBuilder<List<Supplier>>(
        stream: contacts,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Could not load contacts.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final contacts = snapshot.requireData
              .where((s) => s.id != 'walkin')
              .toList();
          if (contacts.isEmpty) {
            return Center(
              child: Text(
                adminId == null
                    ? 'No suppliers yet. Ask an administrator to add one.'
                    : 'Add a regular or non-regular supplier below.',
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
            itemCount: contacts.length,
            itemBuilder: (context, index) {
              final supplier = contacts[index];
              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.all(16),
                  leading: const CircleAvatar(
                    child: Icon(Icons.agriculture_outlined),
                  ),
                  title: Text(supplier.name),
                  subtitle: Text(
                    [
                      supplier.isRegular
                          ? 'Regular supplier'
                          : 'Non-regular supplier',
                      supplier.address ?? 'Address pending',
                      supplier.phone ?? 'Phone pending',
                      supplier.isApproved
                          ? 'Approved dry-bean seller'
                          : 'Dry-bean seller not approved',
                    ].join('\n'),
                  ),
                  trailing: adminId == null
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.fact_check_outlined),
                          tooltip: supplier.isApproved
                              ? 'Revoke seller approval'
                              : 'Approve seller',
                          onPressed: () =>
                              _changeApproval(context, supplier, adminId),
                        ),
                  onTap: adminId == null ? null : () => edit(supplier),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _changeApproval(
    BuildContext context,
    Supplier supplier,
    String adminId,
  ) async {
    final form = GlobalKey<FormState>();
    var note = '';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          supplier.isApproved
              ? 'Revoke seller approval'
              : 'Approve dry-bean seller',
        ),
        content: Form(
          key: form,
          child: TextFormField(
            decoration: InputDecoration(
              labelText: 'Reason for ${supplier.name}',
            ),
            maxLength: 500,
            onChanged: (value) => note = value.trim(),
            validator: (value) => note.isEmpty ? 'Enter a reason.' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.pop(context, true);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (accepted != true || !context.mounted) return;
    try {
      await widget.repository.setSellerApproval(
        supplier: supplier,
        approved: !supplier.isApproved,
        note: note,
        actorId: adminId,
      );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save seller approval: $error')),
        );
      }
    }
  }
}

class _ContactForm extends StatefulWidget {
  const _ContactForm(this.repository, this.supplier);
  final SuppliersRepository repository;
  final Supplier? supplier;

  @override
  State<_ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<_ContactForm> {
  final form = GlobalKey<FormState>();
  late final reference = widget.repository.suppliers.doc(widget.supplier?.id);
  late bool regular = widget.supplier?.isRegular ?? false;
  String name = '';
  String address = '';
  String phone = '';
  bool saving = false;

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    form.currentState!.save();
    setState(() => saving = true);
    try {
      if (widget.supplier == null) {
        await reference.set(
          Supplier(
            id: reference.id,
            name: name,
            address: address,
            phone: phone,
            isRegular: regular,
          ),
        );
      } else {
        await reference.update({
          'name': name,
          'address': address,
          'phone': phone,
          'isRegular': regular,
        });
      }
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save supplier. Please retry.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final supplier = widget.supplier;
    return Scaffold(
      appBar: AppBar(
        title: Text(supplier == null ? 'Add supplier' : 'Edit supplier'),
      ),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            DropdownButtonFormField<bool>(
              initialValue: regular,
              decoration: const InputDecoration(labelText: 'Supplier type'),
              items: const [
                DropdownMenuItem(value: true, child: Text('Regular supplier')),
                DropdownMenuItem(
                  value: false,
                  child: Text('Non-regular supplier'),
                ),
              ],
              onChanged: saving
                  ? null
                  : (value) => setState(() => regular = value!),
            ),
            for (final (label, initial, icon, setter) in [
              (
                'Supplier name',
                supplier?.name,
                Icons.person_outline,
                (String v) {
                  name = v;
                },
              ),
              (
                'Address',
                supplier?.address,
                Icons.place_outlined,
                (String v) {
                  address = v;
                },
              ),
              (
                'Contact number',
                supplier?.phone,
                Icons.phone_outlined,
                (String v) {
                  phone = v;
                },
              ),
            ]) ...[
              const SizedBox(height: 18),
              TextFormField(
                initialValue: initial,
                enabled: !saving,
                keyboardType: label == 'Contact number'
                    ? TextInputType.phone
                    : TextInputType.text,
                decoration: InputDecoration(
                  labelText: label,
                  prefixIcon: Icon(icon),
                ),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Enter $label' : null,
                onSaved: (value) => setter(value!.trim()),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'For dried-bean purchases, an administrator must approve this supplier after saving the contact.',
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: saving ? null : save,
              child: Text(saving ? 'Saving…' : 'Save supplier'),
            ),
          ],
        ),
      ),
    );
  }
}
