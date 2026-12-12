import '../../models/supplier.dart';

String normalizedSupplierName(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String? validateSupplierName(String value) {
  final name = value.trim();
  if (name.length < 2 || name.length > 80) {
    return 'Enter a name with 2 to 80 characters.';
  }
  return null;
}

String? validateSupplierPhone(String value) {
  final phone = value.trim();
  if (phone.isEmpty || RegExp(r'^(09\d{9}|\+639\d{9})$').hasMatch(phone)) {
    return null;
  }
  return 'Use 09XXXXXXXXX or +639XXXXXXXXX.';
}

Supplier? duplicateSupplier(
  Iterable<Supplier> suppliers,
  String name, {
  String? excludingId,
}) {
  final key = normalizedSupplierName(name);
  for (final supplier in suppliers) {
    if (supplier.id != excludingId &&
        normalizedSupplierName(supplier.name) == key) {
      return supplier;
    }
  }
  return null;
}
