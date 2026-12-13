import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/cacao_seed_widget.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

import '../../../core/staff_session.dart';
import '../../../core/widgets/app_feedback.dart';

/// SignInScreen & Login Screen.
///
/// Flutter Concept - AnimationController vs ImplicitlyAnimatedWidget:
/// We chose [AnimationController] with [CurvedAnimation] and [Interval]s here because:
/// 1. Coordinated Choreography: We need a timed sequence: (a) initial 1-second pause,
///    (b) 800ms ease-in-out shrink and upward translation of the seed, and (c) smooth
///    fade & slide-in of the login form below.
/// 2. Granular Control: AnimationController provides explicit control over start time,
///    timeline progression, and cleanup via dispose(), which is more reliable for multi-stage
///    onboarding animations than multiple disconnected ImplicitlyAnimated widgets.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.verifyEmail, this.onSwitchAccount});

  final String? verifyEmail;
  final VoidCallback? onSwitchAccount;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  late final Animation<Offset> _slideSeedAnimation;
  late final Animation<double> _formFadeAnimation;
  late final Animation<Offset> _formSlideAnimation;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _busy = false;
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    _emailController.text = widget.verifyEmail ?? '';

    // The total animation duration covers the 800ms seed movement
    // and the 600ms login form fade-in.
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
    );

    // Seed scale animation: Shrinks from 1.0 (100%) to 0.70 (70%)
    // over the first 57% of the animation (approx 800ms) with Curves.easeInOutCubic.
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.70).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.0, 0.57, curve: Curves.easeInOutCubic),
      ),
    );

    // Seed slide animation: Moves the seed slightly upward
    _slideSeedAnimation =
        Tween<Offset>(begin: Offset.zero, end: const Offset(0, -0.06)).animate(
          CurvedAnimation(
            parent: _controller,
            curve: const Interval(0.0, 0.57, curve: Curves.easeInOutCubic),
          ),
        );

    // Login Form fade-in: Starts as the seed finishes moving
    _formFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.45, 1.0, curve: Curves.easeOut),
      ),
    );

    // Login Form slide-up: Gently rises into position
    _formSlideAnimation =
        Tween<Offset>(begin: const Offset(0, 0.15), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _controller,
            curve: const Interval(0.45, 1.0, curve: Curves.easeOutCubic),
          ),
        );

    // Wait about 1 second on the large centered seed before animating
    if (widget.verifyEmail == null) {
      _startAnimationWithDelay();
    } else {
      _controller.value = 1;
    }
  }

  Future<void> _startAnimationWithDelay() async {
    await Future.delayed(const Duration(milliseconds: 1000));
    if (mounted) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_busy) return;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      appMessage('This platform is not configured for sign-in.');
      return;
    }
    if (_emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      appMessage('Enter your email address and password.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref
          .read(lockServiceProvider)
          .signIn(_emailController.text.trim(), _passwordController.text);
    } catch (_) {
      appMessage('Sign-in failed. Check your credentials and connection.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetPassword() async {
    final email = _emailController.text.trim();
    if (email.isEmpty) {
      appMessage('Enter your email address first.');
      return;
    }
    try {
      await ref.read(authProvider).sendPasswordResetEmail(email: email);
      appMessage('Password reset email sent.');
    } on FirebaseAuthException catch (_) {
      appMessage(
        'Password reset failed. Check your email address and connection.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Flutter Concept - MediaQuery & Responsive Layout:
    // Using LayoutBuilder and SingleChildScrollView prevents keyboard overflow
    // and guarantees proper layout across diverse screen heights.
    final screenSize = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: screenSize.height * 0.85),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // Animated Cacao Seed
                  SlideTransition(
                    position: _slideSeedAnimation,
                    child: ScaleTransition(
                      scale: _scaleAnimation,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CacaoSeedWidget(size: 160),
                          const SizedBox(height: 16),
                          Text(
                            'TSAMSI',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 3.0,
                              color: AppColors.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            widget.verifyEmail == null
                                ? 'Cacao Management Portal'
                                : 'Verify your account',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.textSecondary,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Login Form: Fades and slides in after seed shrinks
                  FadeTransition(
                    opacity: _formFadeAnimation,
                    child: SlideTransition(
                      position: _formSlideAnimation,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Email text field
                            const Text(
                              'Email Address',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _emailController,
                              readOnly: widget.verifyEmail != null,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                prefixIcon: Icon(
                                  Icons.mail_outline_rounded,
                                  color: AppColors.primaryLight,
                                  size: 20,
                                ),
                                hintText: 'Enter your email',
                              ),
                            ),

                            const SizedBox(height: 16),

                            // Password text field
                            const Text(
                              'Password',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextField(
                              controller: _passwordController,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                  color: AppColors.primaryLight,
                                  size: 20,
                                ),
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                    color: AppColors.textMuted,
                                    size: 20,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                                hintText: 'Enter your password',
                              ),
                            ),

                            const SizedBox(height: 8),

                            // Forgot Password Link
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed: _resetPassword,
                                style: TextButton.styleFrom(
                                  padding: EdgeInsets.zero,
                                  minimumSize: Size.zero,
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                ),
                                child: const Text(
                                  'Forgot password?',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: AppColors.primaryLight,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),

                            const SizedBox(height: 24),

                            // Log In Button
                            ElevatedButton(
                              onPressed: _busy ? null : _signIn,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    widget.verifyEmail == null
                                        ? 'Log in'
                                        : 'Verify account',
                                  ),
                                  SizedBox(width: 8),
                                  Icon(Icons.arrow_forward_rounded, size: 18),
                                ],
                              ),
                            ),

                            const SizedBox(height: 16),

                            if (widget.onSwitchAccount != null)
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : widget.onSwitchAccount,
                                child: const Text('Switch account'),
                              ),
                            // Cooperative Badge Footer
                            Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.shield_outlined,
                                    size: 14,
                                    color: AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'SIA project • v1.0',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
