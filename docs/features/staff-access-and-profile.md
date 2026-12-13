# Staff access and profile

## Purpose
Identify staff, show their role, and let them maintain their own account details.

## Flow
1. Staff signs in with the configured Firebase account.
2. First-time users set a PIN. An existing PIN unlocks a returning session. A fresh password sign-in goes directly to Home when a PIN already exists and the staff profile is active.
3. After 15 days the app shows **Verify your account** and the saved login email. The user can verify their password or switch accounts.
4. Staff opens Profile to edit permitted details, avatar, password, and alert preferences, or signs out.

## Inputs and outputs
Inputs are account credentials and profile edits. Outputs are an authenticated session and updated profile. Password changes go through Firebase Authentication.

## Rules and edge cases
Roles are `admin`, `manager`, and `procurement_officer`. A missing or inactive profile prevents entry. Existing profiles without `isActive` are active. An offline or failed profile read shows a retry state. Credentials are not stored in Firestore profile fields.

## Manage users
Administrators open **Profile → Manage users** to invite staff, change names, usernames and roles, and deactivate or reactivate accounts. Login emails stay fixed. A deactivated account keeps its username and transaction history. Firebase Authentication still identifies the account, while Firestore denies staff operations. An offline device receives the change when it reconnects. Administrators cannot demote or deactivate their own account.

## Related code
`lib/core/staff_session.dart`, `lib/features/auth/presentation/sign_in_screen.dart`, `lib/features/profile/presentation/profile_screen.dart`, `lib/data/users_repository.dart`.

## Staff example
The live project has a procurement-officer example account at `gianferd12@gmail.com`. The password was supplied in this chat and is kept outside repository files. The account can sign in and read its staff profile.
