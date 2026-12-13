import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart' hide LockState;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/lock_service.dart';
import '../../../core/staff_session.dart';
import '../../../core/theme/app_colors.dart';

/// The launch screen shown while the existing auth and PIN gate restores state.
class LaunchScreen extends ConsumerStatefulWidget {
  const LaunchScreen({super.key, required this.destination});

  final Widget destination;

  @override
  ConsumerState<LaunchScreen> createState() => _LaunchScreenState();
}

class _LaunchScreenState extends ConsumerState<LaunchScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _logoOpacity;
  late final Animation<double> _logoScale;
  late final Animation<double> _titleOpacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1050),
    );
    _logoOpacity = Tween(
      begin: 0.88,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOut));
    _logoScale = Tween(
      begin: 0.96,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _titleOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.25, 0.85, curve: Curves.easeOut),
    );
    unawaited(_openApp());
  }

  Future<void> _openApp() async {
    final animation = _controller.forward();
    final startup = _restoreSession();
    await Future.wait([animation, startup]);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => widget.destination,
        transitionDuration: const Duration(milliseconds: 320),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  Future<void> _restoreSession() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    final lock = ref.read(lockServiceProvider);
    if (lock.state != LockState.checking) return;
    final ready = Completer<void>();
    void onStateChanged() {
      if (lock.state != LockState.checking && !ready.isCompleted) {
        ready.complete();
      }
    }

    lock.addListener(onStateChanged);
    try {
      onStateChanged();
      await ready.future.timeout(LockService.startupTimeout);
    } on TimeoutException {
      // LockGate already owns the startup timeout and its retry state.
    } finally {
      lock.removeListener(onStateChanged);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final background = dark ? const Color(0xFF20150F) : AppColors.background;
    final foreground = dark ? AppColors.cardSurface : AppColors.primary;
    return Scaffold(
      backgroundColor: background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = math.min(
              288.0,
              math.min(constraints.maxWidth, constraints.maxHeight),
            );
            return Center(
              child: SizedBox.square(
                dimension: size,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    FadeTransition(
                      opacity: _logoOpacity,
                      child: ScaleTransition(
                        scale: _logoScale,
                        child: Image.asset(
                          'assets/splash/cacao_mark.png',
                          width: size,
                          height: size,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: FadeTransition(
                        opacity: _titleOpacity,
                        child: Text(
                          'TSAMSI',
                          style: TextStyle(
                            color: foreground,
                            fontSize: math.min(22, size * 0.075),
                            fontWeight: FontWeight.w800,
                            letterSpacing: 3,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
