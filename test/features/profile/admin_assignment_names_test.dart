import 'package:cacao_app_prototype/features/profile/presentation/manage_assignment_names_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final cashier in [false, true]) {
    testWidgets(
      'saving ${cashier ? 'cashier' : 'consolidator'} closes without a widget assertion',
      (tester) async {
        String? savedName;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => AssignmentNameDialog(
                      cashier: cashier,
                      id: null,
                      initialName: null,
                      active: true,
                      onSave: (name, _) async {
                        savedName = name;
                      },
                    ),
                  ),
                  child: const Text('Add name'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Add name'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, 'Maria Santos');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
        expect(savedName, 'Maria Santos');
        expect(find.byType(AssignmentNameDialog), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
