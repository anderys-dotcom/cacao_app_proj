# TSAMSI 1.0.0 build 12 testing release

The administrator's supplier list now builds cards as they scroll into view, while keeping the same search, filters, and card layout. The supplier contacts screen reuses its Firestore stream across ordinary rebuilds. This build also includes the inventory changes from [build 11](build-11.md).

Flutter analysis found no issues, all 206 Flutter tests passed, and the universal Android release APK built successfully. App startup time, frame smoothness, memory use, and Firestore billed reads have not been measured on an Android device, so no speed gain is claimed.

Check supplier search, filters, approval controls, and contacts on an Android device. Also test the procurement-officer manager-decision workflow with an appropriate staff account and a submitted test requisition. The updated Firestore rules were deployed to `cacao-app-9e4c8` on December 14, 2026, but that app workflow has not yet been tested end to end.

The APK uses the existing Android debug testing certificate. Compare its checksum against `SHA256SUMS.txt` attached to the GitHub release. See the [installation guide](README.md).
