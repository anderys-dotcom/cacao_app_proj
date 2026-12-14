import 'dart:async';

import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_list_screen.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _ListRepository extends Fake implements RequisitionsRepository {
  final requests = <RequisitionStatus?>[];
  final firstDraft = StreamController<List<RequisitionEntry>>();
  final draft = Requisition(
    id: 'draft',
    requisitionNo: 'REQ-EXAMPLE',
    triggerType: RequisitionTriggerType.weeklySchedule,
    preparedBy: 'buyer',
    preparedByName: 'Buyer',
    status: RequisitionStatus.draft,
    notes: '',
    createdAt: Timestamp.fromDate(DateTime.utc(2026)),
  );

  @override
  Stream<List<RequisitionEntry>> watchList(RequisitionStatus? status) {
    final firstDraftRequest =
        status == RequisitionStatus.draft && !requests.contains(status);
    requests.add(status);
    if (firstDraftRequest) return firstDraft.stream;
    return Stream.value([
      if (status == null || status == draft.status)
        (requisition: draft, pending: false),
    ]);
  }
}

void main() {
  testWidgets('a failed status filter shows an error until manually retried', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _ListRepository();
    addTearDown(repo.firstDraft.close);
    final admin = AppUser(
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
          staffProvider.overrideWith((_) => Stream.value(admin)),
          requisitionsProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const RequisitionListScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(repo.draft.requisitionNo), findsOneWidget);

    Future<void> selectStatus(String label) async {
      await tester.ensureVisible(find.textContaining(label).first);
      await tester.tap(find.textContaining(label).first);
      await tester.pump();
    }

    await selectStatus('Draft');
    expect(repo.requests, contains(RequisitionStatus.draft));
    repo.firstDraft.addError(
      FirebaseException(
        plugin: 'cloud_firestore',
        code: 'failed-precondition',
        message: 'The query requires an index.',
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('check the requisition index'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(repo.requests, contains(RequisitionStatus.draft));

    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(
      repo.requests.where((e) => e == RequisitionStatus.draft).length,
      greaterThanOrEqualTo(2),
    );
    expect(find.text(repo.draft.requisitionNo), findsOneWidget);
    expect(find.text('Try again'), findsNothing);

    await selectStatus('Approved');
    await tester.pumpAndSettle();
    expect(repo.requests, contains(RequisitionStatus.approved));
    expect(find.text('No approved requests yet'), findsOneWidget);
    expect(find.text(repo.draft.requisitionNo), findsNothing);
  });
}
