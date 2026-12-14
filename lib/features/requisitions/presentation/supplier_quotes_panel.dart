import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_spacing.dart';
import '../../../core/staff_session.dart';
import '../../../core/weights.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../models/assignment_receipt.dart';
import '../../../models/firestore_enums.dart';
import '../../../models/requisition_assignment.dart';
import '../../../models/supplier.dart';
import '../../../models/supplier_quote.dart';
import '../dry_payment.dart';
import '../requisition_providers.dart';
import '../requisition_values.dart';

final _quotesProvider = StreamProvider.autoDispose
    .family<List<SupplierQuote>, ({String id, String assignmentId})>(
      (ref, key) =>
          ref.watch(requisitionsProvider).watchQuotes(key.id, key.assignmentId),
    );

String? _requiredText(String? value, int limit) =>
    (value ?? '').trim().isEmpty || value!.trim().length > limit
    ? 'Enter between 1 and $limit characters.'
    : null;

class SupplierQuotesPanel extends ConsumerStatefulWidget {
  const SupplierQuotesPanel({
    required this.requisitionId,
    required this.assignment,
    this.requestedQuantityG,
    super.key,
  });

  final String requisitionId;
  final RequisitionAssignment assignment;
  final int? requestedQuantityG;

  @override
  ConsumerState<SupplierQuotesPanel> createState() =>
      _SupplierQuotesPanelState();
}

class _SupplierQuotesPanelState extends ConsumerState<SupplierQuotesPanel> {
  bool busy = false;

  Future<void> editQuote(
    QuoteStatus action,
    List<Supplier> sellers, [
    SupplierQuote? quote,
  ]) async {
    final actor = ref.read(staffProvider).value;
    if (actor == null || busy) return;
    final a = widget.assignment;
    final entering = action == QuoteStatus.requested;
    final declining = action == QuoteStatus.declined;
    final form = GlobalKey<FormState>();
    var selected = sellers.where((s) => s.id == a.supplierId).firstOrNull;
    var quantity = quote?.quantityG ?? widget.requestedQuantityG;
    var price = quote?.pricePerKg;
    var remarks = '';
    setState(() => busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(switch (action) {
            QuoteStatus.requested => 'Record quote request',
            QuoteStatus.agreed => 'Agree quote',
            QuoteStatus.declined => 'Decline quote',
          }),
          content: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (entering)
                    DropdownButtonFormField<Supplier>(
                      initialValue: selected,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Approved seller',
                      ),
                      items: [
                        for (final seller in sellers)
                          DropdownMenuItem(
                            value: seller,
                            child: Text(seller.name),
                          ),
                      ],
                      onChanged: (value) => selected = value,
                      validator: (value) =>
                          value == null ? 'Select an approved seller.' : null,
                    )
                  else
                    Text(quote!.supplierName),
                  if (!declining) ...[
                    TextFormField(
                      initialValue: quantity == null ? '' : formatKg(quantity!),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: entering
                            ? 'Requested weight (kg)'
                            : 'Agreed weight (kg)',
                      ),
                      validator: (value) {
                        final grams = parseKgToGrams(value) ?? 0;
                        return grams > 0 && grams <= maxReceiptQuantity
                            ? null
                            : 'Enter a positive weight in kg.';
                      },
                      onSaved: (value) => quantity = parseKgToGrams(value),
                    ),
                    TextFormField(
                      initialValue: price == null ? '' : decimalPesos(price!),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: entering
                            ? 'Offered price per kg (optional)'
                            : 'Agreed price per kg',
                        prefixText: '₱',
                      ),
                      validator: (value) {
                        if (entering && (value ?? '').trim().isEmpty) {
                          return null;
                        }
                        final cents = parseCentavos(value ?? '') ?? 0;
                        return cents > 0 && cents <= maxReceiptPriceCentavos
                            ? null
                            : 'Enter a positive price per kg.';
                      },
                      onSaved: (value) => price = parseCentavos(value ?? ''),
                    ),
                  ],
                  TextFormField(
                    decoration: InputDecoration(
                      labelText: switch (action) {
                        QuoteStatus.requested => 'Notes (optional)',
                        QuoteStatus.agreed => 'Signed quote reference',
                        QuoteStatus.declined => 'Reason for declining',
                      },
                    ),
                    validator: (value) => entering
                        ? ((value ?? '').trim().length > 500
                              ? 'Use at most 500 characters.'
                              : null)
                        : _requiredText(value, declining ? 500 : 120),
                    onSaved: (value) => remarks = value?.trim() ?? '',
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) {
                  form.currentState!.save();
                  Navigator.pop(context, true);
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final repo = ref.read(requisitionsProvider);
      final id = widget.requisitionId;
      await switch (action) {
        QuoteStatus.requested => repo.requestQuote(
          id,
          a,
          selected!,
          actor,
          quantityG: quantity!,
          pricePerKg: price,
          notes: remarks,
        ),
        QuoteStatus.agreed => repo.agreeQuote(
          id,
          a,
          quote!,
          quantityG: quantity!,
          pricePerKg: price!,
          agreementReference: remarks,
        ),
        QuoteStatus.declined => repo.declineQuote(id, a, quote!, remarks),
      };
      if (mounted) appMessage('Quote saved.');
    } catch (_) {
      if (mounted) {
        appMessage('Could not save the quote. Try again.', context: context);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.assignment;
    final partners = ref.watch(partnersProvider);
    final sellers =
        partners.value?.suppliers
            .where((s) => s.isApproved && s.isActive)
            .toList() ??
        <Supplier>[];
    final key = (id: widget.requisitionId, assignmentId: a.id);
    final quotes = ref.watch(_quotesProvider(key));
    final open =
        a.status == AssignmentStatus.assigned && a.agreedQuoteId == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Dried-bean quotes',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (open)
          OutlinedButton(
            onPressed: busy || sellers.isEmpty
                ? null
                : () => editQuote(QuoteStatus.requested, sellers),
            child: const Text('Record quote request'),
          ),
        if (open && partners.hasValue && sellers.isEmpty)
          const Text('Ask an administrator to approve a dried-bean seller.'),
        if (partners.hasError)
          TextButton(
            onPressed: () => ref.invalidate(partnersProvider),
            child: const Text('Reload sellers'),
          ),
        quotes.when(
          loading: () =>
              const AppAsyncState('Loading supplier quotes…', loading: true),
          error: (_, _) => AppAsyncState(
            'Could not load quotes. Try again.',
            retry: () => ref.invalidate(_quotesProvider(key)),
          ),
          data: (list) => Column(
            children: [
              for (final quote in list)
                Card(
                  child: Padding(
                    padding: AppSpacing.inset,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '${quote.supplierName} · ${switch (quote.status) {
                            QuoteStatus.requested => 'Requested',
                            QuoteStatus.agreed => 'Agreed',
                            QuoteStatus.declined => 'Declined',
                          }}',
                        ),
                        Text(
                          '${formatKg(quote.quantityG)} kg · ${quote.pricePerKg == null ? 'Awaiting price' : priceLabel(quote.pricePerKg!, 'kg')}',
                        ),
                        if (quote.notes.isNotEmpty) Text(quote.notes),
                        if (quote.declineReason case final reason?)
                          Text('Decline reason: $reason'),
                        if (quote.agreementReference case final reference?)
                          Text('Signed quote: $reference'),
                        if (open && quote.status == QuoteStatus.requested)
                          Wrap(
                            children: [
                              TextButton(
                                onPressed:
                                    busy ||
                                        !sellers.any(
                                          (s) => s.id == quote.supplierId,
                                        )
                                    ? null
                                    : () => editQuote(
                                        QuoteStatus.agreed,
                                        sellers,
                                        quote,
                                      ),
                                child: const Text('Agree quote'),
                              ),
                              TextButton(
                                onPressed: busy
                                    ? null
                                    : () => editQuote(
                                        QuoteStatus.declined,
                                        sellers,
                                        quote,
                                      ),
                                child: const Text('Decline quote'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        AppSpacing.gap,
      ],
    );
  }
}

class DryQuoteReceiptForm extends ConsumerStatefulWidget {
  const DryQuoteReceiptForm({
    required this.requisitionId,
    required this.assignment,
    required this.canRecord,
    super.key,
  });

  final String requisitionId;
  final RequisitionAssignment assignment;
  final bool canRecord;

  @override
  ConsumerState<DryQuoteReceiptForm> createState() =>
      _DryQuoteReceiptFormState();
}

class _DryQuoteReceiptFormState extends ConsumerState<DryQuoteReceiptForm> {
  final form = GlobalKey<FormState>();
  String receiptNo = '';
  bool saving = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.assignment;
    if (a.receiptIds?.isNotEmpty == true && a.dryPaymentInspectionId == null) {
      return const SizedBox.shrink();
    }
    final key = (id: widget.requisitionId, assignmentId: a.id);
    final history = ref.watch(pickupInspectionsProvider(key));
    final catalog = ref.watch(catalogProvider);
    final item = catalog.value?.items
        .where((item) => item.id == a.dryItemId && item.isDriedBeans)
        .firstOrNull;
    final actor = ref.watch(staffProvider).value;
    final payment = DryPayment.fromHistory(
      widget.requisitionId,
      a,
      history.value ?? [],
    );
    final canSave =
        widget.canRecord &&
        a.dryPaymentInspectionId == null &&
        a.receiptIds?.isEmpty == true &&
        payment != null &&
        !payment.replacementPending &&
        payment.amount <= BigInt.from(maxCashCentavos);
    return Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Dried-bean payment',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (a.agreedPricePerKg case final price?)
            Text('Agreed price ${priceLabel(price, 'kg')}'),
          if (payment == null)
            if (history.isLoading)
              const AppAsyncState('Loading pickup inspections.', loading: true)
            else if (history.hasError)
              AppAsyncState(
                'Could not load pickup inspections.',
                retry: () => ref.invalidate(pickupInspectionsProvider(key)),
              )
            else
              Text(
                a.latestPickupInspectionId == null
                    ? 'Record pickup quality inspection before payment.'
                    : 'The pickup inspection history is incomplete.',
              ),
          if (payment != null) ...[
            Text('Accepted weight ${formatKg(payment.acceptedWeightG)} kg'),
            if (payment.payableWeightG != payment.acceptedWeightG)
              Text(
                'Payable weight ${formatKg(payment.payableWeightG)} kg under the agreed quote',
              ),
            if (payment.replacementPending)
              const Text('Re-inspect the requested replacement before payment.')
            else
              Text(
                a.dryPaymentInspectionId == null
                    ? 'Amount payable ${amountPesos(payment.amount)}'
                    : 'Recorded payment ${amountPesos(payment.amount)}',
              ),
            if (payment.amount > BigInt.from(maxCashCentavos))
              const Text(
                'The calculated amount is above the supported receipt total.',
              ),
          ],
          if (canSave && payment.payableWeightG > 0 && item == null)
            AppAsyncState(
              'Dried-bean item unavailable.',
              retry: () => ref.invalidate(catalogProvider),
            ),
          if (canSave && payment.payableWeightG > 0)
            TextFormField(
              decoration: const InputDecoration(labelText: 'Receipt number'),
              validator: (value) => _requiredText(value, 120),
              onSaved: (value) => receiptNo = value!.trim(),
            ),
          AppSpacing.gap,
          if (canSave)
            ElevatedButton(
              onPressed:
                  saving ||
                      actor == null ||
                      (payment.payableWeightG > 0 && item == null)
                  ? null
                  : () async {
                      final repo = ref.read(requisitionsProvider);
                      setState(() => saving = true);
                      try {
                        if (payment.payableWeightG == 0) {
                          await repo.closeDryPurchaseWithoutPayment(
                            widget.requisitionId,
                            a,
                            actor,
                            payment.inspectionId,
                          );
                        } else {
                          if (!form.currentState!.validate()) return;
                          form.currentState!.save();
                          await repo.addReceipts(
                            widget.requisitionId,
                            a,
                            actor: actor,
                            receiptNo: receiptNo,
                            pickupInspectionId: payment.inspectionId,
                            lines: [
                              AssignmentReceipt(
                                id: '',
                                receiptNo: receiptNo,
                                itemId: item!.id,
                                itemName: item.name,
                                quantity: payment.payableWeightG,
                                unitPrice: payment.unitPrice,
                                pricingUnit: 'kg',
                              ),
                            ],
                          );
                        }
                        if (mounted) {
                          ref.invalidate(receiptsProvider(key));
                          appMessage(
                            payment.payableWeightG == 0
                                ? 'Closed without payment.'
                                : 'Purchase receipt saved. Record the physical arrival in Receiving after purchasing is marked done.',
                          );
                        }
                      } catch (_) {
                        if (context.mounted) {
                          appMessage(
                            'Could not save the receipt. Try again.',
                            context: context,
                          );
                        }
                      } finally {
                        if (mounted) setState(() => saving = false);
                      }
                    },
              child: Text(
                payment.payableWeightG == 0
                    ? 'Close without payment'
                    : 'Save purchase receipt',
              ),
            ),
        ],
      ),
    );
  }
}
