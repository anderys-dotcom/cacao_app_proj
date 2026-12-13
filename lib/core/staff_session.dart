import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../data/users_repository.dart';
import '../features/inventory/fermentation_notifications.dart';
import 'app_providers.dart';
import '../models/app_user.dart';
import 'security/lock_service.dart';
import 'security/pin_service.dart';

final firestoreProvider = Provider((ref) => FirebaseFirestore.instance);
final authProvider = Provider((ref) => FirebaseAuth.instance);
final lockServiceProvider = ChangeNotifierProvider<LockService>((ref) {
  final notifications = FermentationNotifications();
  final service = LockService(
    ref.watch(authProvider),
    PinService(),
    beforeSignOut: (uid) async {
      ref.read(alertsRepositoryProvider).clearSession();
      await notifications.cancelForUser(uid);
    },
  );
  return service;
});
final authUserProvider = StreamProvider(
  (ref) => ref.watch(authProvider).authStateChanges(),
);
final staffProvider = StreamProvider.autoDispose<AppUser?>((ref) {
  final user = ref.watch(authUserProvider).value;
  if (user == null) return Stream.value(null);
  return UsersRepository(ref.watch(firestoreProvider)).watchUser(user.uid);
});
