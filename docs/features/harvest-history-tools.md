# Local harvest history

The Android app normally targets Firebase project `cacao-app-9e4c8`. The history tools require a debug build using the isolated `demo-cacao-harvest` Auth and Firestore emulators. They do not write to the configured live project.

From the repository root, start the emulators in one PowerShell terminal:

```powershell
.\scripts\start_harvest_emulators.ps1
```

Create a local admin account while the emulators are running:

```powershell
.\scripts\create_harvest_admin.ps1
```

In another terminal, run the Android app. Use `10.0.2.2` for the Android emulator or the development computer's LAN address for a physical Android device:

```powershell
flutter run --debug --dart-define=CACAO_EMULATOR_HOST=10.0.2.2
```

Sign in with the local account printed by the script, open Harvest Outlook, and tap the tuning icon. **Load history** writes 35 records and creates January–March 2027 forecasts. **Clear loaded history** deletes those records, their activity entries, and those three forecasts. The emulator launcher generates temporary rules under `.dart_tool` so the repository can delete the forecast and activity documents. Deployed rules block those deletes.

The operation is online because the current repository uses Firestore transactions. Repeating a load uses the same harvest IDs; cleanup should only run in the isolated emulator project. Offline display uses Firestore's persistent cache after a complete server read. Verify it on a device by opening the outlook online, enabling airplane mode, restarting, and checking the displayed values before and after reconnecting.
