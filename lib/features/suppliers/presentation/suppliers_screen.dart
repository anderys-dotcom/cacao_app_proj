import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_services.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/app_spacing.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../core/weights.dart';
import '../../../data/quality_repository.dart';
import '../../../data/suppliers_repository.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/supplier.dart';
import '../../requisitions/presentation/requisition_assignment_screen.dart';
import 'new_inspection_screen.dart';
import 'supplier_contacts.dart';

class SuppliersScreen extends StatefulWidget {
  const SuppliersScreen({super.key, this.suppliers});

  /// Optional stream keeps the screen easy to exercise in widget tests.
  final Stream<List<Supplier>>? suppliers;

  @override
  State<SuppliersScreen> createState() => _SuppliersScreenState();
}

class _SuppliersScreenState extends State<SuppliersScreen> {
  late final repository = SuppliersRepository(FirebaseFirestore.instance);
  late final savedSuppliers = repository.watchSuppliers();

  void _openInspection(AppServices? services, {String? supplierId}) {
    if (services == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Supplier grading is unavailable.')),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => NewInspectionScreen(initialSupplierId: supplierId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = AppScope.maybeOf(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Supplier Quality'),
        actions: [
          IconButton(
            tooltip: 'Supplier contacts',
            icon: const Icon(Icons.contacts_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => SupplierContacts(repository),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: services == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openInspection(services),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Record inspection'),
            ),
      body: StreamBuilder<List<Supplier>>(
        stream: widget.suppliers ?? savedSuppliers,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return const Center(child: Text('Could not load suppliers.'));
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          final suppliers = snapshot.requireData
              .where((supplier) => supplier.id != SuppliersRepository.walkInId)
              .toList();
          if (suppliers.isEmpty) {
            return const Center(
              child: Text('Add your first supplier in Supplier contacts.'),
            );
          }

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              Text(
                'Tap a supplier to enter an inspection and calculate its grade.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              for (final supplier in suppliers) ...[
                _SupplierCard(
                  supplier: supplier,
                  onTap: () =>
                      _openInspection(services, supplierId: supplier.id),
                  onHistory: services == null
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => Scaffold(
                              appBar: AppBar(
                                title: Text('${supplier.name} inspections'),
                              ),
                              body: ListView(
                                padding: const EdgeInsets.all(AppSpacing.lg),
                                children: [
                                  _RecentInspections(
                                    stream: services.quality
                                        .watchRecentInspectionEntries(
                                          supplierId: supplier.id,
                                          limit: 50,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 10),
              ],
              if (services != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Recent inspections',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                _RecentInspections(
                  stream: services.quality.watchRecentInspectionEntries(),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SupplierCard extends StatelessWidget {
  const _SupplierCard({
    required this.supplier,
    required this.onTap,
    this.onHistory,
  });

  final Supplier supplier;
  final VoidCallback onTap;
  final VoidCallback? onHistory;

  @override
  Widget build(BuildContext context) {
    final grade = supplier.currentGrade;
    final gradeType = switch (grade) {
      SupplierGrade.a => StatusType.optimal,
      SupplierGrade.b => StatusType.attention,
      SupplierGrade.c || SupplierGrade.d => StatusType.alert,
      null => StatusType.neutral,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              const CircleAvatar(child: Icon(Icons.agriculture_outlined)),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      supplier.name,
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      [
                        supplier.isRegular
                            ? 'Regular supplier'
                            : 'Non-regular supplier',
                        ?supplier.address,
                        ?supplier.phone,
                      ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (supplier.defectRateBps case final bps?)
                      Text('${(bps / 100).toStringAsFixed(2)}% defects'),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              StatusBadge(
                label: grade == null
                    ? 'Not yet graded'
                    : 'Grade ${grade.wireValue}',
                type: gradeType,
              ),
              if (onHistory != null)
                IconButton(
                  tooltip: 'Inspection history',
                  onPressed: onHistory,
                  icon: const Icon(Icons.history),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecentInspections extends StatelessWidget {
  const _RecentInspections({required this.stream});

  final Stream<List<InspectionEntry>> stream;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<InspectionEntry>>(
    stream: stream,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Text('Could not load recent inspections.');
      }
      final entries = snapshot.data;
      if (entries == null) {
        return const Center(child: CircularProgressIndicator());
      }
      if (entries.isEmpty) return const Text('No inspections recorded yet.');
      return Column(
        children: [
          for (final entry in entries)
            Card(
              child: ListTile(
                title: Text(entry.inspection.supplierName),
                subtitle: Text(
                  '${entry.inspection.wetPickup != null
                      ? 'Wet-bean pickup · '
                      : entry.inspection.pickup == null
                      ? ''
                      : 'Dried-bean pickup · '}'
                  '${_formatDate(entry.inspection.inspectedAt.toDate())} Â· '
                  '${formatKg(entry.inspection.defectiveWeightG)} of '
                  '${formatKg(entry.inspection.totalWeightG)} kg defective '
                  '(${formatDefectPercent(entry.inspection.defectiveWeightG, entry.inspection.totalWeightG)})'
                  '${entry.pendingSync ? ' Â· Pending sync' : ''}',
                ),
                onTap: entry.inspection.pickupRequisitionId == null
                    ? null
                    : () {
                        Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => RequisitionAssignmentScreen(
                              entry.inspection.pickupRequisitionId!,
                              entry.inspection.pickupAssignmentId!,
                            ),
                          ),
                        );
                      },
                trailing: StatusBadge(
                  label: 'Grade ${entry.inspection.grade.wireValue}',
                  type: entry.inspection.grade == SupplierGrade.a
                      ? StatusType.optimal
                      : entry.inspection.grade == SupplierGrade.b
                      ? StatusType.attention
                      : StatusType.alert,
                ),
              ),
            ),
        ],
      );
    },
  );
}

String _formatDate(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';
