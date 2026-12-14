import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_detail_screen.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('draft shows its details, next step and empty linked records', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final header = Requisition(
      id: 'request',
      requisitionNo: 'REQ-EXAMPLE',
      triggerType: RequisitionTriggerType.weeklySchedule,
      preparedBy: 'buyer',
      preparedByName: 'Buyer',
      status: RequisitionStatus.draft,
      notes: 'Weekly order',
      createdAt: Timestamp.fromDate(DateTime.utc(2026, 12, 10)),
    );
    final staff = AppUser(
      uid: 'admin',
      name: 'Admin',
      username: 'admin',
      email: 'admin@example.test',
      role: UserRole.admin,
      createdAt: Timestamp.now(),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          entryProvider('request').overrideWith(
            (_) => Stream.value((requisition: header, pending: false)),
          ),
          detailProvider('request')
              .overrideWith((_) async => SavedRequisition(header, [])),
          reviewsPageProvider((id: 'request', after: null))
              .overrideWith((_) => Stream.value([])),
          requisitionActivityProvider('request')
              .overrideWith((_) => Stream.value([])),
          requisitionAlertsProvider('request')
              .overrideWith((_) => Stream.value([])),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const RequisitionDetailScreen('request'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('REQ-EXAMPLE'), findsOneWidget);
    expect(find.textContaining('Next: check the items'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Weekly order'), 150);
    await tester.scrollUntilVisible(find.text('History'), 250);
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('No linked stockpile alert.'), findsNothing);
    await tester.scrollUntilVisible(find.text('No activity recorded.'), 250);
    expect(find.text('No activity recorded.'), findsOneWidget);
  });
}
