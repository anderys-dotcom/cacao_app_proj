# TSAMSI 1.0.0 build 13 testing release

The receiving queue now checks up to four requisitions at a time while preserving its existing status filters, receipt checks, and result order. The receiving form reuses its fermentation-batch stream when fields rebuild. This build includes the inventory and supplier changes from builds 11 and 12.

Flutter analysis found no issues, all 206 Flutter tests passed, and the universal Android release APK built successfully. App startup time, frame smoothness, memory use, and Firestore billed reads have not been measured on an Android device, so no speed gain is claimed.

On Android, check the receiving queue with several purchased and reconciled requisitions. Confirm that fully received lines stay out, open lines remain visible, and editing a wet-bean delivery note does not reset the fermentation-box selector. The procurement-officer manager-decision workflow also still needs an end-to-end app test against the rules deployed on December 14, 2026.

The APK uses the existing Android debug testing certificate. Compare its checksum against `SHA256SUMS.txt` attached to the GitHub release. See the [installation guide](README.md).
