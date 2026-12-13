# TSAMSI 1.0.0 build 10 testing release

This testing release includes the existing supplier approval, purchasing, receiving, review and PIN updates. It also cleans up unused screens and groups Flutter tests by feature.

The app's launch and sign-in screens have distinct names and locations. The inventory home keeps its primary Firestore streams stable across local widget rebuilds. Due fermentation alert synchronization reuses one alert history read within a pass. The current UI and workflow intent are preserved.

The APK uses the existing Android testing certificate. It connects to Firebase project `cacao-app-9e4c8` and requires an active staff account. At the time of release, the updated Firestore rules had not been deployed. They were deployed on December 14, 2026, but recording a manager decision as a procurement officer still needs an Android app test.

Test the splash and PIN flow, supplier approval, manager review, purchasing and receiving, inventory search and history, alerts, and PDF and Excel exports. Compare signed APK checksums using the `SHA256SUMS.txt` file attached to the release.

Application startup time, frame smoothness, memory and Firestore billed reads have not been measured on an Android device. See the [installation guide](README.md) for downloads and the [project README](../../README.md) for development instructions.
