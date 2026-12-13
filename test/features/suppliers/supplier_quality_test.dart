import 'dart:async';

import 'package:cacao_app_prototype/features/suppliers/presentation/suppliers_screen.dart';
import 'package:cacao_app_prototype/models/supplier.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('saved supplier appears in Supplier Quality', (tester) async {
    final suppliers = StreamController<List<Supplier>>();
    addTearDown(suppliers.close);
    await tester.pumpWidget(MaterialApp(
      home: SuppliersScreen(suppliers: suppliers.stream),
    ));

    suppliers.add([]);
    await tester.pump();
    expect(find.text('Add your first supplier in Supplier contacts.'), findsOneWidget);

    suppliers.add(const [
      Supplier(id: 'farm', name: 'Reyes Farm', isRegular: false),
    ]);
    await tester.pump();
    expect(find.text('Reyes Farm'), findsOneWidget);
    expect(find.text('Not yet graded'), findsOneWidget);
  });
}
