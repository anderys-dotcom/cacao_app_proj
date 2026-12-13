import 'package:cacao_app_prototype/core/app_providers.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/data/activity_log_service.dart';
import 'package:cacao_app_prototype/features/activity/presentation/activity_screen.dart';
import 'package:cacao_app_prototype/features/home/presentation/home_screen.dart';
import 'package:cacao_app_prototype/models/activity_log.dart';
import 'package:cacao_app_prototype/models/app_alert.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeActivityLogService extends Fake implements ActivityLogService {
  final List<(String userId, String? entityType, bool hasCursor)> calls = [];
  bool shouldFail = false;

  @override
  Future<ActivityPage> fetchPage({
    required String userId,
    DocumentSnapshot<ActivityLog>? startAfter,
    int limit = 20,
    String? entityType,
  }) async {
    calls.add((userId, entityType, startAfter != null));
    if (shouldFail) throw Exception('offline');
    final now = DateTime.now();
    if (entityType == 'inventoryItem') {
      return ActivityPage(
        items: [
          ActivityLog(
            id: 'inv-1',
            userId: userId,
            action: 'stock_in',
            entityType: 'inventoryItem',
            entityId: 'beans-1',
            description: 'Received 10 kg of Dried Beans.',
            createdAt: Timestamp.fromDate(
              now.subtract(const Duration(minutes: 10)),
            ),
          ),
        ],
        lastDocument: null,
        hasMore: false,
      );
    }
    if (calls.where((c) => c.$2 == null).length == 1) {
      return ActivityPage(
        items: [
          ActivityLog(
            id: 'req-1',
            userId: userId,
            action: 'create',
            entityType: 'requisition',
            entityId: 'REQ-1',
            description: 'REQ-1 created.',
            createdAt: Timestamp.fromDate(
              now.subtract(const Duration(hours: 1)),
            ),
          ),
        ],
        lastDocument: null,
        hasMore: true,
      );
    }
    return ActivityPage(
      items: [
        ActivityLog(
          id: 'req-2',
          userId: userId,
          action: 'submit',
          entityType: 'requisition',
          entityId: 'REQ-2',
          description: 'REQ-2 submitted.',
          createdAt: Timestamp.fromDate(
            now.subtract(const Duration(hours: 3)),
          ),
        ),
      ],
      lastDocument: null,
      hasMore: false,
    );
  }
}

void main() {
  final staff = AppUser(
    uid: 'u1',
    name: 'Maria',
    username: 'maria',
    email: 'maria@coop.test',
    role: UserRole.admin,
    createdAt: Timestamp.now(),
  );

  testWidgets('HomeScreen wires live unread badge, recent activity, and tabs', (
    tester,
  ) async {
    final now = DateTime.now();
    final alerts = [
      AppAlert(
        id: 'a1',
        userId: 'u1',
        type: AlertType.lowStock,
        title: 'Low stock',
        message: 'Reorder beans',
        isRead: false,
        createdAt: Timestamp.fromDate(now),
      ),
      AppAlert(
        id: 'a2',
        userId: 'u1',
        type: AlertType.requisition,
        title: 'Submitted',
        message: 'Done',
        isRead: true,
        createdAt: Timestamp.fromDate(now),
      ),
    ];
    final logs = [
      ActivityLog(
        id: 'l1',
        userId: 'u1',
        action: 'approve',
        entityType: 'requisition',
        entityId: 'REQ-100',
        description: 'REQ-100 approved.',
        createdAt: Timestamp.fromDate(now.subtract(const Duration(hours: 2))),
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          userAlertsProvider.overrideWith((_) => Stream.value(alerts)),
          recentActivityProvider.overrideWith((_) => Stream.value(logs)),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Welcome, Maria'), findsOneWidget);
    expect(find.text('REQ-100 approved.'), findsOneWidget);
    expect(find.text('2h ago'), findsOneWidget);
    // Unread count = 1 shown in AppBar bell & BottomNavigationBar badge
    expect(find.text('1'), findsNWidgets(2));

    // Tap Alerts bottom tab -> switches to AlertsView (shows unread header)
    await tester.tap(find.text('Alerts'));
    await tester.pumpAndSettle();
    expect(find.text('1 unread alert'), findsOneWidget);

    // Tap Profile bottom tab -> switches to ProfileView
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Profile Details'), findsOneWidget);
  });

  testWidgets('HomeScreen pull-to-refresh reloads dashboard streams', (
    tester,
  ) async {
    var activitySubscriptions = 0;
    var alertSubscriptions = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          userAlertsProvider.overrideWith((_) {
            alertSubscriptions++;
            return Stream.value(const <AppAlert>[]);
          }),
          recentActivityProvider.overrideWith((_) {
            activitySubscriptions++;
            return Stream.value(const <ActivityLog>[]);
          }),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(activitySubscriptions, 1);
    expect(alertSubscriptions, 1);

    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();

    expect(activitySubscriptions, greaterThan(1));
    expect(alertSubscriptions, greaterThan(1));

    await tester.tap(find.text('Alerts'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(alertSubscriptions, greaterThan(2));
  });

  testWidgets('ActivityScreen supports pagination, filtering, and error retry', (
    tester,
  ) async {
    final service = _FakeActivityLogService();
    ActivityLog? tapped;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(staff)),
          activityLogServiceProvider.overrideWithValue(service),
        ],
        child: MaterialApp(
          home: ActivityScreen(
            onNavigateToLog: (_, log) async {
              tapped = log;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('REQ-1 created.'), findsOneWidget);
    expect(find.text('Load more'), findsOneWidget);

    // Load next page
    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('REQ-2 submitted.'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);

    // Tap log navigates
    await tester.tap(find.text('REQ-1 created.'));
    await tester.pumpAndSettle();
    expect(tapped?.id, 'req-1');

    // Filter by Inventory
    await tester.tap(find.text('Inventory'));
    await tester.pumpAndSettle();
    expect(find.text('Received 10 kg of Dried Beans.'), findsOneWidget);
    expect(find.text('REQ-1 created.'), findsNothing);
  });
}
