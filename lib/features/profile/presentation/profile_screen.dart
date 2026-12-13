import 'dart:convert';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_providers.dart';
import '../../../core/app_spacing.dart';
import '../../../core/avatar_bytes.dart';
import '../../../core/staff_session.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../core/widgets/app_form_fields.dart';
import '../../../core/widgets/status_badge.dart';
import '../../../data/users_repository.dart';
import '../../../models/app_user.dart';
import '../../../models/firestore_enums.dart';
import 'manage_users_screen.dart';
import 'manage_assignment_names_screen.dart';
import '../../suppliers/presentation/supplier_management_screen.dart';
import '../../requisitions/requisition_providers.dart';

typedef AvatarPickerCallback = Future<Uint8List?> Function(ImageSource source);
typedef PasswordChangeCallback = Future<void> Function(
  String currentPassword,
  String newPassword,
);

class ProfileView extends ConsumerStatefulWidget {
  const ProfileView({super.key, this.pickAvatarBytes, this.onChangePassword});

  final AvatarPickerCallback? pickAvatarBytes;
  final PasswordChangeCallback? onChangePassword;

  @override
  ConsumerState<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends ConsumerState<ProfileView> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _coOpNameController = TextEditingController();
  final _phoneController = TextEditingController();

  String? _seededUid;
  String? _pendingAvatarBase64;
  bool _clearAvatar = false;
  bool _saving = false;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    _coOpNameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _syncFromUser(AppUser user) {
    if (_seededUid == user.uid) return;
    _seededUid = user.uid;
    _nameController.text = user.name;
    _coOpNameController.text = user.coOpName ?? '';
    _phoneController.text = user.phone ?? '';
    _pendingAvatarBase64 = null;
    _clearAvatar = false;
  }

  Future<Uint8List?> _defaultPickAvatar(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 640,
      maxHeight: 640,
    );
    if (picked == null) return null;
    for (final width in [360, 240, 160]) {
      for (final quality in [75, 55, 40]) {
        final compressed = await FlutterImageCompress.compressWithFile(
          picked.path,
          minWidth: width,
          minHeight: 1,
          quality: quality,
          keepExif: false,
        );
        if (compressed != null &&
            compressed.isNotEmpty &&
            base64Encode(compressed).length <=
                UsersRepository.maxAvatarBase64Length) {
          return compressed;
        }
      }
    }
    throw const FormatException('Selected image is too large.');
  }

  Future<void> _chooseAvatar(AppUser user) async {
    final hasPhoto =
        (!_clearAvatar && user.avatarBase64 != null) ||
        _pendingAvatarBase64 != null;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, 'camera'),
            ),
            if (hasPhoto)
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: AppColors.alert,
                ),
                title: const Text(
                  'Remove photo',
                  style: TextStyle(color: AppColors.alert),
                ),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'remove') {
      setState(() {
        _pendingAvatarBase64 = null;
        _clearAvatar = true;
      });
      return;
    }

    final source = choice == 'camera'
        ? ImageSource.camera
        : ImageSource.gallery;
    try {
      final bytes = await (widget.pickAvatarBytes ?? _defaultPickAvatar)(
        source,
      );
      if (!mounted || bytes == null) return;
      final encoded = base64Encode(bytes);
      if (encoded.length > UsersRepository.maxAvatarBase64Length) {
        appMessage('Photo is too large. Choose a smaller image.');
        return;
      }
      setState(() {
        _pendingAvatarBase64 = encoded;
        _clearAvatar = false;
      });
    } catch (_) {
      if (mounted) {
        appMessage('Could not load the selected photo.');
      }
    }
  }

  Future<void> _saveProfile(AppUser user) async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) {
      setState(() => _errorText = 'Check the highlighted profile fields.');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    try {
      await ref
          .read(usersRepositoryProvider)
          .updateProfile(
            uid: user.uid,
            name: _nameController.text.trim(),
            coOpName: _coOpNameController.text.trim(),
            phone: _phoneController.text.trim(),
            avatarBase64: _pendingAvatarBase64,
            clearAvatar: _clearAvatar,
            notificationPreferences: user.notificationPreferences,
          );
      if (!mounted) return;
      setState(() {
        _pendingAvatarBase64 = null;
        _clearAvatar = false;
      });
      appMessage('Profile updated.');
    } catch (error) {
      if (!mounted) return;
      setState(() => _errorText = 'Could not save profile: $error');
      appMessage(
        'Could not save profile. Check the error beside Save Changes.',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _togglePreference(
    AppUser user,
    NotificationPreferences updated,
  ) async {
    try {
      await ref
          .read(usersRepositoryProvider)
          .updateNotificationPreferences(uid: user.uid, preferences: updated);
    } catch (error) {
      if (mounted) {
        appMessage('Could not update notification preferences: $error');
      }
    }
  }

  Future<void> _openChangePasswordDialog() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _ChangePasswordDialog(
        onSubmit: (currentPassword, newPassword) async {
          if (widget.onChangePassword != null) {
            await widget.onChangePassword!(currentPassword, newPassword);
          } else {
            final user = ref.read(authProvider).currentUser;
            final email = user?.email;
            if (user == null || email == null) {
              throw StateError('No signed-in email account.');
            }
            final cred = EmailAuthProvider.credential(
              email: email,
              password: currentPassword,
            );
            await user.reauthenticateWithCredential(cred);
            await user.updatePassword(newPassword);
          }
        },
      ),
    );
  }

  Future<void> _signOut() async {
    final confirmed = await confirmAction(
      context,
      'Sign out?',
      'You will need to log in again to access cooperative operations.',
      'Sign out',
    );
    if (!confirmed || !mounted) return;
    await ref.read(lockServiceProvider).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final staffAsync = ref.watch(staffProvider);

    return staffAsync.when(
      loading: () => const AppAsyncState('Loading profile…', loading: true),
      error: (error, _) => AppAsyncState(
        'Could not load your profile. $error',
        retry: () => ref.invalidate(staffProvider),
      ),
      data: (user) {
        if (user == null) {
          return AppAsyncState(
            'Your staff profile is unavailable.',
            retry: () => ref.invalidate(staffProvider),
          );
        }
        _syncFromUser(user);
        final effectiveAvatar = _clearAvatar
            ? null
            : (_pendingAvatarBase64 ?? user.avatarBase64);
        final createdDate = user.createdAt.toDate();
        final memberSince =
            '${createdDate.year}-${createdDate.month.toString().padLeft(2, '0')}-${createdDate.day.toString().padLeft(2, '0')}';

        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Identity & Avatar Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Stack(
                        alignment: Alignment.bottomRight,
                        children: [
                          _AvatarCircle(
                            name: _nameController.text.isEmpty
                                ? user.name
                                : _nameController.text,
                            avatarBase64: effectiveAvatar,
                            radius: 42,
                          ),
                          Material(
                            color: AppColors.buttonGold,
                            shape: const CircleBorder(
                              side: BorderSide(
                                color: AppColors.accentDark,
                                width: 1.5,
                              ),
                            ),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => _chooseAvatar(user),
                              child: const Padding(
                                padding: EdgeInsets.all(7),
                                child: Icon(
                                  Icons.camera_alt_outlined,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        user.name,
                        style: Theme.of(context).textTheme.titleLarge,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '@${user.username} · ${user.email}',
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          StatusBadge(
                            label: user.role.label,
                            type: user.role == UserRole.admin
                                ? StatusType.accent
                                : StatusType.optimal,
                            icon: Icons.badge_outlined,
                          ),
                          StatusBadge(
                            label: 'Joined $memberSince',
                            type: StatusType.neutral,
                            icon: Icons.calendar_today_outlined,
                          ),
                        ],
                      ),
                      if (_pendingAvatarBase64 != null || _clearAvatar) ...[
                        const SizedBox(height: 8),
                        const Text(
                          'Photo change pending — tap Save Changes below.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 2. Edit Profile Form
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Profile Details',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 14),
                        AppFormField(
                          label: 'Full Name',
                          controller: _nameController,
                          requiredField: true,
                          validator: (value) {
                            final trimmed = value?.trim() ?? '';
                            if (trimmed.isEmpty) {
                              return 'Enter your display name.';
                            }
                            if (trimmed.length > 120) {
                              return 'Name must be 120 characters or fewer.';
                            }
                            return null;
                          },
                        ),
                        AppSpacing.smallGap,
                        AppFormField(
                          label: 'Co-op name',
                          controller: _coOpNameController,
                          validator: (value) =>
                              (value?.trim().length ?? 0) > 120
                              ? 'Co-op name must be 120 characters or fewer.'
                              : null,
                        ),
                        AppSpacing.smallGap,
                        AppFormField(
                          label: 'Phone Number',
                          controller: _phoneController,
                          keyboardType: TextInputType.phone,
                          validator: (value) {
                            final trimmed = value?.trim() ?? '';
                            if (trimmed.isEmpty) return null;
                            if (trimmed.length > 30) {
                              return 'Phone number is too long.';
                            }
                            if (!RegExp(r'^[0-9+\-() ]+$').hasMatch(trimmed)) {
                              return 'Enter a valid phone number.';
                            }
                            return null;
                          },
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 10),
                          Text(
                            _errorText!,
                            style: const TextStyle(
                              color: AppColors.alert,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        ElevatedButton.icon(
                          onPressed: _saving ? null : () => _saveProfile(user),
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: Text(_saving ? 'Saving…' : 'Save Changes'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 3. Alert Notification Preferences
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                        child: Text(
                          'Alert Preferences',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('Requisition updates'),
                        subtitle: const Text(
                          'Submissions, approvals, denials, and reconciliations',
                        ),
                        value: user.notificationPreferences.requisitions,
                        onChanged: (value) => _togglePreference(
                          user,
                          user.notificationPreferences.copyWith(
                            requisitions: value,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('Low stock warnings'),
                        subtitle: const Text(
                          'Items reaching or below reorder thresholds',
                        ),
                        value: user.notificationPreferences.lowStock,
                        onChanged: (value) => _togglePreference(
                          user,
                          user.notificationPreferences.copyWith(
                            lowStock: value,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('Fermentation alerts'),
                        subtitle: const Text(
                          'Batches ready for harvest or completed',
                        ),
                        value: user.notificationPreferences.fermentation,
                        onChanged: (value) => _togglePreference(
                          user,
                          user.notificationPreferences.copyWith(
                            fermentation: value,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        title: const Text('Supplier quality alerts'),
                        subtitle: const Text('Low-grade (C/D) bean deliveries'),
                        value: user.notificationPreferences.quality,
                        onChanged: (value) => _togglePreference(
                          user,
                          user.notificationPreferences.copyWith(quality: value),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // 4. Account & Security
              Card(
                child: Column(
                  children: [
                    if (user.role == UserRole.admin) ...[
                      ListTile(
                        leading: const Icon(Icons.agriculture_outlined),
                        title: const Text('Suppliers'),
                        subtitle: const Text(
                          'Manage regular and occasional suppliers',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SupplierManagementScreen(
                              ref.read(suppliersProvider),
                            ),
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.people_outline),
                        title: const Text('Manage assignment names'),
                        subtitle: const Text('Consolidators and cashiers'),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ManageAssignmentNamesScreen(),
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.person_add_alt_1_outlined),
                        title: const Text('Manage users'),
                        subtitle: const Text(
                          'Staff profiles, roles, and access',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ManageUsersScreen(),
                          ),
                        ),
                      ),
                      const Divider(height: 1),
                    ],
                    ListTile(
                      leading: const Icon(Icons.lock_reset_rounded),
                      title: const Text('Change password'),
                      subtitle: const Text(
                        'Verify current password and update',
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _openChangePasswordDialog,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(
                        Icons.logout_rounded,
                        color: AppColors.alert,
                      ),
                      title: const Text(
                        'Sign out',
                        style: TextStyle(
                          color: AppColors.alert,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onTap: _signOut,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),
            ],
          ),
        );
      },
    );
  }
}

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: const Text('Profile')),
    body: const SafeArea(child: ProfileView()),
  );
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog({required this.onSubmit});

  final PasswordChangeCallback onSubmit;

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  String? _error;
  bool _submitting = false;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting || !_formKey.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(_currentController.text, _newController.text);
      if (mounted) Navigator.pop(context);
      appMessage('Password updated.');
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = switch (e.code) {
          'wrong-password' ||
          'invalid-credential' => 'Current password is incorrect.',
          'weak-password' =>
            'Choose a stronger password (at least 6 characters).',
          'requires-recent-login' =>
            'Please sign out and sign in again before changing your password.',
          _ => e.message ?? 'Could not update password.',
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = 'Could not update password: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change password'),
    content: SingleChildScrollView(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _currentController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current password'),
              validator: (value) => (value == null || value.isEmpty)
                  ? 'Enter your current password.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _newController,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password'),
              validator: (value) {
                if (value == null || value.length < 6) {
                  return 'Use at least 6 characters.';
                }
                if (value == _currentController.text) {
                  return 'New password must differ from current password.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _confirmController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Confirm new password',
              ),
              validator: (value) => value != _newController.text
                  ? 'Passwords do not match.'
                  : null,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.alert, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _submitting ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      ElevatedButton(
        style: ElevatedButton.styleFrom(minimumSize: const Size(110, 42)),
        onPressed: _submitting ? null : _submit,
        child: _submitting
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Update'),
      ),
    ],
  );
}

class _AvatarCircle extends StatefulWidget {
  const _AvatarCircle({
    required this.name,
    this.avatarBase64,
    this.radius = 40,
  });

  final String name;
  final String? avatarBase64;
  final double radius;

  @override
  State<_AvatarCircle> createState() => _AvatarCircleState();
}

class _AvatarCircleState extends State<_AvatarCircle> {
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = decodeAvatarBase64(widget.avatarBase64);
  }

  @override
  void didUpdateWidget(_AvatarCircle oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.avatarBase64 != oldWidget.avatarBase64) {
      _bytes = decodeAvatarBase64(widget.avatarBase64);
    }
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty
        ? '?'
        : widget.name.trim().characters.first.toUpperCase();

    return Container(
      width: widget.radius * 2,
      height: widget.radius * 2,
      decoration: BoxDecoration(
        color: AppColors.primary,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.buttonGold, width: 2.2),
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: _bytes != null
          ? Image.memory(
              _bytes!,
              fit: BoxFit.cover,
              width: widget.radius * 2,
              height: widget.radius * 2,
              errorBuilder: (_, _, _) => Text(
                initial,
                style: TextStyle(
                  color: AppColors.onAppBar,
                  fontSize: widget.radius * 0.72,
                  fontWeight: FontWeight.w700,
                ),
              ),
            )
          : Text(
              initial,
              style: TextStyle(
                color: AppColors.onAppBar,
                fontSize: widget.radius * 0.72,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}
