import 'package:flutter_test/flutter_test.dart';
import 'package:cacao_app_prototype/features/suppliers/supplier_validation.dart';
import 'package:cacao_app_prototype/models/supplier.dart';
import 'package:cacao_app_prototype/models/requisition_assignment.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

void main() {
  test('supplier names are trimmed and limited to 2–80 characters', () {
    expect(validateSupplierName(' A '), isNotNull);
    expect(validateSupplierName(' Amihan Farm '), isNull);
    expect(validateSupplierName(List.filled(81, 'a').join()), isNotNull);
  });

  test('only supported Philippine phone formats are accepted', () {
    expect(validateSupplierPhone(''), isNull);
    expect(validateSupplierPhone('09123456789'), isNull);
    expect(validateSupplierPhone('+639123456789'), isNull);
    expect(validateSupplierPhone('9123456789'), isNotNull);
  });

  test('duplicate check ignores case and repeated whitespace', () {
    const supplier = Supplier(id: 'one', name: 'Amihan Farm', isRegular: true);
    expect(duplicateSupplier([supplier], ' amihan   FARM '), supplier);
    expect(duplicateSupplier([supplier], 'amihan farm', excludingId: 'one'), isNull);
  });

  test('missing supplier type and active state use legacy defaults', () {
    const supplier = Supplier(id: 'legacy', name: 'Legacy', isRegular: false);
    expect(supplier.supplierType, 'regular');
    expect(supplier.isActive, isTrue);
  });

  test('new dry assignment writes no supplier fields', () {
    final assignment = RequisitionAssignment(
      id: 'a', consolidatorId: 'c', consolidatorName: 'Buyer',
      supplierId: '', supplierName: '', assignedAt: Timestamp.now(),
      status: AssignmentStatus.assigned, dryLineId: 'line', dryItemId: 'beans',
    );
    final fields = assignment.toFirestore();
    expect(fields.containsKey('supplierId'), isFalse);
    expect(fields.containsKey('supplierName'), isFalse);
  });
}
