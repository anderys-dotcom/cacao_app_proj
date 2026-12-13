import 'dart:async';

import 'package:cacao_app_prototype/core/app_providers.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/core/widgets/app_feedback.dart';
import 'package:cacao_app_prototype/data/alerts_repository.dart';
import 'package:cacao_app_prototype/features/alerts/presentation/alerts_screen.dart';
import 'package:cacao_app_prototype/models/app_alert.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeAlertsRepository extends Fake implements AlertsRepository {
  final controller = StreamController<List<AppAlert>>.broadcast();
  final List<String> markedRead = [];
  final List<String> deleted = [];
  String? markedAllUserId;

  @override
  Stream<List<AppAlert>> watchAlerts(String userId, {int limit = 50}) =>
      controller.stream;

  @override
  Future<void> markAsRead(String alertId) async {
    markedRead.add(alertId);
  }

  @override
  Future<void> markAllAsRead(String userId) async {
    markedAllUserId = userId;
  }

  @override
  Future<void> deleteAlert(String alertId) async {
    deleted.add(alertId);
  }
}

void main() {
  final staff = AppUser(
    uid: 'u1',
    name: 'Maria',
    username: 'maria',
    email: 'maria@coop.test',
    role: UserRole.procurementOfficer,
    createdAt: Timestamp.now(),
    notificationPreferences: const NotificationPreferences(quality: false),
  );

  testWidgets('AlertsView handles loading, empty, error, filtering, and actions', (
    tester,
  ) async {
    final repo = _FakeAlertsRepository();
    addTearDown(repo.controller.close);
    AppAlert? navigatedTo;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          alertsRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
          scaffoldMessengerKey: appMessenger,
          home: Scaffold(
            body: AlertsView(
              onNavigateToAlert: (_, alert) async {
                navigatedTo = alert;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Loading alerts…'), findsOneWidget);

    // Empty state
    repo.controller.add(const []);
    await tester.pumpAndSettle();
    expect(find.text('No alerts yet'), findsOneWidget);

    // Populated list: quality alert should be filtered out by preferences
    final now = DateTime.now();
    repo.controller.add([
      AppAlert(
        id: 'a1',
        userId: 'u1',
        type: AlertType.requisition,
        title: 'Requisition approved',
        message: 'REQ-001 was approved.',
        targetType: 'requisition',
        targetId: 'REQ-001',
        isRead: false,
        createdAt: Timestamp.fromDate(now.subtract(const Duration(minutes: 5))),
      ),
      AppAlert(
        id: 'a2',
        userId: 'u1',
        type: AlertType.lowStock,
        title: 'Low stock: Beans',
        message: '5 kg remaining',
        targetType: 'inventoryItem',
        targetId: 'beans',
        isRead: true,
        createdAt: Timestamp.fromDate(now.subtract(const Duration(hours: 2))),
      ),
      AppAlert(
        id: 'a3',
        userId: 'u1',
        type: AlertType.quality,
        title: 'Muted quality alert',
        message: 'Should be hidden by preference',
        isRead: false,
        createdAt: Timestamp.fromDate(now),
      ),
    ]);
    await tester.pumpAndSettle();

    expect(find.text('1 unread alert'), findsOneWidget);
    expect(find.text('Requisition approved'), findsOneWidget);
    expect(find.text('Low stock: Beans'), findsOneWidget);
    expect(find.text('Muted quality alert'), findsNothing);

    // Tap unread alert -> marks read & navigates
    await tester.tap(find.text('Requisition approved'));
    await tester.pumpAndSettle();
    expect(repo.markedRead, ['a1']);
    expect(navigatedTo?.id, 'a1');

    // Mark all read
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    expect(repo.markedAllUserId, 'u1');

    // Dismiss button
    await tester.tap(find.byTooltip('Dismiss').first);
    await tester.pumpAndSettle();
    expect(repo.deleted, ['a1']);
  });

  testWidgets('AlertsView shows error state with retry', (tester) async {
    final repo = _FakeAlertsRepository();
    addTearDown(repo.controller.close);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          alertsRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: AlertsScreen()),
      ),
    );
    await tester.pump();
    repo.controller.addError(Exception('network'));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Could not load alerts'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
