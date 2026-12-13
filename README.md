# Cacao Origin (TSAMSI)

## Download the Android app

**[Download TSAMSI 1.0.0 build 13](https://github.com/anderys-dotcom/cacao_app_proj/releases/download/v1.0.0-test.20261214.4/TSAMSI-1.0.0-build13.apk)**

This testing build supports Android ARM64, ARMv7 and x86_64 devices. See the [release and installation guide](docs/releases/README.md) for the checksum, installation steps and known limitations. Read the [build 13 notes](docs/releases/build-13.md) or [browse all releases](https://github.com/anderys-dotcom/cacao_app_proj/releases).

TSAMSI is an Android Flutter app for staff at a cacao cooperative or tablea producer. It tracks purchases from requisition through cash reconciliation and physical delivery. Staff can follow wet beans through fermentation and drying, record finished tablea and packaging use, inspect suppliers, and estimate future harvests from recorded history.

[Run the app](#run-the-app) · [Staff workflows](#staff-workflows) · [Architecture](#architecture) · [Firestore model reference](#firestore-model-reference) · [Tests](#tests) · [Documentation](docs/README.md)

Application code is grouped by feature in `lib/features/`. Shared models and repositories live in `lib/models/` and `lib/data/`. Flutter tests follow the corresponding feature under `test/features/`. Release instructions live in `docs/releases/`, and guided workflow checks live in `docs/dry-run/`.

## Run the app

Use Flutter with Dart `^3.14.0`, an Android toolchain compatible with the project's Java and Kotlin target of 17, and an Android device or emulator. The package is `cacao_app_prototype`, version `1.0.0+13`. Run these commands from the project root and replace `ANDROID_DEVICE_ID` with the ID listed by Flutter. [Package manifest](pubspec.yaml) · [Android build configuration](android/app/build.gradle.kts)

```sh
flutter doctor
flutter pub get
flutter devices
flutter run -d ANDROID_DEVICE_ID
```

Android initializes Firebase project `cacao-app-9e4c8` for package `com.example.cacao_app_prototype`, using the `(default)` Firestore database in `asia-southeast1`. The checkout also contains iOS, macOS, Windows and web runners. Android is the configured Firebase target. [Firebase setup for collaborators](docs/getting-started/firebase-setup.md) · [Project configuration](firebase.json) · [Startup](lib/main.dart)

Sign in with the email and password of a Firebase Authentication account that has a matching `users/{uid}` staff profile. The gate restores an existing session and offers retry or sign-out if the profile cannot load. An existing administrator can invite a procurement officer from **Profile → Add user**. The app creates the Auth account in a secondary Firebase app, writes the profile and username lookup, and sends a password setup email. The first administrator needs an existing account and an admin profile. [Staff gate](lib/main.dart) · [Onboarding implementation](lib/features/profile/staff_onboarding.dart)

## Staff workflows

### Home, access and administration

Home links to Manage Inventory, Requisitions, Purchasing, Receiving, Supplier Quality and Harvest Outlook. The bottom bar opens Home, Alerts and Profile. Recent activity opens the underlying record when available. The forecast banner on Home uses sample figures. Open **Harvest Outlook** for the calculation based on stored harvests. [Dashboard](lib/features/home/presentation/home_screen.dart)

| Person | Responsibilities in the app |
| --- | --- |
| Procurement officer | Creates and edits requisition drafts, submits them and marks approved requisitions purchased. Can start a draft from a low-stock alert. |
| Manager | Reviews submitted requisitions and can authorize a cash difference with a reason. |
| Administrator | Has the same review and cash override permissions as a manager. Invites officers, maintains directories and catalog items, and manages application settings. |
| All staff | View operational records, work on purchase assignments and deliveries, maintain stock, record inspections and harvests, and manage their own profile and alert preferences. |
| Named participants | Suppliers, consolidators and cashiers are directory records. A review stores the manager's name and the signed-in recorder's UID separately. |

Staff can edit their display name, co-op, phone and avatar, change their password or request a reset. The inbox supports filters, related-record navigation and read status. Preferences cover requisitions, low stock, fermentation and quality. System alerts always pass the preference filter. Activity history supports filtering and paging. The rules allow staff to read their own events and events tied to an existing requisition. [Profile](lib/features/profile/presentation/profile_screen.dart) · [Alerts](lib/features/alerts/presentation/alerts_screen.dart) · [Activity](lib/features/activity/presentation/activity_screen.dart)

### Requisition, purchase and delivery

| Stage | Staff action and resulting record |
| --- | --- |
| 1. File | An officer selects a low-stock, urgent, lean-season stockpile or weekly trigger, adds items, quantities and estimated prices, then saves a numbered draft and submits it. The detail view can print or save/share the requisition PDF. |
| 2. Review | A manager or admin approves, returns for revision, or cancels a submitted request. Approval requires a signed JPEG and a reviewer other than the preparer. Returns and cancellations require a reason. |
| 3. Purchase | Staff assign an approved request, record the cash advance and cashier, and enter purchased lines with actual quantities and prices. Cash issuance and receipt entry are logged. An officer can mark purchasing done once an issued assignment has at least one receipt line. |
| 4. Reconcile cash | The difference is issued cash minus saved receipt total minus returned cash. It must be zero unless a manager or admin records a reason. The assignment stores the signed difference and the authorizing account. Reconciling the last open assignment closes the requisition financially. |
| 5. Receive goods | Receiving lists outstanding lines on purchased or reconciled requests. Staff compare purchased, delivered and remaining quantities and record each arrival. Ordinary catalog deliveries post the accepted quantity to stock at this step. Previously posted legacy purchases are excluded to prevent a second stock entry. |
| 6. Receive wet beans | Staff select a box and a 5-, 6- or 7-day duration. Each wet delivery opens a fermentation batch linked to its receipt. The receipt tracks partial deliveries and excess weight. After an arrival, staff can close a short delivery with an explanation. Fermented stock is posted when the batch is completed. |

A requisition can have several assignments, and a single printed receipt number can cover several item lines. Each physical arrival belongs to a specific receipt line. This lets staff answer two different questions about the same purchase. The assignment shows how much cash was accounted for, and its receiving records show how much product arrived. [Requisition screens](lib/features/requisitions/presentation/) · [Receiving screen](lib/features/receiving/presentation/receiving_screen.dart) · [Workflow writes](lib/data/requisitions_repository.dart)

### Inventory and production

The inventory landing screen has **Summary**, **In progress**, **Alerts** and **History** tabs. Staff can search and filter stock by status, inspect bean, tablea and packaging balances, and open an item to see its movements. Inventory settings provides camera scanning, manual item-code lookup and count history. The **Export reports** menu currently opens an on-screen stock report with item counts and separate totals for weight and pieces. [Inventory home](lib/features/inventory/presentation/inventory_home_view.dart) · [Item, scanner and report screens](lib/features/inventory/presentation/inventory_screen.dart)

| Operation | Effect on stock |
| --- | --- |
| Manual movement | Staff record a positive quantity, direction and reason. A dispatch is limited by stock on hand. Undoing an eligible movement writes a linked movement in the opposite direction and preserves the original entry. Low stock includes equality with the reorder level. |
| Fermentation | Wet beans stay in a timed batch with a display code and box. Staff see due batches in the app, and Android can schedule a local reminder. Completion records final weight, credits the selected fermented bean item and links the stock movement to its batch. |
| Sun drying | Starting a drying run consumes fermented stock. Completing it credits dried beans, records output weight and makes weight loss traceable. Output cannot exceed input. |
| Tablea production | Starting a run consumes allocated beans. Finishing it consumes matching pouches and stickers and credits finished pieces. For sized products, 75 g or 120 g packaging must match the tablea, with one pouch and one matching regular or fermented sticker per piece. The matcher also supports legacy unsized sets. Runs have in-progress and completed states. |
| Monthly count | The checklist compares counts against the current catalog. Staff enter physical quantities and explain variances. A difference creates a linked adjustment movement. The checklist shows completion once each current item has a count for the month. |

Balances are tracked per catalog item. The movement history provides traceability, with FIFO source-lot allocation for production and storage batch locations for dried beans. [Inventory writes](lib/data/inventory_repository.dart) · [Product matching](lib/features/inventory/product_match.dart) · [Counts, production and drying screens](lib/features/inventory/presentation/inventory_workflows_screen.dart)

### Suppliers, inspections and harvest outlook

**Supplier Quality.** Staff maintain regular and non-regular supplier contacts and record inspected and defective weights. The inspection grade uses the delivery's defect fraction. The supplier grade pools the five most recent inspections by inspection date, dividing their total defective weight by their total inspected weight. The default cutoffs are A below 5%, B from 5% to under 10%, C from 10% to under 15%, and D from 15%. Configured grading settings override the defaults. An inspection, the supplier's updated grade and an activity entry are saved together. [Grading logic](lib/core/grading.dart) · [Quality repository](lib/data/quality_repository.dart)

**Harvest Outlook.** Staff enter a combined monthly harvest total in kilograms. For each of the next three calendar months, the calculator sums observations by historical month, then averages totals for that calendar month across prior years. It excludes the current, incomplete month. A recorded zero contributes to the average, missing history yields no estimate, and one matching year is flagged as low confidence. Staff can save eligible months. An administrator can override a saved prediction and set purchasing demand and season. Recalculation preserves manual predictions. During a staff session, a lean forecast below planned demand raises a stockpile alert in Purchasing reminders. [Calculator](lib/features/forecast/domain/harvest_forecast_calculator.dart) · [Outlook screen](lib/features/forecast/presentation/forecast_screen.dart) · [Forecast repository](lib/data/forecasting_repository.dart)

**Archived prototypes.** The former process-entry and telemetry screens were removed during cleanup. Operational fermentation, drying and production use the inventory workflows above. [Prototype notes](docs/archive/process-and-telemetry-prototypes.md)

## Architecture

| Location | Responsibility |
| --- | --- |
| [App entry point](lib/main.dart) | Initializes Firebase and Firestore caching on Android, creates the Riverpod scope, applies the Material theme and registers routes. |
| [Shared code](lib/core/) | Staff session and providers, supplier service injection, entity navigation, grading and weight helpers, theme and reusable widgets. |
| [Feature modules](lib/features/) | Screens grouped by staff workflow, forecast calculator, requisition PDF generation, scan capture, numbering and fermentation notifications. |
| [Repositories](lib/data/) | Typed Firestore reads, snapshot streams, batched writes, transactions and activity logging. |
| [Models](lib/models/) | Dart document types, Firestore converters, nested preference map and enum wire values. |
| [PDF assets](assets/pdf/) | Bundled regular and bold Roboto fonts and license for requisition PDFs. |
| [Firebase rules](firestore.rules) and [indexes](firestore.indexes.json) | Staff access and workflow write constraints, composite query indexes and the scan payload index exemption. |

Named routes are `/`, `/home`, `/inventory`, `/purchasing`, `/receiving`, `/suppliers`, `/forecast`, `/alerts`, `/profile` and `/activity`. Both entry routes use the staff gate. The dashboard opens requisitions directly with a widget route. Detail views, forms, reports and scans open from their parent feature.

**Persistence and device services.** Firebase Authentication manages credentials. Cloud Firestore holds operational data and uses persistent Android caching with unlimited cache size. Some screens show cached results or pending writes. Server-only harvest history, Firestore transactions and the first requisition device-code claim require connectivity. SQLite stores device numbering and review drafts with captured pages. A requisition number includes the reserved device code, date and sequence. A fermentation display code includes the day, a device letter and a daily counter. [Numbering](lib/features/requisitions/requisition_number.dart) · [Batch codes](lib/features/inventory/batch_code.dart) · [Review draft storage](lib/features/requisitions/scan_capture_service.dart)

Flutter and Material provide the UI, Riverpod supplies state and dependencies, and `sqflite` handles local tables. `mobile_scanner` reads inventory codes. `image_picker` and `flutter_image_compress` handle images, `pdf` and `printing` generate and share PDFs, and `flutter_local_notifications` and `timezone` schedule fermentation reminders. Firebase App Check is declared in the manifest and has no activation call in startup. [Dependency versions](pubspec.lock)

### Repository responsibilities

| Repository or service | Data and operations |
| --- | --- |
| [UsersRepository](lib/data/users_repository.dart) | Staff profiles, username lookups, profile and preference updates, setting reads and activity queries. |
| [InventoryRepository](lib/data/inventory_repository.dart) | Catalog, reorder points, stock balances and movements, reversals, monthly counts, fermentation, drying and production. |
| [RequisitionsRepository](lib/data/requisitions_repository.dart) | Device-code claims, numbered requests, decisions and scans, assignments, receipts, cash reconciliation and physical deliveries. |
| [SuppliersRepository](lib/data/suppliers_repository.dart) | Supplier and assignment directory reads, including walk-in supplier setup and consolidator and cashier lookups. |
| [QualityRepository](lib/data/quality_repository.dart) | Inspection history, grading cutoffs and inspection saves. |
| [ForecastingRepository](lib/data/forecasting_repository.dart) | Harvest observations, full server history, calculated baselines, manual predictions, demand planning and stockpile alerts. |
| [AlertsRepository](lib/data/alerts_repository.dart) | Per-user inbox, read status, alert creation and due-fermentation checks. |
| [ActivityLogService](lib/data/activity_log_service.dart) | Appends actor, target, description and timestamp to an operation's batch or transaction. |

## Firestore model reference

The tables group the 25 document models by workflow. The path gives the document key. Field types are Dart types used by the converters, and `?` means nullable. Some non-null properties have defaults for older documents. The model links include the exact serialization and default values.

Weights use integer grams, inventory quantities use the item's `g` or `pcs` unit, money uses integer Philippine centavos, and monthly keys use `YYYY-MM`. New weight-based purchase prices are per kilogram. The line amount in centavos is grams × price per kg ÷ 1,000, rounded to the nearest centavo. Historical lines without a pricing unit use their stored per-unit price. Names recorded alongside IDs preserve the label used at the time of an event. [Purchase calculations](lib/features/requisitions/requisition_values.dart)

The main traceability chain runs from a request to the stock it produces. Solid links in this diagram show nested Firestore documents. Dotted links connect records by stored IDs or paths.

```mermaid
flowchart LR
    R[Requisition] --> A[Assignment]
    R --> V[Review]
    V -.-> S[Scan]
    A --> L[Receipt line]
    L --> D[Receiving]
    D -. wet beans .-> F[Fermentation batch]
    D -. stock delivery .-> M[Stock movement]
    F -. completion .-> M
    DR[Drying run] -.-> M
    PR[Production run] -.-> M
    C[Stock count] -. adjustment .-> M
    M -.-> I[Inventory item]
```

### Staff, settings and activity

| Model and document path | Purpose | Document fields by type |
| --- | --- | --- |
| [AppUser](lib/models/app_user.dart)<br>`users/{uid}` | Staff identity, role and personal preferences. The UID is the Auth account key. | `String` `name`, `username`, `email`<br>`UserRole` `role`<br>`Timestamp` `createdAt`<br>`String?` `phone`, `coOpName`, `avatarBase64`<br>`NotificationPreferences` `notificationPreferences` |
| [UsernameEntry](lib/models/username_entry.dart)<br>`usernames/{username}` | Username lookup pointing to the staff UID and email. | `String` `email`, `uid` |
| [AppSetting](lib/models/app_setting.dart)<br>`settings/{key}` | Numeric configuration keyed by the setting's wire value. | `num` `value`<br>`String` `updatedBy`<br>`Timestamp` `updatedAt` |
| [AppAlert](lib/models/app_alert.dart)<br>`alerts/{id}` | Inbox message for one user with read status and an optional navigation target. | `String` `userId`, `title`, `message`<br>`AlertType` `type`<br>`String?` `targetType`, `targetId`<br>`bool` `isRead`<br>`Timestamp` `createdAt` |
| [ActivityLog](lib/models/activity_log.dart)<br>`activityLogs/{id}` | Append-only audit event with optional before and after values. | `String?` `userId`, `entityId`<br>`String` `action`, `entityType`, `description`<br>`Map<String, dynamic>?` `oldValues`, `newValues`<br>`Timestamp` `createdAt` |

### Purchasing and receiving

In these paths, `R` is `requisitions/{requisitionId}`, `A` is `R/assignments/{assignmentId}`, and `L` is `A/receipts/{receiptId}`. Review scans live in a top-level collection and reference their review and request by ID.

| Model and document path | Purpose | Document fields by type |
| --- | --- | --- |
| [Requisition](lib/models/requisition.dart)<br>`requisitions/{id}` | Request header. Revision and child IDs track changes across workflow steps. | `String` `requisitionNo`, `preparedBy`, `preparedByName`, `notes`<br>`RequisitionTriggerType` `triggerType`<br>`RequisitionStatus` `status`<br>`Timestamp` `createdAt`<br>`List<String>?` `itemIds`, `assignmentIds`<br>`int` `openAssignmentCount`, `revision`<br>`String?` `lastAssignmentId` |
| [RequisitionItem](lib/models/requisition_item.dart)<br>`R/items/{id}` | Requested item, estimated price and unit. Wet bean lines use the purchase item ID and kind. | `String` `itemId`, `itemName`<br>`int` `quantityRequested`, `estimatedUnitPrice`<br>`String?` `pricingUnit`, `kind` |
| [RequisitionReview](lib/models/requisition_review.dart)<br>`R/reviews/{id}` | Decision for a review round, including recorded manager and ordered scan IDs. | `ReviewDecision` `decision`<br>`String` `reviewerName`, `recordedBy`, `remarks`<br>`List<String>` `scanIds`<br>`Timestamp` `decidedAt` |
| [Scan](lib/models/scan.dart)<br>`scans/{id}` | One signed-page image. Each JPEG is limited to 400,000 bytes before base64 encoding. | `String` `requisitionId`, `reviewId`, `mimeType`, `dataBase64`<br>`int` `page`<br>`Timestamp` `createdAt` |
| [RequisitionAssignment](lib/models/requisition_assignment.dart)<br>`R/assignments/{id}` | Buyer and supplier assignment, advance, cashier names, receipt IDs and returned cash. | `String` `consolidatorId`, `consolidatorName`, `supplierId`, `supplierName`<br>`Timestamp` `assignedAt`<br>`AssignmentStatus` `status`<br>`List<String>?` `receiptIds`, `reconciledReceiptIds`<br>`int?` `amountIssued`, `amountReturned`<br>`String?` `issuedByName`, `issuedRecordedBy`, `acknowledgmentReceiptNo`, `reconciledByName`, `reconciledRecordedBy`<br>`Timestamp?` `issuedAt`, `reconciledAt` |
| [AssignmentReceipt](lib/models/assignment_receipt.dart)<br>`A/receipts/{id}` | One purchased item. Tracks cumulative deliveries and short-delivery closure. | `String` `receiptNo`, `itemId`, `itemName`<br>`int` `quantity`, `unitPrice`, `receivedQuantity`<br>`String?` `pricingUnit`, `kind`, `deliveryCloseNote`, `deliveryClosedBy`, `lastReceivingId`<br>`bool` `deliveryClosed`<br>`Timestamp?` `deliveryClosedAt` |
| [PurchaseReceiving](lib/models/purchase_receiving.dart)<br>`L/receivings/{id}` | One physical arrival for a purchased line, optionally linked to fermentation. | `int` `quantity`<br>`String` `recordedBy`, `note`<br>`Timestamp` `receivedAt`<br>`String?` `fermentationBatchId` |

### Stock, fermentation and production

| Model and document path | Purpose | Document fields by type |
| --- | --- | --- |
| [InventoryItem](lib/models/inventory_item.dart)<br>`inventoryItems/{id}` | Catalog definition, packaging identity, current balance and reorder point. | `String` `name`<br>`InventoryCategory` `category`<br>`InventoryVariant` `variant`<br>`int?` `sizeG`<br>`InventoryVariant?` `productVariant`<br>`InventoryUnit` `unit`<br>`int` `quantityOnHand`, `reorderLevel`<br>`String?` `lastMovementId`<br>`bool` `isDemo` |
| [StockMovement](lib/models/stock_movement.dart)<br>`stockMovements/{id}` | Incoming or outgoing ledger entry with optional references to the operation that caused it. | `String` `itemId`, `itemName`, `userId`, `reason`<br>`StockMovementType` `type`<br>`int` `quantity`<br>`String?` `receiptPath`, `receivingId`, `batchCode`, `fermentationBatchId`, `reversalOf`, `stockCountId`, `productionRunId`, `dryingRunId`<br>`int?` `purchaseTotal`<br>`bool` `isDemo`<br>`Timestamp` `createdAt` |
| [FermentationBatch](lib/models/fermentation_batch.dart)<br>`fermentationBatches/{id}` | Timed wet batch, box, purchase reference, actual yield and resulting movement. | `String` `userId`<br>`int` `wetWeightG`, `durationHours`<br>`Timestamp` `startedAt`, `endsAt`<br>`FermentationStatus` `status`<br>`String?` `supplier`, `purchaseRef`, `receiptPath`, `boxNumber`, `stockMovementId`, `batchCode`<br>`int?` `purchaseWeightG`, `varianceG`, `finalWeightG`<br>`Timestamp?` `completedAt`<br>`bool` `isDemo` |
| [DryingRun](lib/models/drying_run.dart)<br>`dryingRuns/{id}` | Fermented input, dried output and movements for one drying cycle. | `String` `userId`, `fermentedItemId`<br>`DryingStatus` `status`<br>`Timestamp` `startedAt`<br>`int` `inputWeightG`<br>`Timestamp?` `completedAt`<br>`String?` `driedItemId`<br>`int?` `outputWeightG`<br>`List<String>` `movementIds`<br>`bool` `isDemo` |
| [ProductionRun](lib/models/production_run.dart)<br>`productionRuns/{id}` | Bean and packaging consumption and finished tablea quantities for one posting. | `String` `userId`, `driedBeanItemId`, `pouchItemId`, `stickerItemId`, `tableaItemId`<br>`Timestamp` `createdAt`<br>`int` `driedBeanWeightG`, `pouchCount`, `stickerCount`, `tableaCount`<br>`List<String>` `movementIds`<br>`bool` `isDemo` |
| [StockCount](lib/models/stock_count.dart)<br>`stockCounts/{id}` | Physical count and investigation. The stored difference is counted quantity minus system quantity. | `String` `itemId`, `userId`<br>`Timestamp` `countedAt`<br>`int` `systemQuantity`, `countedQuantity`, `difference`<br>`String?` `investigationNote`, `adjustmentMovementId`<br>`bool` `isDemo` |

### Supplier directory and quality

| Model and document path | Purpose | Document fields by type |
| --- | --- | --- |
| [Supplier](lib/models/supplier.dart)<br>`suppliers/{id}` | Contact details, regular status and grade from recent inspections. | `String` `name`<br>`String?` `phone`, `address`<br>`bool` `isRegular`<br>`SupplierGrade?` `currentGrade` |
| [Consolidator](lib/models/consolidator.dart)<br>`consolidators/{id}` | Purchasing intermediary available for assignment while active. | `String` `name`<br>`String?` `phone`<br>`bool` `isActive` |
| [Cashier](lib/models/cashier.dart)<br>`cashiers/{id}` | Active or inactive name for cash issuance and reconciliation. | `String` `name`<br>`bool` `isActive` |
| [Inspection](lib/models/inspection.dart)<br>`inspections/{id}` | Delivery sample, defect weight and grade, optionally linked to a receipt. | `String` `supplierId`, `supplierName`, `inspectedBy`<br>`String?` `receiptPath`<br>`int` `totalWeightG`, `defectiveWeightG`<br>`SupplierGrade` `grade`<br>`Timestamp` `inspectedAt` |

### Harvest and forecasts

| Model and document path | Purpose | Document fields by type |
| --- | --- | --- |
| [HarvestRecord](lib/models/harvest_record.dart)<br>`harvestRecords/{id}` | Monthly observation, optionally attributable to one supplier. | `String?` `supplierId`<br>`String` `periodMonth`, `recordedBy`<br>`int` `weightG`<br>`Timestamp` `recordedAt` |
| [Forecast](lib/models/forecast.dart)<br>`forecasts/{periodMonth}` | Monthly baseline, effective prediction, source and optional planning values. | `int?` `calculatedSupplyG`, `expectedDemandG`, `actualSupplyG`<br>`int` `predictedSupplyG`<br>`ForecastSource` `source`<br>`String?` `adjustedBy`, `adjustmentNote`<br>`SeasonType?` `seasonType`<br>`Timestamp` `generatedAt` |
| [StockpileAlert](lib/models/stockpile_alert.dart)<br>`stockpileAlerts/{forecastId}` | Shortfall snapshot keyed by forecast month, with optional acknowledgment and requisition link. | `String` `message`<br>`int` `shortfallG`<br>`StockpileAlertStatus` `status`<br>`Timestamp` `createdAt`<br>`String?` `acknowledgedBy`, `requisitionId`<br>`Timestamp?` `acknowledgedAt` |

`NotificationPreferences` is embedded in `AppUser`. Its four boolean fields are `requisitions`, `lowStock`, `fermentation` and `quality`, each defaulting to true. The additional `deviceCodes/{code}` collection stores `registeredBy` and `createdAt` for each reserved requisition numbering code and is accessed directly by the requisition repository. [Profile model](lib/models/app_user.dart) · [Device-code reservation](lib/data/requisitions_repository.dart)

### Stored enum values

Enum values are serialized as the strings below. `SettingKey` values are document IDs. [Dart enum definitions](lib/models/firestore_enums.dart)

| Enum | Wire values |
| --- | --- |
| `UserRole` | `admin`, `manager`, `procurement_officer` |
| `SettingKey` | `alert_coverage_threshold`, `forecast_horizon_months`, `grade_a_max_defect`, `grade_b_max_defect`, `grade_c_max_defect` |
| `InventoryCategory` | `bean`, `tablea`, `packaging` |
| `InventoryVariant` | `dried`, `fermented`, `fermented_tablea`, `regular_tablea`, `pouch`, `sticker` |
| `InventoryUnit` | `g`, `pcs` |
| `StockMovementType` | `in`, `out` |
| `FermentationStatus` | `fermenting`, `done` |
| `DryingStatus` | `drying`, `done` |
| `RequisitionTriggerType` | `low_stock_alert`, `urgent_request`, `lean_season_stockpile`, `weekly_schedule` |
| `RequisitionStatus` | `draft`, `submitted`, `approved`, `denied`, `cancelled`, `purchased`, `reconciled` |
| `ReviewDecision` | `approved`, `returned_for_revision`, `cancelled`, `denied` (legacy) |
| `AssignmentStatus` | `assigned`, `issued`, `reconciled` |
| `SupplierGrade` | `A`, `B`, `C`, `D` |
| `ForecastSource` | `calculated`, `manual` |
| `SeasonType` | `peak`, `normal`, `lean` |
| `StockpileAlertStatus` | `active`, `acknowledged`, `resolved` |
| `AlertType` | `requisition`, `low_stock`, `fermentation`, `quality`, `system` |

## Tests

Run the analyzer and checked-in Dart unit and widget suites from the project root.

```sh
flutter analyze
flutter test
```

| Suite | What it exercises | How to run |
| --- | --- | --- |
| [Dart and widget tests](test/) | Model conversion, grading, weights and pricing, forecast calculation, permissions shown in the UI, PDFs, receiving, counts, inventory and profile screens. | `flutter test`, or target a file such as `flutter test test/features/receiving/wet_receiving_test.dart`. |
| [Auth and Firestore rule suites](test/rules/) | Requisition transitions, inventory writes, staff profile changes, alerts and activity access. | Run with the Firebase CLI, Node.js and Auth/Firestore emulators. Use a fresh emulator session per suite to isolate fixtures. See the example below. |
| [Forecast rules](test/firestore/forecast_rules.test.cjs) | Forecast creation, recalculation and role restrictions on overrides. | Uses project `demo-cacao-forecast`. The suite requires `firebase` and `@firebase/rules-unit-testing` on Node's module path. |
| [Example-data test](test/replace_demo_with_examples.test.mjs) | Replacement and preservation of example records in the Firestore emulator. | Run with `node --test test/replace_demo_with_examples.test.mjs` inside a fresh Firestore emulator session for `demo-cacao-req`. |
| [Android integration tests](integration_test/) | Offline numbering, requisition and dry purchasing flows, wet purchasing, receiving, and fermentation completion. | Run `flutter test integration_test -d ANDROID_DEVICE_ID` with Auth and Firestore emulators for `demo-cacao-req`. See the [Infinix PowerShell setup](docs/archive/test-data.md#final-infinix-verification) for a physical device. |

For example, this runs the requisition rules suite against isolated emulator data. Auth uses port 9099 and Firestore uses 8080. The Android requisition integration test reaches the host at `10.0.2.2` by default and accepts an `EMULATOR_HOST` Dart define. [Emulator configuration](firebase.json)

```sh
firebase emulators:exec --only auth,firestore --project demo-cacao-req "node --test test/rules/requisitions.test.mjs"
```

## Project guides and example data

- **Firebase access and configuration.** Project access, Android configuration, staff sign-in prerequisites and rules deployment are documented in the [collaborator setup guide](docs/getting-started/firebase-setup.md).
- **Feature history and scenarios.** The feature audit records the implementation and the latest local verification. Its test-data companion lists scenarios, expected results, and pending manual checks. [Feature audit](docs/archive/feature-audit.md) · [Test scenarios](docs/archive/test-data.md)
- **Workflow notes.** The project includes guides for [stock movements](docs/features/manual-stock-movements.md), [scanning and reports](docs/features/inventory-scan-and-reports.md), [drying](docs/features/drying-runs.md), [supplier quality](docs/features/supplier-contacts-and-quality.md), [harvest forecasting](docs/features/harvest-history-and-forecast.md), [staff profiles](docs/features/staff-access-and-profile.md), [alerts](docs/features/alerts-inbox-and-preferences.md) and [activity history](docs/features/activity-history.md).
- **Example-data maintenance.** One tool previews replacement of demo records and requires the preview digest to apply it. A separate reset tool replaces business records while preserving staff accounts and profiles. The Android cleanup script clears local Firestore cache, numbering and review drafts. These are maintenance operations on existing data, independent of app setup and testing. [Demo replacement](tool/replace_demo_with_examples.mjs) · [Business-data reset](tool/reset_with_examples.mjs) · [Android local cleanup](scripts/clear_example_local_data.ps1)
