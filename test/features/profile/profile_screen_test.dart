import 'dart:async';
import 'dart:typed_data';

import 'package:cacao_app_prototype/core/app_providers.dart';
import 'package:cacao_app_prototype/core/staff_session.dart';
import 'package:cacao_app_prototype/core/security/lock_service.dart';
import 'package:cacao_app_prototype/core/security/pin_service.dart';
import 'package:cacao_app_prototype/core/widgets/app_feedback.dart';
import 'package:cacao_app_prototype/data/users_repository.dart';
import 'package:cacao_app_prototype/features/profile/presentation/profile_screen.dart';
import 'package:cacao_app_prototype/features/profile/presentation/manage_users_screen.dart';
import 'package:cacao_app_prototype/models/app_user.dart';
import 'package:cacao_app_prototype/models/firestore_enums.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeUsersRepository extends Fake implements UsersRepository {
  bool? active;
  UserRole? managedRole;
  String? managedUsername;
  Object? saveFailure;
  @override
  Future<void> manageUser({
    required String adminUid,
    required AppUser original,
    required String name,
    required String username,
    required UserRole role,
    required bool isActive,
  }) async {
    if (saveFailure case final failure?) throw failure;
    active = isActive;
    managedRole = role;
    managedUsername = username;
  }

  String? savedName;
  String? savedCoOpName;
  String? savedPhone;
  String? savedAvatarBase64;
  NotificationPreferences? savedPrefs;

  @override
  Future<void> updateProfile({
    required String uid,
    required String name,
    String? coOpName,
    String? phone,
    String? avatarBase64,
    bool clearAvatar = false,
    NotificationPreferences? notificationPreferences,
  }) async {
    if (saveFailure case final failure?) throw failure;
    savedName = name;
    savedCoOpName = coOpName;
    savedPhone = phone;
    savedAvatarBase64 = avatarBase64;
    savedPrefs = notificationPreferences;
  }

  @override
  Future<void> updateNotificationPreferences({
    required String uid,
    required NotificationPreferences preferences,
  }) async {
    savedPrefs = preferences;
  }
}

class _FakeAuth extends Fake implements FirebaseAuth {
  bool signedOut = false;

  @override
  Stream<User?> authStateChanges() => Stream.value(null);

  @override
  User? get currentUser => null;

  @override
  Future<void> signOut() async {
    signedOut = true;
  }
}

class _FakeLockService extends LockService {
  _FakeLockService(FirebaseAuth auth) : super(auth, PinService());
  @override
  Future<void> signOut() => auth.signOut();
}

void main() {
  final sampleUser = AppUser(
    uid: 'uid-1',
    name: 'Maria Santos',
    username: 'maria',
    email: 'maria@coop.test',
    role: UserRole.procurementOfficer,
    createdAt: Timestamp.fromDate(DateTime.utc(2026, 11, 1)),
    phone: '+63 917 000 0000',
  );

  testWidgets('only administrators see Manage users', (tester) async {
    Future<void> show(AppUser user) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [staffProvider.overrideWith((_) => Stream.value(user))],
          child: const MaterialApp(home: ProfileScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(sampleUser);
    expect(find.text('Manage users'), findsNothing);
    await show(
      AppUser(
        uid: 'admin',
        name: 'Admin',
        username: 'admin',
        email: 'admin@coop.test',
        role: UserRole.admin,
        createdAt: sampleUser.createdAt,
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Manage users'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Manage users'), findsOneWidget);
  });

  testWidgets('admin can view a staff profile and confirm deactivation', (
    tester,
  ) async {
    final repo = _FakeUsersRepository();
    final admin = AppUser(
      uid: 'admin',
      name: 'Admin',
      username: 'admin',
      email: 'admin@example.test',
      role: UserRole.admin,
      createdAt: sampleUser.createdAt,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(admin)),
          staffDirectoryProvider.overrideWith(
            (_) => Stream.value([admin, sampleUser]),
          ),
          usersRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(home: ManageUsersScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    expect(find.text('Deactivate account'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text(sampleUser.name));
    await tester.pumpAndSettle();
    final emailField = tester
        .widgetList<TextField>(find.byType(TextField))
        .singleWhere((field) => field.controller?.text == sampleUser.email);
    expect(emailField.readOnly, isTrue);
    await tester.tap(find.text('Deactivate account'));
    await tester.pumpAndSettle();
    expect(find.text('Deactivate ${sampleUser.name}?'), findsOneWidget);
    expect(repo.active, isNull);
    await tester.tap(find.text('Deactivate'));
    await tester.pumpAndSettle();
    expect(repo.active, isFalse);
    expect(repo.managedRole, sampleUser.role);
    expect(find.text('Manage users'), findsOneWidget);
  });

  testWidgets('admin username save shows a permission error instead of a connection error',
      (tester) async {
    final repo = _FakeUsersRepository()
      ..saveFailure = FirebaseException(plugin: 'cloud_firestore', code: 'permission-denied');
    final admin = AppUser(uid: 'admin', name: 'Admin', username: 'admin',
      email: 'admin@example.test', role: UserRole.admin,
      createdAt: sampleUser.createdAt);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        staffProvider.overrideWith((_) => Stream.value(admin)),
        staffDirectoryProvider.overrideWith((_) => Stream.value([admin])),
        usersRepositoryProvider.overrideWithValue(repo),
      ],
      child: const MaterialApp(home: ManageUsersScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Username'), 'new_admin');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('This account change was denied. Sign in again, then retry.'), findsOneWidget);
    expect(find.text('Staff account'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ProfileScreen displays user data, validates, and saves edits', (
    tester,
  ) async {
    final repo = _FakeUsersRepository();
    final auth = _FakeAuth();
    String? changedCurrent;
    String? changedNext;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          staffProvider.overrideWith((_) => Stream.value(sampleUser)),
          usersRepositoryProvider.overrideWithValue(repo),
          authProvider.overrideWithValue(auth),
          lockServiceProvider.overrideWith((_) => _FakeLockService(auth)),
        ],
        child: MaterialApp(
          scaffoldMessengerKey: appMessenger,
          home: Scaffold(
            body: ProfileView(
              pickAvatarBytes: (_) async => Uint8List.fromList([1, 2, 3]),
              onChangePassword: (current, next) async {
                changedCurrent = current;
                changedNext = next;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Maria Santos'), findsNWidgets(2));
    expect(find.text('@maria · maria@coop.test'), findsOneWidget);
    expect(find.text('Procurement Officer'), findsOneWidget);

    // Validation rejects empty name
    await tester.enterText(find.byType(TextFormField).first, '   ');
    await tester.ensureVisible(find.text('Save Changes'));
    await tester.tap(find.text('Save Changes'));
    await tester.pump();
    expect(find.text('Enter your display name.'), findsOneWidget);
    expect(find.text('Check the highlighted profile fields.'), findsOneWidget);
    expect(repo.savedName, isNull);

    // Valid edit saves cleanly
    await tester.enterText(find.byType(TextFormField).first, 'Maria Reyes');
    await tester.enterText(find.byType(TextFormField).at(1), 'New Cacao Co-op');
    await tester.enterText(find.byType(TextFormField).at(2), '09171234567');
    await tester.ensureVisible(find.text('Save Changes'));
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(repo.savedName, 'Maria Reyes');
    expect(repo.savedCoOpName, 'New Cacao Co-op');
    expect(repo.savedPhone, '09171234567');
    expect(find.text('Profile updated.'), findsOneWidget);

    repo.saveFailure = StateError('Storage unavailable');
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not save profile: Bad state: Storage unavailable'), findsOneWidget);
    repo.saveFailure = null;

    // Toggle notification preference
    await tester.ensureVisible(find.text('Low stock warnings'));
    await tester.tap(find.text('Low stock warnings'));
    await tester.pumpAndSettle();
    expect(repo.savedPrefs?.lowStock, isFalse);

    // Change password dialog
    await tester.ensureVisible(find.text('Change password'));
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextFormField),
    );
    await tester.enterText(dialogFields.at(0), 'oldpass1');
    await tester.enterText(dialogFields.at(1), 'newpass2');
    await tester.enterText(dialogFields.at(2), 'newpass2');
    await tester.tap(find.widgetWithText(ElevatedButton, 'Update'));
    await tester.pumpAndSettle();
    expect(changedCurrent, 'oldpass1');
    expect(changedNext, 'newpass2');

    // Sign out confirmation
    await tester.ensureVisible(find.text('Sign out'));
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
    await tester.pumpAndSettle();
    expect(auth.signedOut, isTrue);
  });

  testWidgets('ProfileScreen renders loading and error states', (tester) async {
    final controller = StreamController<AppUser?>();
    addTearDown(controller.close);

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [staffProvider.overrideWith((_) => controller.stream)],
        child: const MaterialApp(home: ProfileScreen()),
      ),
    );
    await tester.pump();
    expect(find.text('Loading profile…'), findsOneWidget);

    controller.addError(Exception('boom'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('Could not load your profile'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });
}
