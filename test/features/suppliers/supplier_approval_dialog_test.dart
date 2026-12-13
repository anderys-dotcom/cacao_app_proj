import 'package:cacao_app_prototype/features/suppliers/presentation/supplier_management_screen.dart';
import 'package:cacao_app_prototype/models/supplier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('seller approval requires a reason and closes without a widget error',
      (tester) async {
    const supplier = Supplier(id: 'farm', name: 'Farm', isRegular: true);
    String? savedReason;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () async {
          savedReason = await promptSupplierApprovalReason(context, supplier);
        },
        child: const Text('Open approval'),
      ))),
    ));
    await tester.tap(find.text('Open approval'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a reason.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '  Verified seller  ');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(savedReason, 'Verified seller');
    expect(find.text('Approve dry-bean seller'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
