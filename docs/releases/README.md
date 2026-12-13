# Android testing releases

Download the current [TSAMSI 1.0.0 build 10 APK](https://github.com/anderys-dotcom/cacao_app_proj/releases/download/v1.0.0-test.20261214.1/TSAMSI-1.0.0-build10.apk). The same universal APK is stored in Git LFS at `artifacts/cacao-app-release.apk`. Use the release link for a direct download.

To install, download the APK on an Android device, open it, and allow installation from the app used to download it if Android asks. The package ID is `com.example.cacao_app_prototype`. This testing build uses the existing project testing certificate and supports ARM64, ARMv7 and x86_64. It is intended for sideload testing and is signed with the Android debug test key.

Check the downloaded file against `SHA256SUMS.txt` in the GitHub release. On Windows, run `Get-FileHash -Algorithm SHA256 -LiteralPath .\TSAMSI-1.0.0-build10.apk`.

The application connects to Firebase project `cacao-app-9e4c8`. A Firebase Authentication account with a matching active staff profile is required. The repository contains updated Firestore rules for recording a manager decision on behalf of a manager. Those rules have not been deployed, so that workflow will be denied by the current deployed rules. Other workflows also require the deployed rules and indexes to match the app version.

The [project README](../../README.md) covers development commands and staff workflows. [All GitHub releases](https://github.com/anderys-dotcom/cacao_app_proj/releases) remain available.
