import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/app_providers.dart';
import '../../../core/staff_session.dart';
import '../../../core/widgets/app_async_state.dart';
import '../../../core/widgets/app_feedback.dart';
import '../../../models/app_user.dart';
import '../../../models/firestore_enums.dart';
import '../staff_onboarding.dart';

final staffOnboardingProvider = Provider(
  (ref) => StaffOnboarding(
    ref.watch(authProvider),
    ref.watch(usersRepositoryProvider),
  ),
);

final staffDirectoryProvider = StreamProvider.autoDispose<List<AppUser>>((ref) {
  final admin = ref.watch(staffProvider).value;
  if (admin == null || !admin.isActive || admin.role != UserRole.admin) {
    return Stream.value(const []);
  }
  return ref.watch(usersRepositoryProvider).watchUsers();
});

class ManageUsersScreen extends ConsumerWidget {
  const ManageUsersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final admin = ref.watch(staffProvider).value;
    final authorized =
        admin != null && admin.isActive && admin.role == UserRole.admin;
    void open([AppUser? user]) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => _StaffForm(user: user)));
    return Scaffold(
      appBar: AppBar(
        title: const Text('Manage users'),
        actions: [
          if (authorized)
            IconButton(
              onPressed: () => open(),
              icon: const Icon(Icons.person_add_outlined),
              tooltip: 'Add user',
            ),
        ],
      ),
      body: !authorized
          ? const Center(child: Text('Administrator access required'))
          : ref
                .watch(staffDirectoryProvider)
                .when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (_, _) => AppAsyncState(
                    'Could not load staff accounts.',
                    retry: () => ref.invalidate(staffDirectoryProvider),
                  ),
                  data: (users) => users.isEmpty
                      ? const Center(child: Text('No staff accounts.'))
                      : ListView.separated(
                          itemCount: users.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, index) {
                            final user = users[index];
                            return ListTile(
                              title: Text(user.name),
                              subtitle: Text(
                                '${user.email}\n${user.role.label} · ${user.isActive ? "Active" : "Inactive"}',
                              ),
                              isThreeLine: true,
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => open(user),
                            );
                          },
                        ),
                ),
    );
  }
}

class _StaffForm extends ConsumerStatefulWidget {
  const _StaffForm({this.user});
  final AppUser? user;

  @override
  ConsumerState<_StaffForm> createState() => _StaffFormState();
}

class _StaffFormState extends ConsumerState<_StaffForm> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.user?.name);
  late final username = TextEditingController(text: widget.user?.username);
  late final email = TextEditingController(text: widget.user?.email);
  late UserRole role = widget.user?.role ?? UserRole.procurementOfficer;
  bool busy = false;
  bool created = false;
  bool sent = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    username.dispose();
    email.dispose();
    super.dispose();
  }

  StaffOnboarding get invitations => ref.read(staffOnboardingProvider);

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(
        () => error = e.code == 'email-already-in-use'
            ? 'Email is already in use.'
            : (e.message ?? e.code),
      );
    } on FirebaseException catch (e) {
      if (!mounted) return;
      setState(() => error = switch (e.code) {
        'permission-denied' => 'This account change was denied. Sign in again, then retry.',
        'unavailable' => 'Connection unavailable. Check your connection and retry.',
        'aborted' => 'This account changed. Reopen it and retry.',
        _ => 'Could not save this change (${e.code}). ${e.message ?? ''}',
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => error = e is StateError
            ? e.message
            : e is ArgumentError
            ? e.message?.toString() ?? 'Check the account details.'
            : 'Could not save this change. $e',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> update(AppUser user, {required bool changeStatus}) async {
    await ref
        .read(usersRepositoryProvider)
        .manageUser(
          adminUid: ref.read(staffProvider).requireValue!.uid,
          original: user,
          name: changeStatus ? user.name : name.text,
          username: changeStatus ? user.username : username.text,
          role: changeStatus ? user.role : role,
          isActive: changeStatus ? !user.isActive : user.isActive,
        );
    if (mounted) Navigator.pop(context);
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) {
      setState(() => error = 'Check the highlighted fields before saving.');
      return;
    }
    await run(() async {
      final user = widget.user;
      if (user != null) return update(user, changeStatus: false);
      final delivered = await invitations.createStaff(
        name: name.text,
        username: username.text,
        email: email.text,
        role: role,
      );
      if (!mounted) return;
      setState(() {
        created = true;
        sent = delivered;
      });
    });
  }

  Future<void> changeStatus(AppUser user) async {
    final action = user.isActive ? 'Deactivate' : 'Reactivate';
    final confirmed = await confirmAction(
      context,
      '$action ${user.name}?',
      user.isActive
          ? 'This will block staff access for ${user.email}.'
          : 'This will restore ${user.role.label} access for ${user.email}.',
      action,
    );
    if (confirmed && mounted) await run(() => update(user, changeStatus: true));
  }

  @override
  Widget build(BuildContext context) {
    final admin = ref.watch(staffProvider).value;
    final user = widget.user;
    final ownAccount = admin != null && admin.uid == user?.uid;
    final authorized =
        admin != null && admin.isActive && admin.role == UserRole.admin;
    return Scaffold(
      appBar: AppBar(title: Text(user == null ? 'Add user' : 'Staff account')),
      body: !authorized
          ? const Center(child: Text('Administrator access required'))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (created) ...[
                      Text(
                        sent
                            ? 'Account created. Setup email sent.'
                            : 'Account created. Setup email could not be sent.',
                      ),
                      if (!sent)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => run(() async {
                                  await invitations.resendSetupEmail(
                                    email.text.trim(),
                                  );
                                  if (mounted) setState(() => sent = true);
                                }),
                          child: const Text('Resend setup email'),
                        ),
                      FilledButton(
                        onPressed: busy ? null : () => Navigator.pop(context),
                        child: const Text('Done'),
                      ),
                    ] else ...[
                      if (user != null)
                        Text(
                          user.isActive ? 'Active account' : 'Inactive account',
                        ),
                      TextFormField(
                        controller: name,
                        enabled: !busy,
                        decoration: const InputDecoration(labelText: 'Name'),
                        validator: (s) =>
                            (s ?? '').trim().isEmpty || s!.trim().length > 120
                            ? 'Enter a name up to 120 characters.'
                            : null,
                      ),
                      TextFormField(
                        controller: username,
                        enabled: !busy,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                        ),
                        validator: (s) =>
                            RegExp(r'^[a-z0-9_]{3,30}$')
                                .hasMatch((s ?? '').trim().toLowerCase())
                            ? null
                            : 'Use 3–30 letters, numbers, or underscores.',
                      ),
                      TextFormField(
                        controller: email,
                        enabled: !busy,
                        readOnly: user != null,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Login email',
                        ),
                        validator: (s) =>
                            RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch((s ?? '').trim())
                            ? null
                            : 'Enter a valid email.',
                      ),
                      DropdownButtonFormField<UserRole>(
                        initialValue: role,
                        decoration: const InputDecoration(labelText: 'Role'),
                        items: [
                          for (final r in UserRole.values)
                            DropdownMenuItem(value: r, child: Text(r.label)),
                        ],
                        onChanged: ownAccount || busy
                            ? null
                            : (r) => setState(() => role = r!),
                      ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy ? null : save,
                        child: Text(
                          user == null ? 'Create account' : 'Save changes',
                        ),
                      ),
                      if (user != null && !ownAccount)
                        TextButton(
                          onPressed: busy ? null : () => changeStatus(user),
                          child: Text(
                            user.isActive
                                ? 'Deactivate account'
                                : 'Reactivate account',
                          ),
                        ),
                    ],
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
