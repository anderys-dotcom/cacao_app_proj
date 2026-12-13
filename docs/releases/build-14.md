# TSAMSI 1.0.0 build 14 testing release

The inventory home reuses its monthly stock-count and active production-run streams across ordinary rebuilds. The count stream refreshes when the month changes on a rebuild. Home and profile avatars also reuse decoded image bytes until the photo changes, and share one decoder. The screen layout and data remain the same.

Flutter analysis found no issues, all 206 Flutter tests passed, and the universal Android release APK built successfully. App startup time, frame smoothness, memory use, and Firestore billed reads have not been measured on an Android device, so no speed gain is claimed.

On Android, check the inventory summary and production tab, including the month boundary when practical. Check that profile-photo updates appear in both profile and home, and that clearing a photo restores initials. The receiving and procurement-officer manager-decision workflows still need end-to-end app tests against the current deployed rules.

The APK uses the existing Android debug testing certificate. Compare its checksum against `SHA256SUMS.txt` attached to the GitHub release. See the [installation guide](README.md).
