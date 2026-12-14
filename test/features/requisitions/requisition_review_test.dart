import 'dart:async';
import 'dart:typed_data';

import 'package:cacao_app_prototype/models/scan.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/requisition.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/core/theme/app_theme.dart';
import 'package:cacao_app_prototype/data/requisitions_repository.dart';
import 'package:cacao_app_prototype/features/requisitions/requisition_providers.dart';
import 'package:cacao_app_prototype/features/requisitions/scan_capture_service.dart';
import 'package:cacao_app_prototype/features/requisitions/presentation/requisition_review_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List jpeg(int length) {
  final bytes = Uint8List(length);
  bytes[0] = 255;
  bytes[1] = 216;
  bytes[length - 2] = 255;
  bytes[length - 1] = 217;
  return bytes;
}

void main() {
  test('approval pages stay within the per-page and batch limits', () {
    expect(Scan.payloadError([jpeg(400000)], 'Manager', ''), isNull);
    expect(
      Scan.payloadError([jpeg(400001)], 'Manager', ''),
      contains('page 1'),
    );
    expect(
      Scan.payloadError(List.generate(18, (_) => jpeg(400000)), 'Manager', ''),
      contains('one review batch'),
    );
    expect(Scan.payloadError([], 'Manager', ''), isNull);
  });
  testWidgets(
    'approval requires a scan on a narrow phone with the keyboard open',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final actor = AppUser(
        uid: 'manager',
        name: 'Manager',
        username: 'manager',
        email: 'manager@example.test',
        role: UserRole.manager,
        createdAt: Timestamp.now(),
      );
      final requisition = Requisition(
        id: 'req',
        requisitionNo: 'REQ-TEST',
        triggerType: RequisitionTriggerType.urgentRequest,
        preparedBy: 'officer',
        preparedByName: 'Officer',
        status: RequisitionStatus.submitted,
        notes: '',
        createdAt: Timestamp.now(),
        revision: 2,
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            staffProvider.overrideWith((_) => Stream.value(actor)),
            captureProvider.overrideWith((_) => _EmptyCapture()),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Consumer(
              builder: (context, ref, _) => ref.watch(staffProvider).hasValue
                  ? RequisitionReviewScreen(requisition)
                  : const Scaffold(body: CircularProgressIndicator()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Decision *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approved').last);
      await tester.pumpAndSettle();
      final manager = find.widgetWithText(TextFormField, 'Manager’s name *');
      await tester.enterText(manager, 'Maria Reyes');
      await tester.showKeyboard(manager);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Record decision'));
      await tester.tap(find.text('Record decision'));
      await tester.pumpAndSettle();
      expect(
        find.text('Attach the manager’s signed decision page.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('committed decision closes once even if local cleanup fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final actor = AppUser(
      uid: 'officer',
      name: 'Officer',
      username: 'officer',
      email: 'officer@example.test',
      role: UserRole.procurementOfficer,
      createdAt: Timestamp.now(),
    );
    final header = Requisition(
      id: 'req',
      requisitionNo: 'REQ-TEST',
      triggerType: RequisitionTriggerType.urgentRequest,
      preparedBy: 'officer',
      preparedByName: 'Officer',
      status: RequisitionStatus.submitted,
      notes: '',
      createdAt: Timestamp.now(),
      revision: 2,
    );
    final repo = _DecisionRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(actor)),
          entryProvider('req').overrideWith(
            (_) => Stream.value((requisition: header, pending: false)),
          ),
          captureProvider.overrideWith((_) => _SignedCapture()),
          requisitionsProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Consumer(
            builder: (context, ref, _) => ref.watch(staffProvider).hasValue
                ? Scaffold(
                    body: TextButton(
                      onPressed: () => Navigator.push<bool>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => RequisitionReviewScreen(header),
                        ),
                      ),
                      child: const Text('Open review'),
                    ),
                  )
                : const Scaffold(body: CircularProgressIndicator()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.arrow_upward), findsNothing);
    expect(
      tester.getTopLeft(find.text('Retake')).dy,
      tester.getTopLeft(find.text('Remove')).dy,
    );
    await tester.ensureVisible(find.text('Record decision'));
    await tester.tap(find.text('Record decision'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record decision').last);
    await tester.pump();
    expect(repo.calls, 1);
    expect(
      tester
          .widget<ElevatedButton>(
            find.widgetWithText(ElevatedButton, 'Record decision'),
          )
          .onPressed,
      isNull,
    );
    repo.pending.complete();
    await tester.pumpAndSettle();
    expect(find.text('Open review'), findsOneWidget);
    expect(find.textContaining('Could not record the decision'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

class _EmptyCapture extends ScanCaptureService {
  @override
  Future<({ReviewFormData? draft, String? error})> restore(
    String origin,
  ) async => (draft: null, error: null);
}

class _SignedCapture extends ScanCaptureService {
  @override
  Future<({ReviewFormData? draft, String? error})> restore(
    String origin,
  ) async => (
    draft: ReviewFormData(
      decision: ReviewDecision.approved,
      name: 'Maria Reyes',
      date: DateTime(2026, 12, 14),
      pages: [jpeg(400)],
    ),
    error: null,
  );

  @override
  Future<void> discard(String origin) async =>
      throw StateError('cleanup failure');
}

class _DecisionRepository extends Fake implements RequisitionsRepository {
  final pending = Completer<void>();
  int calls = 0;

  @override
  Future<void> recordDecision(
    Requisition header,
    AppUser actor, {
    required ReviewDecision decision,
    required String reviewerName,
    required DateTime decidedAt,
    required String remarks,
    required List<Uint8List> pages,
  }) {
    calls++;
    return pending.future;
  }
}
