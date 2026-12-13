# Feature: Session restore and splash

**What it does:** Session restore and splash in the cacao purchasing and production workflow.
**Where it lives:** `lib/main.dart; lib/features/auth/presentation/sign_in_screen.dart`.

## Prerequisites
- Complete [reset and seed](00-reset.md). Use the existing procurement officer UID listed in [seed data](data/README.md). Use the Android build connected to the approved dev/test project, or the Auth and Firestore emulators.
- Sign in with the operator-supplied password. For account changes, use only an emulator throwaway account.

## Test Data
- Happy path: Existing officer UID 65S2bdzHdZbwDkGTkC7EOOblSNx2 with an active session.
- Edge cases: Force-stop once during a healthy session; also retry once with airplane mode enabled.
- Invalid data: Profile lookup unavailable, signed-out account, or an inactive profile must show a retry/sign-out path without creating records.
- Ready-to-load records: [seed-records.json](data/seed-records.json).

## Test Steps
1. Record the pre-test count and relevant values at `Auth session and users/{uid}` in the Firebase console or emulator UI.
2. Launch app after sign-in, force-stop it, then relaunch.
3. Repeat with the named boundary input and then the invalid input. Capture the exact UI message and any network or rules error.
4. Compare the resulting screen and Firebase records with the expected result below.

## Expected Results
- The splash resolves to the active staff session or a recoverable retry screen.
- Firebase or local state affected: `Auth session and users/{uid}`. A rejected input must create no partial record. For read-only and export cases, verify that Firestore remains unchanged.
- Existing Auth accounts, `users/{uid}` profiles, and `usernames/{username}` links remain unchanged.

## Failure Signals
- Missing or duplicate records, an incorrect quantity or role, stale pending sync, unexpected `PERMISSION_DENIED`, or a crash. Check the app error message, Android logcat, network status, Firestore console or emulator UI, and rules output.

## Cleanup
- Restore the approved seeded snapshot using [00-reset.md](00-reset.md). Do not delete or edit existing accounts or profiles.
