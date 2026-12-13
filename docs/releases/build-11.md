# TSAMSI 1.0.0 build 11 testing release

This build keeps the inventory history Firestore listener stable across ordinary screen rebuilds. Production lot previews now reuse supplier lookups for movements that share a source record and run up to eight lookups at a time. The displayed inventory data and workflow remain the same.

Flutter analysis found no issues, all 206 Flutter tests passed, and the universal Android release APK built successfully. App startup time, frame smoothness, memory use, and Firestore billed reads have not been measured on an Android device, so no speed gain is claimed.

The updated Firestore rules were deployed to `cacao-app-9e4c8` on December 14, 2026. Test the procurement-officer manager-decision workflow with an appropriate staff account and a submitted requisition in the installed Android app. Also check inventory history, its **Load more** action, and a production lot preview with several receipts from one assignment.

The APK uses the existing Android debug testing certificate. Compare its checksum against `SHA256SUMS.txt` attached to the GitHub release. See the [installation guide](README.md).
