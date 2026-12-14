import 'package:material_ui/material_ui.dart';

import '../app_spacing.dart';

final appMessenger = GlobalKey<ScaffoldMessengerState>();
bool appContentUnlocked = true;
bool authMessageVisible = false;

void appMessage(String message, {BuildContext? context}) {
  if (!appContentUnlocked && !authMessageVisible) return;
  final messenger = context == null
      ? appMessenger.currentState
      : ScaffoldMessenger.maybeOf(context);
  if (messenger == null || !messenger.mounted) return;
  try {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  } on AssertionError {
    // A nested MaterialApp can leave the outer messenger without a Scaffold.
  }
}

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String message,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Back'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class PendingSyncIcon extends StatelessWidget {
  const PendingSyncIcon({super.key});
  @override
  Widget build(BuildContext context) => const Tooltip(
    message: 'Pending sync',
    child: Icon(Icons.cloud_upload_outlined, size: AppSpacing.medium),
  );
}
