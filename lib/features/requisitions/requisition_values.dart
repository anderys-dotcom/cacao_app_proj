import '../../models/firestore_enums.dart';
import '../../models/requisition_item.dart';
import '../../models/assignment_receipt.dart';
import '../../core/weights.dart';

// Limit each receipt save to stay inside the Firestore rules read budget.
const maxReceiptLinesPerSave = 3;
const maxLegacyReceiptLinesForCashCheck = 5;
const maxCashCentavos = 1000000000000;
const maxReceiptQuantity = 100000000;
const maxReceiptPriceCentavos = 100000000;

const wetBeansItemId = 'wet_cacao_beans_purchase';
const wetBeansName = 'Wet cacao beans';

BigInt pricedAmount(int quantity, int priceCentavos, String? pricingUnit) {
  final product = BigInt.from(quantity) * BigInt.from(priceCentavos);
  return pricingUnit == 'kg'
      ? (product + BigInt.from(500)) ~/ BigInt.from(1000)
      : product;
}

String quantityLabel(int quantity, String? pricingUnit) => pricingUnit == 'kg'
    ? '${formatKg(quantity)} kg'
    : '$quantity ${pricingUnit == 'pcs' ? 'pcs' : 'g'}';

String priceLabel(int price, String? pricingUnit) =>
    '${pesos(price)}/${pricingUnit ?? 'unit'}';

String triggerLabel(RequisitionTriggerType trigger) => switch (trigger) {
  RequisitionTriggerType.lowStockAlert => 'Low stock alert',
  RequisitionTriggerType.urgentRequest => 'Urgent request',
  RequisitionTriggerType.leanSeasonStockpile => 'Lean season stockpile',
  RequisitionTriggerType.weeklySchedule => 'Weekly schedule',
};

String dateLabel(DateTime day) =>
    '${day.year}-${twoDigits(day.month)}-${twoDigits(day.day)}';
String twoDigits(int number) => number.toString().padLeft(2, '0');

int? parseCentavos(String value) {
  final parts = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value.trim());
  if (parts == null) return null;
  return int.tryParse('${parts[1]}${(parts[2] ?? '').padRight(2, '0')}');
}

String decimalPesos(int centavos) =>
    '${_groupDigits((centavos ~/ 100).toString())}.${twoDigits(centavos % 100)}';
String pesos(int centavos) => '₱${decimalPesos(centavos)}';
String _groupDigits(String digits) =>
    digits.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (match) => ',');
BigInt lineAmount(RequisitionItem line) => pricedAmount(
  line.quantityRequested,
  line.estimatedUnitPrice,
  line.pricingUnit,
);
String amountPesos(BigInt cents) {
  final hundred = BigInt.from(100);
  return '₱${_groupDigits((cents ~/ hundred).toString())}.${twoDigits((cents % hundred).toInt())}';
}

BigInt receiptAmount(AssignmentReceipt line) =>
    pricedAmount(line.quantity, line.unitPrice, line.pricingUnit);
BigInt receiptTotal(Iterable<AssignmentReceipt> lines) =>
    lines.fold(BigInt.zero, (total, line) => total + receiptAmount(line));
BigInt cashDifference(
  int amountIssued,
  Iterable<AssignmentReceipt> lines,
  int amountReturned,
) =>
    BigInt.from(amountIssued) -
    receiptTotal(lines) -
    BigInt.from(amountReturned);
String signedAmountPesos(BigInt cents) =>
    cents < BigInt.zero ? '-${amountPesos(-cents)}' : amountPesos(cents);
