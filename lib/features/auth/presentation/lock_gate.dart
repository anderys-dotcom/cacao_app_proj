import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/lock_service.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_feedback.dart';
import 'sign_in_screen.dart';
import 'pin_entry_screen.dart';
import 'pin_controls.dart';
import 'pin_setup_screen.dart';

class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.protectedApp});
  final Widget protectedApp;
  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  DateTime? backgroundAt;
  Timer? _profileTimeout;
  bool _profileTimedOut = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _profileTimeout?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(lockServiceProvider);
    if (state == AppLifecycleState.paused) backgroundAt = lock.clock();
    if (state == AppLifecycleState.resumed) {
      if (backgroundAt != null &&
          lock.clock().difference(backgroundAt!) >=
              const Duration(minutes: 1)) {
        lock.lock();
      }
      backgroundAt = null;
      if (lock.state == LockState.unlocked || lock.state == LockState.locked) {
        unawaited(lock.checkToken());
      }
    }
  }

  Future<void> _accountAction({
    required bool forgot,
    required String identity,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => Theme(
        data: MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? ThemeData.dark(useMaterial3: true)
            : Theme.of(context),
        child: AlertDialog(
          title: Text(forgot ? 'Forgot PIN?' : 'Switch account?'),
          content: Text(
            forgot
                ? 'To reset your PIN, sign in again with your email and password.'
                : "Switch account? You'll be signed out of $identity.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(forgot ? 'Continue' : 'Switch'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && mounted) {
      try {
        await ref.read(lockServiceProvider).switchAccount();
      } catch (_) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Reconnect and try switching accounts again.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Scaffold(
        body: Center(
          child: Text('This platform is not configured for sign-in.'),
        ),
      );
    }
    final lock = ref.watch(lockServiceProvider);
    appContentUnlocked = lock.state == LockState.unlocked;
    authMessageVisible =
        lock.state == LockState.signedOut ||
        lock.state == LockState.needsReauth;
    if (!appContentUnlocked) appMessenger.currentState?.clearSnackBars();
    if (lock.state != LockState.unlocked) {
      _profileTimeout?.cancel();
      _profileTimeout = null;
      _profileTimedOut = false;
    }
    if (lock.state == LockState.checking) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (lock.state == LockState.signedOut) return const SignInScreen();
    if (lock.state == LockState.unavailable) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Something went wrong. Tap to retry.'),
              TextButton(onPressed: lock.retry, child: const Text('Retry')),
              TextButton(
                onPressed: lock.signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      );
    }
    if (lock.state == LockState.needsReauth) {
      final email = lock.auth.currentUser?.email ?? '';
      return SignInScreen(
        key: ValueKey(email),
        verifyEmail: email,
        onSwitchAccount: () => _accountAction(forgot: false, identity: email),
      );
    }
    if (lock.state == LockState.needsPinSetup) {
      return PinSetupScreen(onSetup: lock.setup);
    }
    if (lock.state == LockState.locked) {
      final email = lock.auth.currentUser?.email;
      return PinEntryScreen(
        length: lock.record!.length,
        name: null,
        email: email,
        attempts: lock.record!.attempts,
        onEnter: (pin, onLockout) => lock.enter(pin, onLockout: onLockout),
        onSwitch: () =>
            _accountAction(forgot: false, identity: maskedEmail(email)),
        onForgot: () =>
            _accountAction(forgot: true, identity: maskedEmail(email)),
      );
    }
    final staff = ref.watch(staffProvider);
    if (staff.isLoading && _profileTimeout == null && !_profileTimedOut) {
      _profileTimeout = Timer(LockService.startupTimeout, () {
        _profileTimeout = null;
        if (mounted) setState(() => _profileTimedOut = true);
      });
    }
    if (!staff.isLoading) {
      _profileTimeout?.cancel();
      _profileTimeout = null;
      _profileTimedOut = false;
    }
    if (staff.isLoading && !_profileTimedOut) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (staff.hasError ||
        !staff.hasValue ||
        staff.value == null ||
        staff.value!.uid != lock.auth.currentUser?.uid) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Staff profile unavailable. Reconnect and retry.'),
              TextButton(
                onPressed: () {
                  _profileTimedOut = false;
                  ref.invalidate(staffProvider);
                },
                child: const Text('Retry'),
              ),
              TextButton(
                onPressed: lock.signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      );
    }
    if (!staff.value!.isActive) {
      appContentUnlocked = false;
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Your staff account is inactive. Contact an administrator.',
              ),
              TextButton(
                onPressed: lock.signOut,
                child: const Text('Sign out'),
              ),
            ],
          ),
        ),
      );
    }
    return KeyedSubtree(
      key: ValueKey((staff.value!.uid, staff.value!.role)),
      child: widget.protectedApp,
    );
  }
}
