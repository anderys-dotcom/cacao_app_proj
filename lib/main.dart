import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb, kDebugMode;
import 'package:material_ui/material_ui.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/staff_session.dart';
import 'core/widgets/app_feedback.dart';
import 'core/widgets/app_async_state.dart';
import 'firebase_options.dart';
import 'core/app_services.dart';
import 'core/theme/app_theme.dart';
import 'features/splash/presentation/splash_screen.dart';
import 'screens/splash/splash_screen.dart' as launch;
import 'features/activity/presentation/activity_screen.dart';
import 'features/alerts/presentation/alerts_screen.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/inventory/presentation/inventory_screen.dart';
import 'features/profile/presentation/profile_screen.dart';
import 'features/suppliers/presentation/suppliers_screen.dart';
import 'features/forecast/presentation/forecast_screen.dart';
import 'features/receiving/presentation/receiving_screen.dart';
import 'features/requisitions/presentation/purchasing_queue_screen.dart';
import 'features/requisitions/purchasing_planning_providers.dart';
import 'features/auth/presentation/lock_gate.dart';
import 'core/security/lock_service.dart';
import 'core/security/pin_service.dart';

/// Entry point of the Cacao Cooperative Flutter application.
///
/// Flutter Concept - runApp & StatelessWidget:
/// [runApp] initializes the Flutter engine and inflates the given widget to
/// attach it to the screen. [StatelessWidget] is a widget whose configuration
/// is immutable and does not require mutable internal state.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _startApp();
}

Future<void> _startApp() async {
  AppServices? services;
  try {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      const emulatorHost = String.fromEnvironment('CACAO_EMULATOR_HOST');
      final useEmulator = kDebugMode && emulatorHost.isNotEmpty;
      await Firebase.initializeApp(
        options: useEmulator
            ? const FirebaseOptions(
                apiKey: 'demo-api-key',
                appId: '1:123456789:android:abc123',
                messagingSenderId: '123456789',
                projectId: 'demo-cacao-harvest',
              )
            : DefaultFirebaseOptions.currentPlatform,
      ).timeout(LockService.startupTimeout);
      if (useEmulator) {
        await FirebaseAuth.instance.useAuthEmulator(
          emulatorHost,
          9099,
          automaticHostMapping: false,
        );
        FirebaseFirestore.instance.useFirestoreEmulator(
          emulatorHost,
          8080,
          automaticHostMapping: false,
        );
      }
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      final storage = PinService().storage;
      if (await storage
              .read(key: LockService.cacheResetKey)
              .timeout(LockService.startupTimeout) ==
          'true') {
        await storage
            .delete(key: PinService.key)
            .timeout(LockService.startupTimeout);
        await FirebaseAuth.instance.signOut().timeout(
          LockService.startupTimeout,
        );
        await FirebaseFirestore.instance.clearPersistence().timeout(
          LockService.startupTimeout,
        );
        await storage
            .delete(key: LockService.cacheResetKey)
            .timeout(LockService.startupTimeout);
      }
      services = AppServices(
        firestore: FirebaseFirestore.instance,
        auth: FirebaseAuth.instance,
      );
    }
    runApp(ProviderScope(child: CacaoApp(services: services)));
  } catch (error) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Something went wrong. Tap to retry.'),
                TextButton(onPressed: _startApp, child: const Text('Retry')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The root widget of the Cacao Cooperative Prototype application.
///
/// Flutter Concept - MaterialApp:
/// MaterialApp wraps a number of widgets that are commonly required for Material
/// design applications (Navigator, Theme, Localizations, etc.).
class CacaoApp extends StatelessWidget {
  const CacaoApp({super.key, this.services});

  /// Supplier Quality repositories. Null when Firebase is not initialized.
  final AppServices? services;

  @override
  Widget build(BuildContext context) {
    return AppScope(services: services, child: _buildApp());
  }

  Widget _buildApp() {
    return MaterialApp(
      title: 'TSAMSI',
      scaffoldMessengerKey: appMessenger,
      debugShowCheckedModeBanner: false,

      // Apply our centralized Material 3 theme
      theme: AppTheme.lightTheme,

      // Initial route starts at the animated Splash / Login screen
      home: launch.SplashScreen(
        destination: LockGate(
          protectedApp: MaterialApp(
            title: 'TSAMSI',
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            routes: {
              '/': (context) => const HomeScreen(),
              '/home': (context) => const HomeScreen(),
              '/inventory': (context) => const InventoryScreen(),
              '/receiving': (context) => const ReceivingScreen(),
              '/purchasing': (context) => const PurchasingQueueScreen(),
              '/suppliers': (context) => const SuppliersScreen(),
              '/forecast': (context) => const ForecastScreen(),
              '/alerts': (context) => const AlertsScreen(),
              '/profile': (context) => const ProfileScreen(),
              '/activity': (context) => const ActivityScreen(),
            },
          ),
        ),
      ),

      // Named routes allow predictable navigation across screens
    );
  }
}

class StaffGate extends ConsumerWidget {
  const StaffGate({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SplashScreen();
    }
    return ref
        .watch(authUserProvider)
        .when(
          loading: () => const Scaffold(
            body: AppAsyncState('Restoring session…', loading: true),
          ),
          error: (e, _) => Scaffold(
            body: AppAsyncState(
              'Cannot restore the session. $e',
              retry: () => ref.invalidate(authUserProvider),
            ),
          ),
          data: (user) {
            if (user == null) return const SplashScreen();
            final staff = ref.watch(staffProvider);
            if (staff.isLoading) {
              return const Scaffold(
                body: AppAsyncState('Loading staff profile…', loading: true),
              );
            }
            if (staff.hasValue &&
                staff.value?.isActive == true &&
                !staff.hasError) {
              ref.watch(purchasingPlanningRefreshProvider);
              return const HomeScreen();
            }
            return Scaffold(
              body: SafeArea(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppAsyncState(
                        'Your staff profile is unavailable. Check the account or reconnect.',
                        retry: () => ref.invalidate(staffProvider),
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.read(lockServiceProvider).signOut(),
                        child: const Text('Sign out'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
  }
}
