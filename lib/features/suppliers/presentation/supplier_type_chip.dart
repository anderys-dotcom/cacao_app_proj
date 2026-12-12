import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/record_ui.dart';
import '../../../models/supplier.dart';

class SupplierTypeChip extends StatelessWidget {
  const SupplierTypeChip(this.supplier, {super.key, this.compact = false});
  final Supplier supplier;
  final bool compact;

  @override
  Widget build(BuildContext context) => StatusChip(
    status: RecordStatus.purchased,
    labelOverride: supplier.isNonRegular
        ? compact ? 'Non-regular' : 'One-time/Occasional'
        : 'Regular',
    colorOverride: supplier.isNonRegular
        ? AppColors.warning
        : AppColors.primaryLight,
  );
}
