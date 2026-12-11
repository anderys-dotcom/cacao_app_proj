# 1. Overview

This application manages cacao cooperative staff, supplier quality, purchasing requisitions, deliveries, inventory, cacao processing, harvest forecasts, and operational alerts. Its primary store is Cloud Firestore, with one document per top-level record and nested requisition workflow collections. Firebase Authentication supplies staff identities; Firestore user profiles hold application roles and preferences. Image and signature evidence is stored as Base64 in Firestore documents, and no app-managed Cloud Storage or Realtime Database entity is present. There are 33 modeled entities (including Auth users) and 69 confirmed relationships; group the diagram into Users & Access, Suppliers & Quality, Purchasing, Inventory & Processing, and Forecasting & Alerts.

# 2. Entities

Notation: `?` means optional. Timestamps are Firestore timestamps; numeric types are integer unless stated otherwise. `PK` means document ID, `FK` means reference by stored ID/path. A field marked required is enforced by a validator or always written in the current shape; optional fields may be absent in legacy data. Some models permit additional legacy fields explicitly noted below.

## Users & Access

### AuthUser
- **Path pattern:** Firebase Authentication user (UID)
- **Type:** auth entity
- **Document ID strategy:** equals auth uid
- **Purpose:** Authenticates a staff member.
- **Fields:** `uid` string (PK); `email` string; Auth-managed credentials/provider metadata (not modeled in Firestore).
- **Shape variants:** Auth record can exist before or without an app profile.

### UserProfile
- **Path pattern:** `users/{uid}`
- **Type:** top-level collection
- **Document ID strategy:** equals auth uid
- **Purpose:** Stores staff identity, role, active status, contact and notification preferences.
- **Fields:**

| field name | type | required/optional | notes |
|---|---|---|---|
| uid | string | required | PK, equals AuthUser.uid; derived from doc ID |
| name | string | required | |
| username | string | required | Unique through UserName.username/doc ID |
| email | string | required | |
| role | string | required | enum: `admin`, `manager`, `procurement_officer` |
| createdAt | timestamp | required | |
| isActive | bool | optional | defaults true |
| phone | string | optional | |
| coOpName | string | optional | |
| avatarBase64 | string | optional | Inline image data, not Storage |
| notificationPreferences.requisitions | bool | optional | defaults true |
| notificationPreferences.lowStock | bool | optional | defaults true |
| notificationPreferences.fermentation | bool | optional | defaults true |
| notificationPreferences.quality | bool | optional | defaults true |

- **Shape variants:** older profiles can omit active status and notification preferences; preferences default true in the client.

### UserName
- **Path pattern:** `usernames/{username}`
- **Type:** top-level collection
- **Document ID strategy:** slug (username)
- **Purpose:** Reserves a username and maps it to a staff UID and email.
- **Fields:** `username` string (PK, doc ID); `uid` string (FK → UserProfile/AuthUser); `email` string.
- **Shape variants:** none identified.

### DeviceCode
- **Path pattern:** `deviceCodes/{code}`
- **Type:** top-level collection
- **Document ID strategy:** slug (8 characters, pattern `^[A-Z2-9]{8}$`)
- **Purpose:** Records a one-time device registration code claimant.
- **Fields:** `code` string (PK); `registeredBy` string (FK → AuthUser/UserProfile); `createdAt` timestamp.
- **Shape variants:** none identified.

### AppSetting
- **Path pattern:** `settings/{setting}`
- **Type:** top-level collection
- **Document ID strategy:** slug from enum `SettingKey`
- **Purpose:** Stores an application-wide numeric setting and its audit metadata.
- **Fields:** `setting` string (PK; allowed values from `SettingKey`); `value` number; `updatedBy` string (FK → AuthUser/UserProfile); `updatedAt` timestamp.
- **Shape variants:** none identified.

### Consolidator
- **Path pattern:** `consolidators/{id}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID or chosen stable ID (no enforced strategy found)
- **Purpose:** Stores an active/inactive named purchasing consolidator.
- **Fields:** `id` string (PK); `name` string; `phone` string?; `isActive` bool.
- **Shape variants:** none identified.

### Cashier
- **Path pattern:** `cashiers/{id}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID or chosen stable ID (no enforced strategy found)
- **Purpose:** Stores a named cashier directory entry.
- **Fields:** `id` string (PK); `name` string; `isActive` bool.
- **Shape variants:** none identified.

## Suppliers & Quality

### Supplier
- **Path pattern:** `suppliers/{supplierId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID or chosen stable ID (walk-in supplier uses a constant ID)
- **Purpose:** Stores supplier contact, approval, and denormalized quality summary.
- **Fields:** `supplierId` string (PK); `name` string; `phone` string?; `address` string?; `isRegular` bool; `currentGrade` string? (enum: `A`, `B`, `C`); `isApproved` bool; `approvedBy` string? (FK → AuthUser/UserProfile); `approvedAt` timestamp?; `approvalNote` string?; `defectRateBps` int?; `defectSampleCount` int?; `lastInspectionAt` timestamp?; `lastQualityWriteId` string? (FK → Inspection).
- **Shape variants:** quality and approval summary properties may be absent on older supplier documents. `Walk-in` display label is rewritten by client model.

### Inspection
- **Path pattern:** `inspections/{inspectionId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID; some workflows use deterministic IDs
- **Purpose:** Stores supplier quality inspections and dry/wet purchase pickup inspection events.
- **Fields:** `inspectionId` string (PK); `supplierId` string (FK → Supplier); `supplierName` string (denormalized); `receiptPath` string? (FK path to AssignmentReceipt); `defectRateBps` int?; `acceptedThroughG` int?; `inspectedBy` string (FK → AuthUser/UserProfile); `totalWeightG` int; `defectiveWeightG` int; `grade` string (enum `A`, `B`, `C`); `inspectedAt` timestamp; `stage` string? (pickup discriminator); `beanType` string? (`dry` or `wet`); `requisitionId` string? (FK → Requisition); `assignmentId` string? (FK → Assignment); `quoteId` string? (FK → SupplierQuote); `consolidatorName` string? (denormalized); `receiptId` string? (FK → AssignmentReceipt); `reinspectionOf` string?; `previousInspectionId` string? (self-FK); `replacedAt` timestamp?; `signatureScanId` string? (FK → InspectionEvidence); `totalWeightG` int (pickup measurement); `acceptedWeightG` int?; `rejectedWeightG` int?; `outcome` string? (enum: `accepted`, `partiallyAccepted`, `rejected`); `moldWeightG` int?; `insectWeightG` int?; `moistureIssue` bool?; `foreignMatterWeightG` int?; `replacementRequired` bool?; `notes` string?; `supplierSignatureName` string?; `goodPodWeightG` int?; `defectivePodWeightG` int?; `hiddenDefectWeightG` int?; `extractedBeanWeightG` int?; `defectRateBps` int? (wet derived value); `wetLineId` string? (FK → RequisitionItem); `receiptId` string? (FK → AssignmentReceipt).
- **Shape variants:** (1) supplier-grade inspection with supplier/weights/grade and optional receipt path; (2) dry pickup (`stage=pickup`, `beanType=dry`) with outcome/defect/signature and requisition/assignment/quote links; (3) wet pickup (`stage=pickup`, `beanType=wet`) with pod weight fields, wet line and optional receipt. The repeated names above describe mutually exclusive/overlaid shape fields; `totalWeightG`, `defectRateBps`, and `receiptId` have variant-dependent meaning.

### InspectionEvidence
- **Path pattern:** `inspections/{inspectionId}/evidence/{scanId}`
- **Type:** subcollection
- **Document ID strategy:** fixed slug `signature`
- **Purpose:** Stores the dry pickup supplier signature image inline.
- **Fields:** `scanId` string (PK); `mimeType` string; `dataBase64` string.
- **Shape variants:** only signature evidence is supported.

## Purchasing

### Requisition
- **Path pattern:** `requisitions/{requisitionId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID
- **Purpose:** Stores a purchasing request header, workflow state, and denormalized child summaries.
- **Fields:** `requisitionId` string (PK); `requisitionNo` string (unique business number); `triggerType` string (enum values include manual, stockpile/weekly planning sources); `preparedBy` string (FK → AuthUser/UserProfile); `preparedByName` string (denormalized); `status` string (workflow enum); `notes` string; `createdAt` timestamp; `itemIds` array<string> (IDs → RequisitionItem, optional for legacy); `assignmentIds` array<string> (IDs → Assignment); `openAssignmentCount` int; `lastAssignmentId` string? (FK → Assignment); `triggerSourceId` string? (source-document ID); `revision` int.
- **Shape variants:** legacy headers may omit `itemIds`, `assignmentIds`, counters, trigger source and revision; lines then must be enumerated by subcollection.

### RequisitionItem
- **Path pattern:** `requisitions/{requisitionId}/items/{lineId}`
- **Type:** subcollection
- **Document ID strategy:** generated ID, persisted in parent `itemIds` for newer headers
- **Purpose:** Stores a requested inventory item line and a snapshot of its display/pricing terms.
- **Fields:** `lineId` string (PK); `itemId` string (FK → InventoryItem); `itemName` string (denormalized); `quantityRequested` int; `estimatedUnitPrice` number; `pricingUnit` string? (enum-like `kg`, `pcs`, legacy); `kind` string? (wet/dry purchase discriminator).
- **Shape variants:** legacy lines may lack pricing unit and kind.

### RequisitionReview
- **Path pattern:** `requisitions/{requisitionId}/reviews/{round}`
- **Type:** subcollection
- **Document ID strategy:** slug `round-{revision}`
- **Purpose:** Stores a review decision for a requisition revision.
- **Fields:** `round` string (PK); `decision` string (enum: approved/rejected); `reviewerName` string; `recordedBy` string (FK → AuthUser/UserProfile); `scanIds` array<string> (IDs → Scan); `remarks` string; `decidedAt` timestamp.
- **Shape variants:** none identified.

### Assignment
- **Path pattern:** `requisitions/{requisitionId}/assignments/{assignmentId}`
- **Type:** subcollection
- **Document ID strategy:** generated ID
- **Purpose:** Assigns requested goods to a consolidator and supplier and tracks cash, quotes, pickup, and receipts.
- **Fields:** `assignmentId` string (PK); `consolidatorId` string (FK → Consolidator); `consolidatorName` string (denormalized); `supplierId` string (FK → Supplier); `supplierName` string (denormalized); `assignedAt` timestamp; `status` string (assignment workflow enum); `receiptIds` array<string>? (IDs → AssignmentReceipt); `reconciledReceiptIds` array<string>? (IDs → AssignmentReceipt); `amountIssued` int?; `issuedByName` string?; `issuedRecordedBy` string? (FK → AuthUser/UserProfile); `acknowledgmentReceiptNo` string?; `issuedAt` timestamp?; `amountReturned` int?; `reconciledByName` string?; `reconciledRecordedBy` string? (FK → AuthUser/UserProfile); `reconciledAt` timestamp?; `receiptTotalCentavos` int?; `cashDifferenceCentavos` int?; `cashOverrideBy` string? (FK → AuthUser/UserProfile); `cashOverrideReason` string?; `dryLineId` string? (FK → RequisitionItem); `dryItemId` string? (FK → InventoryItem); `agreedQuoteId` string? (FK → SupplierQuote); `agreedPricePerKg` int?; `agreedQuantityG` int?; `latestPickupInspectionId` string? (FK → Inspection); `dryPaymentInspectionId` string? (FK → Inspection); `wetPickupInspectionId` string? (FK → Inspection); `receiptTotalCentavos` int? (denormalized child aggregate).
- **Shape variants:** dry-purchase assignment adds dry line/item and quote/pickup links; wet purchase uses wet-pickup link; assignment may contain legacy omitted fields.

### SupplierQuote
- **Path pattern:** `requisitions/{requisitionId}/assignments/{assignmentId}/quotes/{quoteId}`
- **Type:** subcollection
- **Document ID strategy:** generated ID
- **Purpose:** Records a supplier quote for a dry purchase assignment.
- **Fields:** `quoteId` string (PK); `supplierId` string (FK → Supplier); `supplierName` string (denormalized); `quantityG` int; `status` string (enum: `requested`, `agreed`, `declined`); `notes` string; `recordedBy` string (FK → AuthUser/UserProfile); `createdAt` timestamp; `pricePerKg` int?; `agreedAt` timestamp?; `declineReason` string?; `agreementReference` string?.
- **Shape variants:** requested quote may omit agreement/decline fields.

### SupplierNotice
- **Path pattern:** `requisitions/{requisitionId}/assignments/{assignmentId}/supplierNotices/{kind}`
- **Type:** subcollection
- **Document ID strategy:** enum slug `cashAdvance` or `wetPickupCopy`
- **Purpose:** Records that the supplier was notified of cash advance or wet pickup information.
- **Fields:** `kind` string (PK/doc ID; enum `cashAdvance`, `wetPickupCopy`); `recordedBy` string (FK → AuthUser/UserProfile); `recordedAt` timestamp; `supplierId` string (FK → Supplier); `notifiedName` string; `method` string (enum `call`, `text`, `inPerson`).
- **Shape variants:** determined by notice kind.

### PurchaseEvidence
- **Path pattern:** `requisitions/{requisitionId}/assignments/{assignmentId}/purchaseEvidence/{evidenceId}`
- **Type:** subcollection
- **Document ID strategy:** fixed kind slug; receipt images use `receipt-{receiptId}`
- **Purpose:** Stores purchase-stage image evidence inline.
- **Fields:** `evidenceId` string (PK); `mimeType` string; `dataBase64` string; optional metadata varies by evidence kind (kind, linked receipt, creation/user metadata where written).
- **Shape variants:** cash release, supplier acknowledgment, wet pickup confirmation, or receipt image; permitted fields are controlled by rule helpers.

### AssignmentReceipt
- **Path pattern:** `requisitions/{requisitionId}/assignments/{assignmentId}/receipts/{receiptId}`
- **Type:** subcollection
- **Document ID strategy:** generated ID
- **Purpose:** Records a purchased line receipt and delivery reconciliation totals.
- **Fields:** `receiptId` string (PK); `receiptNo` string; `itemId` string (FK → InventoryItem); `itemName` string (denormalized); `quantity` int; `unitPrice` int; `pricingUnit` string? (enum `legacy`, `kg`, `pcs`); `kind` string? (e.g. wet beans); `receivedQuantity` int; `lastReceivingId` string? (FK → Receiving); `deliveryClosed` bool; `deliveryCloseNote` string?; `deliveryClosedBy` string? (FK → AuthUser/UserProfile); `deliveryClosedAt` timestamp?; `quoteId` string? (FK → SupplierQuote); `pickupInspectionId` string? (FK → Inspection).
- **Shape variants:** legacy receipts may omit optional discriminator, delivery, quote, and pickup fields; `receivedQuantity` defaults to zero and `deliveryClosed` false.

### Receiving
- **Path pattern:** `requisitions/{requisitionId}/assignments/{assignmentId}/receipts/{receiptId}/receivings/{receivingId}`
- **Type:** subcollection
- **Document ID strategy:** generated ID, also reused for linked storage/fermentation records in some workflows
- **Purpose:** Records one delivery event against a receipt, including quantity, discrepancy and storage details.
- **Fields:** `receivingId` string (PK); `quantity` int; `recordedBy` string (FK → AuthUser/UserProfile); `receivedAt` timestamp; `note` string; `fermentationBatchId` string? (FK → FermentationBatch); `beanType` string?; `supplierId` string? (FK → Supplier); `purchaseWeightG` int?; `varianceG` int?; `varianceType` string?; `discrepancyStatus` string?; `discrepancyNote` string?; `resolvedBy` string? (FK → AuthUser/UserProfile); `resolvedAt` timestamp?; `storageLocation` string?; `storageBatchId` string? (FK → StorageBatch); additional wet receiving fields include supplier, purchase reference, box number, purchase weight and variance.
- **Shape variants:** non-bean delivery; dry-bean delivery with discrepancy fields; wet-bean delivery with bean/purchase/variance data; legacy receiving data embedded on FermentationBatch is also supported.

### Scan
- **Path pattern:** `scans/{scanId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID, ordered by review scan ID list
- **Purpose:** Stores review page scans inline as Base64.
- **Fields:** `scanId` string (PK); `requisitionId` string (FK → Requisition); `reviewId` string (FK → RequisitionReview); `page` int; `mimeType` string; `dataBase64` string; `createdAt` timestamp.
- **Shape variants:** none identified.

## Inventory & Processing

### InventoryItem
- **Path pattern:** `inventoryItems/{itemId}`
- **Type:** top-level collection
- **Document ID strategy:** generated/stable ID
- **Purpose:** Stores an inventory catalog item and current quantity.
- **Fields:** `itemId` string (PK); `name` string; `category` string (enum `bean`, `tablea`, `packaging`); `variant` string (enum `dried`, `fermented`, `fermented_tablea`, `regular_tablea`, `pouch`, `sticker`); `sizeG` int?; `productVariant` string? (enum `regular_tablea`, `fermented_tablea`, for packaging stickers); `unit` string (enum `g`, `pcs`); `quantityOnHand` int; `reorderLevel` int; `lastMovementId` string? (FK → StockMovement); `isDemo` bool?.
- **Shape variants:** sticker packaging may carry productVariant; size may be null or positive integer.

### StockMovement
- **Path pattern:** `stockMovements/{movementId}`
- **Type:** top-level collection
- **Document ID strategy:** generated or deterministic from source workflow
- **Purpose:** Records every stock increase, decrease, adjustment, reversal or processing movement.
- **Fields:** `movementId` string (PK); `itemId` string (FK → InventoryItem); `itemName` string (denormalized); `userId` string (FK → AuthUser/UserProfile); `type` string (enum `in`, `out`); `quantity` int; `reason` string; `receiptPath` string? (FK path to AssignmentReceipt); `receivingId` string? (FK → Receiving); `purchaseTotal` int?; `createdAt` timestamp; `batchCode` string?; `fermentationBatchId` string? (FK → FermentationBatch); `reversalOf` string? (self-FK); `stockCountId` string? (FK → StockCount); `productionRunId` string? (FK → ProductionRun); `dryingRunId` string? (FK → DryingRun); `storageBatchId` string? (FK → StorageBatch); `isDemo` bool?.
- **Shape variants:** movement's source-specific optional link fields are mutually exclusive in several validator paths.

### StockCount
- **Path pattern:** `stockCounts/{countId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID
- **Purpose:** Stores a physical count and any resulting stock adjustment.
- **Fields:** `countId` string (PK); `itemId` string (FK → InventoryItem); `userId` string (FK → AuthUser/UserProfile); `countedAt` timestamp; `systemQuantity` int; `countedQuantity` int; `difference` int; `adjustmentMovementId` string? (FK → StockMovement); `investigationNote` string?; `isDemo` bool?.
- **Shape variants:** zero difference omits investigation note and adjustment movement; nonzero difference requires an investigation note and paired movement.

### FermentationBatch
- **Path pattern:** `fermentationBatches/{batchId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID or receiving-linked ID
- **Purpose:** Tracks wet cacao fermentation through completion and stock credit.
- **Fields:** `batchId` string (PK); `userId` string (FK → AuthUser/UserProfile); `wetWeightG` int; `startedAt` timestamp; `durationHours` int; `endsAt` timestamp; `status` string (enum `fermenting`, `done`); `finalWeightG` int?; `completedAt` timestamp?; `stockMovementId` string? (FK → StockMovement); `dryingRunId` string? (FK → DryingRun); `supplier` string?; `purchaseRef` string?; `receiptPath` string? (FK path → AssignmentReceipt); `boxNumber` string?; `purchaseWeightG` int?; `varianceG` int?; `batchCode` string?; `fermentedRack` string?; `isDemo` bool?; `legacyReceiving` bool?.
- **Shape variants:** standard fermentation batch; batch completed and linked to stock movement/drying run; legacy receiving fields can be embedded when `legacyReceiving=true`.

### DryingRun
- **Path pattern:** `dryingRuns/{runId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID
- **Purpose:** Tracks drying fermented cacao and resulting dried bean stock.
- **Fields:** `runId` string (PK); `userId` string (FK → AuthUser/UserProfile); `status` string (enum from `DryingStatus`); `startedAt` timestamp; `fermentedItemId` string (FK → InventoryItem); `inputWeightG` int; `completedAt` timestamp?; `driedItemId` string? (FK → InventoryItem); `outputWeightG` int?; `movementIds` array<string> (IDs → StockMovement); `sourceBatchId` string? (FK → FermentationBatch); `rackNumber` string?; `supplier` string?; `wetWeightG` int?; `dueAt` timestamp?; `rainExtensionDays` int; `rainNote` string?; `isDemo` bool?.
- **Shape variants:** in-progress runs omit completion/output; completed run adds output item/weight and stock movements; legacy records may omit movementIds/rain extension fields.

### ProductionRun
- **Path pattern:** `productionRuns/{runId}`
- **Type:** top-level collection
- **Document ID strategy:** generated/deterministic batch code for current in-progress run form
- **Purpose:** Tracks conversion of dried beans into tablea and packaging stock.
- **Fields:** `runId` string (PK); `userId` string (FK → AuthUser/UserProfile); `createdAt` timestamp; `driedBeanItemId` string (FK → InventoryItem); `driedBeanWeightG` int; `pouchItemId` string (FK → InventoryItem); `pouchCount` int; `stickerItemId` string (FK → InventoryItem); `stickerCount` int; `tableaItemId` string (FK → InventoryItem); `tableaCount` int; `movementIds` array<string> (IDs → StockMovement); `isDemo` bool?; `status` string; `batchCode` string?; `beanVariant` string?; `finishedAt` timestamp?; `outputs.*.count` int; `outputs.*.tableaItemId` string (FK → InventoryItem); `outputs.*.pouchItemId` string (FK → InventoryItem); `outputs.*.stickerItemId` string (FK → InventoryItem); `sourceLots[].id` string (source-lot/StorageBatch ID where applicable); `sourceLots[].receivedAt` timestamp; `sourceLots[].supplier` string; `sourceLots[].quantityG` int; `requisitionId` string? (FK → Requisition).
- **Shape variants:** simple completed historical run with base quantities/movements; current workflow starts with `status=in_progress`, batchCode, beanVariant, empty outputs/sourceLots, then finishes with output map/source lots and linked movements.

### StorageBatch
- **Path pattern:** `storageBatches/{batchId}`
- **Type:** top-level collection
- **Document ID strategy:** equals linked receivingId
- **Purpose:** Tracks a bean lot received into a named storage location.
- **Fields:** `batchId` string (PK); `receiptPath` string (FK path → AssignmentReceipt); `stockMovementId` string (FK → StockMovement); `storageLocation` string; `receivedAt` timestamp; `supplier` string/denormalized; `quantityG` int; `receivingId` string (FK → Receiving).
- **Shape variants:** specifics depend on wet/dry receipt type; minimum exact schema inferred from validator and writer.

## Forecasting & Alerts

### HarvestRecord
- **Path pattern:** `harvestRecords/{recordId}`
- **Type:** top-level collection
- **Document ID strategy:** generated ID (seed-prefixed IDs are supported)
- **Purpose:** Stores reported harvest supply for a month.
- **Fields:** `recordId` string (PK); `supplierId` string? (FK → Supplier); `periodMonth` string (`YYYY-MM`); `weightG` int; `recordedBy` string (FK → AuthUser/UserProfile); `recordedAt` timestamp.
- **Shape variants:** seed records may use deterministic `seed_` IDs.

### Forecast
- **Path pattern:** `forecasts/{month}`
- **Type:** top-level collection
- **Document ID strategy:** composite month key `YYYY-MM`
- **Purpose:** Stores calculated/manual supply prediction, planned demand, and actual supply.
- **Fields:** `month` string (PK, `YYYY-MM`); `calculatedSupplyG` int?; `predictedSupplyG` int; `source` string (enum `calculated`, `manual`); `adjustedBy` string? (FK → AuthUser/UserProfile); `adjustmentNote` string?; `expectedDemandG` int?; `seasonType` string? (enum `lean`, `normal`, `peak`); `generatedAt` timestamp; `actualSupplyG` int?.
- **Shape variants:** calculated create; calculated update; manual override; planning update. Optional fields may be absent/null.

### StockpileAlert
- **Path pattern:** `stockpileAlerts/{month}`
- **Type:** top-level collection
- **Document ID strategy:** equals forecast month `YYYY-MM`
- **Purpose:** Tracks lean-season supply shortfall and its review state.
- **Fields:** `month` string (PK, FK → Forecast by same month); `message` string; `shortfallG` int; `status` string (enum `active`, `acknowledged`, `resolved`); `createdAt` timestamp; `acknowledgedBy` string? (FK → AuthUser/UserProfile); `acknowledgedAt` timestamp?; `resolvedBy` string? (FK → AuthUser/UserProfile); `resolvedAt` timestamp?; `requisitionId` string? (FK → Requisition).
- **Shape variants:** active alert; acknowledged/resolved alert; optional generated requisition link.

### WeeklyPurchaseReminder
- **Path pattern:** `weeklyPurchaseReminders/{reminder}`
- **Type:** top-level collection
- **Document ID strategy:** week-start milliseconds key
- **Purpose:** Records weekly purchasing reminder and optional created requisition.
- **Fields:** `reminder` string (PK); `weekStart` timestamp; `createdAt` timestamp; `requisitionId` string? (FK → Requisition).
- **Shape variants:** before/after requisition creation.

### ActivityLog
- **Path pattern:** `activityLogs/{entryId}`
- **Type:** top-level collection
- **Document ID strategy:** generated or deterministic for some audited events
- **Purpose:** Stores a user-attributed audit event and flexible before/after snapshots.
- **Fields:** `entryId` string (PK); `userId` string? (FK → AuthUser/UserProfile); `action` string; `entityType` string; `entityId` string? (polymorphic reference to named entity); `oldValues` map?; `newValues` map?; `description` string; `createdAt` timestamp.
- **Shape variants:** event-specific old/new maps; entityType/entityId may reference different collections.

### Alert
- **Path pattern:** `alerts/{alertId}`
- **Type:** top-level collection
- **Document ID strategy:** generated or deterministic (`batch_due_*`, `drying_due_*`)
- **Purpose:** Stores a user-targeted in-app notification.
- **Fields:** `alertId` string (PK); `userId` string (FK → AuthUser/UserProfile); `type` string (enum `requisition`, `lowStock`, `fermentation`, `quality`, `system`); `title` string; `message` string; `targetType` string?; `targetId` string? (polymorphic entity ID); `isRead` bool; `createdAt` timestamp.
- **Shape variants:** target link may be absent; due-alert IDs encode batch/run and user IDs.

# 3. Relationships

| # | From entity | To entity | Cardinality (1:1, 1:N, N:1, N:M) | Stored in (field or path) | Mechanism | From side optional? | To side optional? | Delete behavior | Confidence |
|---|---|---|---|---|---|---|---|---|---|
| 1 | AuthUser | UserProfile | 1:1 | `users/{uid}` | ID string field | no | yes | none (orphans possible) | CONFIRMED |
| 2 | AuthUser | UserName | 1:N over time | `uid` | ID string field | no | yes | username reservation manually maintained | CONFIRMED |
| 3 | AuthUser | DeviceCode | 1:N | `registeredBy` | ID string field | yes | yes | none (orphans possible) | CONFIRMED |
| 4 | AuthUser | AppSetting | 1:N | `updatedBy` | ID string field | yes | yes | none (orphans possible) | CONFIRMED |
| 5 | AuthUser | Supplier | 1:N | `approvedBy` | ID string field | yes | yes | none (orphans possible) | CONFIRMED |
| 6 | AuthUser | Inspection | 1:N | `inspectedBy` | ID string field | no | yes | none (orphans possible) | CONFIRMED |
| 7 | Supplier | Inspection | 1:N | `supplierId` | ID string field | no | yes | none (orphan inspections possible) | CONFIRMED |
| 8 | Inspection | Supplier | N:1 | `lastQualityWriteId` | ID string field | yes | yes | none; supplier summary may become stale | CONFIRMED |
| 9 | Inspection | AssignmentReceipt | N:1 | `receiptPath` | DocumentReference field | yes | yes | none (orphans possible) | CONFIRMED |
| 10 | Inspection | Requisition | N:1 | `requisitionId` | ID string field | yes | yes | none (orphans possible) | CONFIRMED |
| 11 | Inspection | Assignment | N:1 | `assignmentId` | ID string field | yes | yes | none (orphans possible) | CONFIRMED |
| 12 | Inspection | SupplierQuote | N:1 | `quoteId` | ID string field | yes | yes | none (orphans possible) | CONFIRMED |
| 13 | Inspection | Inspection | N:1 | `previousInspectionId` | ID string field | yes | yes | none (history chain can orphan) | CONFIRMED |
| 14 | Inspection | InspectionEvidence | 1:1 | `signatureScanId` and evidence child path | subcollection nesting | yes | yes | none (subcollection can orphan) | CONFIRMED |
| 15 | Requisition | RequisitionItem | 1:N | `items` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 16 | Requisition | RequisitionReview | 1:N | `reviews` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 17 | Requisition | Assignment | 1:N | `assignments` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 18 | RequisitionItem | InventoryItem | N:1 | `itemId` | ID string field | no | yes | none (snapshot name survives) | CONFIRMED |
| 19 | Assignment | Consolidator | N:1 | `consolidatorId` | ID string field | no | yes | none (name copied) | CONFIRMED |
| 20 | Assignment | Supplier | N:1 | `supplierId` | ID string field | no | yes | none (name copied) | CONFIRMED |
| 21 | Assignment | RequisitionItem | N:1 | `dryLineId` | ID string field | yes | yes | none (orphan link possible) | CONFIRMED |
| 22 | Assignment | InventoryItem | N:1 | `dryItemId` | ID string field | yes | yes | none (orphan link possible) | CONFIRMED |
| 23 | Assignment | SupplierQuote | N:1 | `agreedQuoteId` | ID string field | yes | yes | none (orphan link possible) | CONFIRMED |
| 24 | Assignment | Inspection | N:1 | pickup inspection ID fields | ID string field | yes | yes | none (orphan link possible) | CONFIRMED |
| 25 | Assignment | AssignmentReceipt | 1:N | `receipts` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 26 | Assignment | SupplierQuote | 1:N | `quotes` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 27 | Assignment | SupplierNotice | 1:N | `supplierNotices` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 28 | Assignment | PurchaseEvidence | 1:N | `purchaseEvidence` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 29 | AssignmentReceipt | InventoryItem | N:1 | `itemId` | ID string field | no | yes | none (snapshot name survives) | CONFIRMED |
| 30 | AssignmentReceipt | SupplierQuote | N:1 | `quoteId` | ID string field | yes | yes | none (orphan link possible) | CONFIRMED |
| 31 | AssignmentReceipt | Inspection | N:1 | `pickupInspectionId` | ID string field | yes | yes | none (orphan link possible) | CONFIRMED |
| 32 | AssignmentReceipt | Receiving | 1:N | `receivings` | subcollection nesting | no | yes | none (child documents remain if parent deleted) | CONFIRMED |
| 33 | Receiving | Supplier | N:1 | `supplierId` | ID string field | yes | yes | none | CONFIRMED |
| 34 | Receiving | FermentationBatch | N:1 | `fermentationBatchId` | ID string field | yes | yes | none | CONFIRMED |
| 35 | Receiving | StorageBatch | 1:1 | `storageBatchId` / same receiving ID | ID string field | yes | yes | none (paired records can orphan) | CONFIRMED |
| 36 | RequisitionReview | Scan | 1:N | `scanIds` | array of IDs | no | yes | none | CONFIRMED |
| 37 | Scan | Requisition | N:1 | `requisitionId` | ID string field | no | yes | none (orphan scan possible) | CONFIRMED |
| 38 | Scan | RequisitionReview | N:1 | `reviewId` | ID string field | no | yes | none (orphan scan possible) | CONFIRMED |
| 39 | InventoryItem | StockMovement | 1:N | `itemId` | ID string field | no | yes | none | CONFIRMED |
| 40 | InventoryItem | StockMovement | 1:1 latest | `lastMovementId` | ID string field | yes | yes | none; pointer can stale | CONFIRMED |
| 41 | StockMovement | StockMovement | N:1 | `reversalOf` | ID string field | yes | yes | none | CONFIRMED |
| 42 | StockMovement | StockCount | N:1 | `stockCountId` | ID string field | yes | yes | none | CONFIRMED |
| 43 | StockMovement | ProductionRun | N:1 | `productionRunId` | ID string field | yes | yes | none | CONFIRMED |
| 44 | StockMovement | DryingRun | N:1 | `dryingRunId` | ID string field | yes | yes | none | CONFIRMED |
| 45 | StockMovement | FermentationBatch | N:1 | `fermentationBatchId` | ID string field | yes | yes | none | CONFIRMED |
| 46 | StockMovement | Receiving | N:1 | `receivingId` | ID string field | yes | yes | none | CONFIRMED |
| 47 | StockMovement | StorageBatch | N:1 | `storageBatchId` | ID string field | yes | yes | none | CONFIRMED |
| 48 | StockCount | InventoryItem | N:1 | `itemId` | ID string field | no | yes | none | CONFIRMED |
| 49 | StockCount | StockMovement | 1:1 when difference is nonzero | `adjustmentMovementId` | ID string field | yes | yes | none | CONFIRMED |
| 50 | FermentationBatch | StockMovement | 1:1 | `stockMovementId` | ID string field | yes | yes | none | CONFIRMED |
| 51 | FermentationBatch | DryingRun | 1:N | `sourceBatchId` / `dryingRunId` | ID string field | yes | yes | none | CONFIRMED |
| 52 | DryingRun | InventoryItem | N:1 | `fermentedItemId` | ID string field | no | yes | none | CONFIRMED |
| 53 | DryingRun | InventoryItem | N:1 | `driedItemId` | ID string field | yes | yes | none | CONFIRMED |
| 54 | DryingRun | StockMovement | 1:N | `movementIds` | array of IDs | no | yes | none | CONFIRMED |
| 55 | ProductionRun | InventoryItem | N:1 | item ID fields and `outputs.*` item ID fields | ID string field | no | yes | none | CONFIRMED |
| 56 | ProductionRun | StockMovement | 1:N | `movementIds` | array of IDs | no | yes | none | CONFIRMED |
| 57 | ProductionRun | Requisition | N:1 | `requisitionId` | ID string field | yes | yes | none | CONFIRMED |
| 58 | StorageBatch | AssignmentReceipt | N:1 | `receiptPath` | DocumentReference field | no | yes | none | CONFIRMED |
| 59 | StorageBatch | StockMovement | N:1 | `stockMovementId` | ID string field | no | yes | none | CONFIRMED |
| 60 | StorageBatch | Receiving | 1:1 | `receivingId` / path relationship | ID string field | no | yes | none | CONFIRMED |
| 61 | HarvestRecord | Supplier | N:1 | `supplierId` | ID string field | yes | yes | none | CONFIRMED |
| 62 | HarvestRecord | AuthUser | N:1 | `recordedBy` | ID string field | no | yes | none | CONFIRMED |
| 63 | Forecast | AuthUser | N:1 | `adjustedBy` | ID string field | yes | yes | none | CONFIRMED |
| 64 | Forecast | HarvestRecord | 1:N source aggregation | month field `periodMonth` | denormalized copy | no | yes | no maintained FK; aggregate recomputed/read from records | CONFIRMED |
| 65 | StockpileAlert | Forecast | 1:1 | same month document ID | ID string field | no | yes | none | CONFIRMED |
| 66 | StockpileAlert | Requisition | N:1 | `requisitionId` | ID string field | yes | yes | none | CONFIRMED |
| 67 | WeeklyPurchaseReminder | Requisition | N:1 | `requisitionId` | ID string field | yes | yes | none | CONFIRMED |
| 68 | ActivityLog | AuthUser | N:1 | `userId` | ID string field | yes | yes | none | CONFIRMED |
| 70 | Alert | AuthUser | N:1 | `userId` | ID string field | no | yes | none | CONFIRMED |

Each AuthUser may have one matching UserProfile whose document ID is the Auth UID. A username reservation points to one AuthUser, and an AuthUser may have multiple historical reservations. DeviceCode records its registering AuthUser, and settings/supplier approvals record the responsible AuthUser. Each supplier has inspections; supplier quality summary points back to the latest inspection. Inspections may point to supplier receipts, requisitions, assignments, quotes, previous inspections, and signature evidence, depending on inspection variant. Each Requisition contains item lines, reviews, and assignments as child subcollections. Requisition lines point to catalog InventoryItems; assignments point to a Consolidator and Supplier and may reference a requisition line, item, quote, and pickup inspections. Each Assignment contains receipts, quotes, notices, and purchase evidence. Receipts reference InventoryItems and optional quote/pickup inspection, and contain Receiving child events. Receiving may reference a supplier, fermentation batch, and storage batch. Reviews list scans; each Scan also names its requisition and review. InventoryItems have many StockMovements and an optional latest movement pointer; movements link to source workflow entities and may reverse another movement. StockCounts reference one InventoryItem and optionally one adjustment movement. Fermentation batches can link to a stock movement and drying runs; drying runs refer to fermented and dried inventory items and movements. Production runs reference input/output inventory items, stock movements, and optionally a requisition. Storage batches refer to their receipt path, stock movement, and receiving event. Harvest records may reference a supplier and always identify the recording AuthUser; monthly forecasts aggregate harvest records by period and may identify the adjusting AuthUser. A StockpileAlert shares its month key with a Forecast and may point to a Requisition; a WeeklyPurchaseReminder may point to a Requisition. ActivityLog and Alert records point to AuthUsers and polymorphic application entities.

# 4. Diagram instructions for the next AI

Draw the main nodes by group: Users & Access (AuthUser, UserProfile, UserName, DeviceCode, AppSetting); Suppliers & Quality (Supplier, Inspection, InspectionEvidence); Purchasing (Requisition, RequisitionItem, RequisitionReview, Assignment, SupplierQuote, SupplierNotice, PurchaseEvidence, AssignmentReceipt, Receiving, Scan); Inventory & Processing (InventoryItem, StockMovement, StockCount, FermentationBatch, DryingRun, ProductionRun, StorageBatch); Forecasting & Alerts (HarvestRecord, Forecast, StockpileAlert, WeeklyPurchaseReminder, ActivityLog, Alert). Draw every listed entity for the detailed diagram. For a compact overview, focus on AuthUser/UserProfile, Supplier, Requisition and its child workflow, InventoryItem/StockMovement, process runs, HarvestRecord/Forecast and Alert; collapse evidence children and directory records.

Represent nested Firestore collections as children of their parent, while retaining their explicit foreign-key links. Label ID fields and arrays of IDs on edges. Show snapshot names and summary values as denormalized attributes rather than references. Use dashed edges for any INFERRED relationships. Use a distinct annotation for polymorphic ActivityLog/Alert targets. Omit field-by-field labels from a high-level overview and show them in a detailed entity diagram. Use Mermaid `erDiagram` as the output format. There are more than about 25 entities, so produce a high-level overview first.

# 5. Machine-readable version

```json
{
  "entities": [
    {"name":"AuthUser","path":"Firebase Auth/{uid}","type":"auth entity","idStrategy":"equals auth uid","purpose":"Staff authentication identity.","group":"Users & Access","fields":[{"name":"uid","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"Identity key."},{"name":"email","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Auth-managed."}]},
    {"name":"UserProfile","path":"users/{uid}","type":"top-level collection","idStrategy":"equals auth uid","purpose":"Staff role and profile.","group":"Users & Access","fields":[{"name":"uid","type":"string","required":true,"isPrimaryKey":true,"references":"AuthUser","notes":"Doc ID."},{"name":"name","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"username","type":"string","required":true,"isPrimaryKey":false,"references":"UserName","notes":"Unique reservation."},{"name":"email","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"role","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"admin|manager|procurement_officer"},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isActive","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":"Defaults true."},{"name":"phone","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"coOpName","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"avatarBase64","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"Inline image."},{"name":"notificationPreferences.*","type":"bool map","required":false,"isPrimaryKey":false,"references":null,"notes":"requisitions,lowStock,fermentation,quality; default true."}]},
    {"name":"UserName","path":"usernames/{username}","type":"top-level collection","idStrategy":"slug","purpose":"Username reservation mapped to staff.","group":"Users & Access","fields":[{"name":"username","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"Doc ID."},{"name":"uid","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"email","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"DeviceCode","path":"deviceCodes/{code}","type":"top-level collection","idStrategy":"slug","purpose":"Device code claim record.","group":"Users & Access","fields":[{"name":"code","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"8 chars."},{"name":"registeredBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"AppSetting","path":"settings/{setting}","type":"top-level collection","idStrategy":"slug enum","purpose":"Application setting value and audit metadata.","group":"Users & Access","fields":[{"name":"setting","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"SettingKey enum."},{"name":"value","type":"number","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"updatedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"updatedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Consolidator","path":"consolidators/{id}","type":"top-level collection","idStrategy":"unspecified stable or generated ID","purpose":"Consolidator directory entry.","group":"Users & Access","fields":[{"name":"id","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"name","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"phone","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isActive","type":"bool","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Cashier","path":"cashiers/{id}","type":"top-level collection","idStrategy":"unspecified stable or generated ID","purpose":"Cashier directory entry.","group":"Users & Access","fields":[{"name":"id","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"name","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isActive","type":"bool","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Supplier","path":"suppliers/{supplierId}","type":"top-level collection","idStrategy":"stable/generated; walk-in constant","purpose":"Supplier profile and denormalized quality summary.","group":"Suppliers & Quality","fields":[{"name":"supplierId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"name","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"phone","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"address","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isRegular","type":"bool","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"currentGrade","type":"enum string","required":false,"isPrimaryKey":false,"references":null,"notes":"A|B|C."},{"name":"isApproved","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"approvedBy","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"approvedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"approvalNote","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"defectRateBps","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":"Denormalized."},{"name":"defectSampleCount","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":"Denormalized."},{"name":"lastInspectionAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":"Denormalized."},{"name":"lastQualityWriteId","type":"string","required":false,"isPrimaryKey":false,"references":"Inspection","notes":"Latest summary source."}]},
    {"name":"Inspection","path":"inspections/{inspectionId}","type":"top-level collection","idStrategy":"generated or deterministic","purpose":"Supplier quality or dry/wet pickup inspection.","group":"Suppliers & Quality","fields":[{"name":"inspectionId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"supplierId","type":"string","required":true,"isPrimaryKey":false,"references":"Supplier","notes":""},{"name":"supplierName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshot."},{"name":"receiptPath","type":"string path","required":false,"isPrimaryKey":false,"references":"AssignmentReceipt","notes":""},{"name":"defectRateBps","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"acceptedThroughG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"inspectedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"totalWeightG","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":"Variant-dependent."},{"name":"defectiveWeightG","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"grade","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"A|B|C."},{"name":"inspectedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"stage,beanType","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"Pickup variant: pickup; dry|wet."},{"name":"requisitionId,assignmentId,quoteId,receiptId,wetLineId","type":"string","required":false,"isPrimaryKey":false,"references":"Requisition,Assignment,SupplierQuote,AssignmentReceipt,RequisitionItem","notes":"Variant-specific links."},{"name":"outcome,acceptedWeightG,rejectedWeightG,moldWeightG,insectWeightG,moistureIssue,foreignMatterWeightG,replacementRequired,notes,supplierSignatureName","type":"mixed","required":false,"isPrimaryKey":false,"references":null,"notes":"Dry pickup fields."},{"name":"goodPodWeightG,defectivePodWeightG,hiddenDefectWeightG,extractedBeanWeightG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":"Wet pickup fields."},{"name":"reinspectionOf,previousInspectionId","type":"string","required":false,"isPrimaryKey":false,"references":"Inspection","notes":"Replacement chain."},{"name":"replacedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"signatureScanId","type":"string","required":false,"isPrimaryKey":false,"references":"InspectionEvidence","notes":""}]},
    {"name":"InspectionEvidence","path":"inspections/{inspectionId}/evidence/{scanId}","type":"subcollection","idStrategy":"fixed signature slug","purpose":"Inline signature image evidence.","group":"Suppliers & Quality","fields":[{"name":"scanId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"signature"},{"name":"mimeType","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"dataBase64","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Requisition","path":"requisitions/{requisitionId}","type":"top-level collection","idStrategy":"generated ID","purpose":"Purchasing request header and workflow summary.","group":"Purchasing","fields":[{"name":"requisitionId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"requisitionNo","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Unique business number."},{"name":"triggerType","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"Workflow trigger."},{"name":"preparedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"preparedByName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshot."},{"name":"status","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"Workflow state."},{"name":"notes","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"itemIds","type":"array<string>","required":false,"isPrimaryKey":false,"references":"RequisitionItem","notes":"Legacy headers omit."},{"name":"assignmentIds","type":"array<string>","required":false,"isPrimaryKey":false,"references":"Assignment","notes":""},{"name":"openAssignmentCount","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":"Denormalized."},{"name":"lastAssignmentId","type":"string","required":false,"isPrimaryKey":false,"references":"Assignment","notes":""},{"name":"triggerSourceId","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"Source ID."},{"name":"revision","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"RequisitionItem","path":"requisitions/{requisitionId}/items/{lineId}","type":"subcollection","idStrategy":"generated ID","purpose":"Requested catalog item line.","group":"Purchasing","fields":[{"name":"lineId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"itemId","type":"string","required":true,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"itemName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshot."},{"name":"quantityRequested","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"estimatedUnitPrice","type":"number","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"pricingUnit","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"kg|pcs|legacy."},{"name":"kind","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"Purchase kind."}]},
    {"name":"RequisitionReview","path":"requisitions/{requisitionId}/reviews/{round}","type":"subcollection","idStrategy":"round-{revision}","purpose":"Requisition decision by revision.","group":"Purchasing","fields":[{"name":"round","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"decision","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"approved|rejected."},{"name":"reviewerName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"recordedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"scanIds","type":"array<string>","required":true,"isPrimaryKey":false,"references":"Scan","notes":""},{"name":"remarks","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"decidedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Assignment","path":"requisitions/{requisitionId}/assignments/{assignmentId}","type":"subcollection","idStrategy":"generated ID","purpose":"Supplier/consolidator assignment with cash and purchase state.","group":"Purchasing","fields":[{"name":"assignmentId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"consolidatorId,supplierId","type":"string","required":true,"isPrimaryKey":false,"references":"Consolidator,Supplier","notes":""},{"name":"consolidatorName,supplierName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshots."},{"name":"assignedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"status","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"receiptIds,reconciledReceiptIds","type":"array<string>","required":false,"isPrimaryKey":false,"references":"AssignmentReceipt","notes":""},{"name":"amountIssued,amountReturned,receiptTotalCentavos,cashDifferenceCentavos,agreedPricePerKg,agreedQuantityG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"issuedByName,reconciledByName,acknowledgmentReceiptNo,cashOverrideReason","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"issuedRecordedBy,reconciledRecordedBy,cashOverrideBy","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"issuedAt,reconciledAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"dryLineId,dryItemId,agreedQuoteId,latestPickupInspectionId,dryPaymentInspectionId,wetPickupInspectionId","type":"string","required":false,"isPrimaryKey":false,"references":"RequisitionItem,InventoryItem,SupplierQuote,Inspection","notes":"Optional workflow references."}]},
    {"name":"SupplierQuote","path":"requisitions/{requisitionId}/assignments/{assignmentId}/quotes/{quoteId}","type":"subcollection","idStrategy":"generated ID","purpose":"Supplier quote.","group":"Purchasing","fields":[{"name":"quoteId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"supplierId","type":"string","required":true,"isPrimaryKey":false,"references":"Supplier","notes":""},{"name":"supplierName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshot."},{"name":"quantityG","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"status","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"requested|agreed|declined."},{"name":"notes","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"recordedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"pricePerKg","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"agreedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"declineReason,agreementReference","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"SupplierNotice","path":"requisitions/{requisitionId}/assignments/{assignmentId}/supplierNotices/{kind}","type":"subcollection","idStrategy":"enum slug","purpose":"Supplier contact notification record.","group":"Purchasing","fields":[{"name":"kind","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"cashAdvance|wetPickupCopy."},{"name":"recordedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"recordedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"supplierId","type":"string","required":true,"isPrimaryKey":false,"references":"Supplier","notes":""},{"name":"notifiedName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"method","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"call|text|inPerson."}]},
    {"name":"PurchaseEvidence","path":"requisitions/{requisitionId}/assignments/{assignmentId}/purchaseEvidence/{evidenceId}","type":"subcollection","idStrategy":"kind slug or receipt-{id}","purpose":"Inline purchase image evidence.","group":"Purchasing","fields":[{"name":"evidenceId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"mimeType","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"dataBase64","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"AssignmentReceipt","path":"requisitions/{requisitionId}/assignments/{assignmentId}/receipts/{receiptId}","type":"subcollection","idStrategy":"generated ID","purpose":"Purchased item receipt and delivery totals.","group":"Purchasing","fields":[{"name":"receiptId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"receiptNo","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"itemId","type":"string","required":true,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"itemName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshot."},{"name":"quantity,unitPrice","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"pricingUnit,kind","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"quoteId","type":"string","required":false,"isPrimaryKey":false,"references":"SupplierQuote","notes":""},{"name":"pickupInspectionId","type":"string","required":false,"isPrimaryKey":false,"references":"Inspection","notes":""},{"name":"receivedQuantity","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":"Defaults 0."},{"name":"lastReceivingId","type":"string","required":false,"isPrimaryKey":false,"references":"Receiving","notes":""},{"name":"deliveryClosed","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":"Defaults false."},{"name":"deliveryCloseNote,deliveryClosedBy","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser for deliveryClosedBy","notes":""},{"name":"deliveryClosedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Receiving","path":"requisitions/{requisitionId}/assignments/{assignmentId}/receipts/{receiptId}/receivings/{receivingId}","type":"subcollection","idStrategy":"generated/reused receiving ID","purpose":"Delivery event, discrepancy, and storage record.","group":"Purchasing","fields":[{"name":"receivingId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"quantity","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"recordedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"receivedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"note","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"fermentationBatchId","type":"string","required":false,"isPrimaryKey":false,"references":"FermentationBatch","notes":""},{"name":"beanType,supplierId,varianceType,discrepancyStatus,discrepancyNote,storageLocation","type":"string","required":false,"isPrimaryKey":false,"references":"Supplier","notes":"Bean delivery variant."},{"name":"purchaseWeightG,varianceG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"resolvedBy","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"resolvedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"storageBatchId","type":"string","required":false,"isPrimaryKey":false,"references":"StorageBatch","notes":""}]},
    {"name":"Scan","path":"scans/{scanId}","type":"top-level collection","idStrategy":"generated ID","purpose":"Review scan image payload.","group":"Purchasing","fields":[{"name":"scanId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"requisitionId","type":"string","required":true,"isPrimaryKey":false,"references":"Requisition","notes":""},{"name":"reviewId","type":"string","required":true,"isPrimaryKey":false,"references":"RequisitionReview","notes":""},{"name":"page","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"mimeType,dataBase64","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Base64 image."},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"InventoryItem","path":"inventoryItems/{itemId}","type":"top-level collection","idStrategy":"stable/generated","purpose":"Inventory catalog and current stock.","group":"Inventory & Processing","fields":[{"name":"itemId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"name","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"category","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"bean|tablea|packaging."},{"name":"variant","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"dried|fermented|fermented_tablea|regular_tablea|pouch|sticker."},{"name":"sizeG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"productVariant","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"regular_tablea|fermented_tablea."},{"name":"unit","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"g|pcs."},{"name":"quantityOnHand,reorderLevel","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"lastMovementId","type":"string","required":false,"isPrimaryKey":false,"references":"StockMovement","notes":""},{"name":"isDemo","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"StockMovement","path":"stockMovements/{movementId}","type":"top-level collection","idStrategy":"generated or deterministic","purpose":"Stock event ledger.","group":"Inventory & Processing","fields":[{"name":"movementId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"itemId","type":"string","required":true,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"itemName","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"Snapshot."},{"name":"userId","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"type","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"in|out."},{"name":"quantity","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"reason","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"receiptPath","type":"string path","required":false,"isPrimaryKey":false,"references":"AssignmentReceipt","notes":""},{"name":"receivingId,storageBatchId,fermentationBatchId,stockCountId,productionRunId,dryingRunId,reversalOf","type":"string","required":false,"isPrimaryKey":false,"references":"Receiving,StorageBatch,FermentationBatch,StockCount,ProductionRun,DryingRun,StockMovement","notes":"Optional event links."},{"name":"purchaseTotal","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"batchCode","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isDemo","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"StockCount","path":"stockCounts/{countId}","type":"top-level collection","idStrategy":"generated ID","purpose":"Physical inventory count and adjustment.","group":"Inventory & Processing","fields":[{"name":"countId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"itemId","type":"string","required":true,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"userId","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"countedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"systemQuantity,countedQuantity,difference","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"adjustmentMovementId","type":"string","required":false,"isPrimaryKey":false,"references":"StockMovement","notes":""},{"name":"investigationNote","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isDemo","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"FermentationBatch","path":"fermentationBatches/{batchId}","type":"top-level collection","idStrategy":"generated or receiving ID","purpose":"Wet bean fermentation batch.","group":"Inventory & Processing","fields":[{"name":"batchId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"userId","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"wetWeightG,durationHours","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"startedAt,endsAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"status","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"fermenting|done."},{"name":"finalWeightG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"completedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"stockMovementId","type":"string","required":false,"isPrimaryKey":false,"references":"StockMovement","notes":""},{"name":"dryingRunId","type":"string","required":false,"isPrimaryKey":false,"references":"DryingRun","notes":""},{"name":"supplier,purchaseRef,boxNumber,fermentedRack","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"Legacy receiving/details."},{"name":"receiptPath","type":"string path","required":false,"isPrimaryKey":false,"references":"AssignmentReceipt","notes":""},{"name":"purchaseWeightG,varianceG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"batchCode","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"legacyReceiving,isDemo","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"DryingRun","path":"dryingRuns/{runId}","type":"top-level collection","idStrategy":"generated ID","purpose":"Dry cacao process run.","group":"Inventory & Processing","fields":[{"name":"runId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"userId","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"status","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"DryingStatus."},{"name":"startedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"fermentedItemId","type":"string","required":true,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"inputWeightG","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"completedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"driedItemId","type":"string","required":false,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"outputWeightG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"movementIds","type":"array<string>","required":false,"isPrimaryKey":false,"references":"StockMovement","notes":""},{"name":"sourceBatchId","type":"string","required":false,"isPrimaryKey":false,"references":"FermentationBatch","notes":""},{"name":"rackNumber,supplier,rainNote","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"wetWeightG,rainExtensionDays","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"dueAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isDemo","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"ProductionRun","path":"productionRuns/{runId}","type":"top-level collection","idStrategy":"generated or batch-code slug","purpose":"Transforms dried beans to tablea and packaging.","group":"Inventory & Processing","fields":[{"name":"runId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"userId","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"driedBeanItemId,pouchItemId,stickerItemId,tableaItemId","type":"string","required":true,"isPrimaryKey":false,"references":"InventoryItem","notes":""},{"name":"driedBeanWeightG,pouchCount,stickerCount,tableaCount","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"movementIds","type":"array<string>","required":true,"isPrimaryKey":false,"references":"StockMovement","notes":""},{"name":"status,batchCode,beanVariant","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":"in_progress/done; bean variant fermented|dried."},{"name":"finishedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"outputs.*","type":"map","required":false,"isPrimaryKey":false,"references":"InventoryItem","notes":"count and tablea/pouch/sticker item IDs."},{"name":"sourceLots[]","type":"array<map>","required":false,"isPrimaryKey":false,"references":"StorageBatch","notes":"id,receivedAt,supplier,quantityG."},{"name":"requisitionId","type":"string","required":false,"isPrimaryKey":false,"references":"Requisition","notes":""},{"name":"isDemo","type":"bool","required":false,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"StorageBatch","path":"storageBatches/{batchId}","type":"top-level collection","idStrategy":"equals receiving ID","purpose":"Bean receipt lot in storage.","group":"Inventory & Processing","fields":[{"name":"batchId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"receiptPath","type":"string path","required":true,"isPrimaryKey":false,"references":"AssignmentReceipt","notes":""},{"name":"stockMovementId","type":"string","required":true,"isPrimaryKey":false,"references":"StockMovement","notes":""},{"name":"storageLocation","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"receivedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"receivingId","type":"string","required":true,"isPrimaryKey":false,"references":"Receiving","notes":"Same ID as doc."},{"name":"supplier,quantityG","type":"mixed","required":false,"isPrimaryKey":false,"references":null,"notes":"Specific shape depends on receipt workflow."}]},
    {"name":"HarvestRecord","path":"harvestRecords/{recordId}","type":"top-level collection","idStrategy":"generated or seed slug","purpose":"Monthly harvest supply report.","group":"Forecasting & Alerts","fields":[{"name":"recordId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"supplierId","type":"string","required":false,"isPrimaryKey":false,"references":"Supplier","notes":""},{"name":"periodMonth","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":"YYYY-MM."},{"name":"weightG","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"recordedBy","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"recordedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Forecast","path":"forecasts/{month}","type":"top-level collection","idStrategy":"YYYY-MM composite key","purpose":"Supply/demand forecast and manual override.","group":"Forecasting & Alerts","fields":[{"name":"month","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":"YYYY-MM."},{"name":"calculatedSupplyG,predictedSupplyG,expectedDemandG,actualSupplyG","type":"int","required":false,"isPrimaryKey":false,"references":null,"notes":"Supply values nonnegative; predicted required."},{"name":"source","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"calculated|manual."},{"name":"adjustedBy","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"adjustmentNote","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"seasonType","type":"enum string","required":false,"isPrimaryKey":false,"references":null,"notes":"lean|normal|peak."},{"name":"generatedAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"StockpileAlert","path":"stockpileAlerts/{month}","type":"top-level collection","idStrategy":"same YYYY-MM as forecast","purpose":"Tracks monthly shortfall review.","group":"Forecasting & Alerts","fields":[{"name":"month","type":"string","required":true,"isPrimaryKey":true,"references":"Forecast","notes":"Same key."},{"name":"message","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"shortfallG","type":"int","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"status","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"active|acknowledged|resolved."},{"name":"createdAt,acknowledgedAt,resolvedAt","type":"timestamp","required":false,"isPrimaryKey":false,"references":null,"notes":"createdAt required."},{"name":"acknowledgedBy,resolvedBy","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"requisitionId","type":"string","required":false,"isPrimaryKey":false,"references":"Requisition","notes":""}]},
    {"name":"WeeklyPurchaseReminder","path":"weeklyPurchaseReminders/{reminder}","type":"top-level collection","idStrategy":"week-start milliseconds","purpose":"Weekly purchase reminder with optional requisition link.","group":"Forecasting & Alerts","fields":[{"name":"reminder","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"weekStart,createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"requisitionId","type":"string","required":false,"isPrimaryKey":false,"references":"Requisition","notes":""}]},
    {"name":"ActivityLog","path":"activityLogs/{entryId}","type":"top-level collection","idStrategy":"generated or deterministic","purpose":"Audit event with before/after maps.","group":"Forecasting & Alerts","fields":[{"name":"entryId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"userId","type":"string","required":false,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"action,entityType","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"entityId","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"oldValues,newValues","type":"map","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"description","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]},
    {"name":"Alert","path":"alerts/{alertId}","type":"top-level collection","idStrategy":"generated or deterministic","purpose":"User-targeted app notification.","group":"Forecasting & Alerts","fields":[{"name":"alertId","type":"string","required":true,"isPrimaryKey":true,"references":null,"notes":""},{"name":"userId","type":"string","required":true,"isPrimaryKey":false,"references":"AuthUser","notes":""},{"name":"type","type":"enum string","required":true,"isPrimaryKey":false,"references":null,"notes":"requisition|lowStock|fermentation|quality|system."},{"name":"title,message","type":"string","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"targetType,targetId","type":"string","required":false,"isPrimaryKey":false,"references":null,"notes":""},{"name":"isRead","type":"bool","required":true,"isPrimaryKey":false,"references":null,"notes":""},{"name":"createdAt","type":"timestamp","required":true,"isPrimaryKey":false,"references":null,"notes":""}]}
  ],
  "relationships": [
    {"from":"AuthUser","to":"UserProfile","cardinality":"1:1","storedIn":"users/{uid}","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none (orphans possible)","confidence":"CONFIRMED"},
    {"from":"AuthUser","to":"UserName","cardinality":"1:N","storedIn":"uid","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"manual username reservation maintenance","confidence":"CONFIRMED"},
    {"from":"AuthUser","to":"DeviceCode","cardinality":"1:N","storedIn":"registeredBy","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"AuthUser","to":"AppSetting","cardinality":"1:N","storedIn":"updatedBy","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"AuthUser","to":"Supplier","cardinality":"1:N","storedIn":"approvedBy","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"AuthUser","to":"Inspection","cardinality":"1:N","storedIn":"inspectedBy","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Supplier","to":"Inspection","cardinality":"1:N","storedIn":"supplierId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none (orphan inspections possible)","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"Supplier","cardinality":"N:1","storedIn":"lastQualityWriteId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none; summary may become stale","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"AssignmentReceipt","cardinality":"N:1","storedIn":"receiptPath","mechanism":"DocumentReference field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"Requisition","cardinality":"N:1","storedIn":"requisitionId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"Assignment","cardinality":"N:1","storedIn":"assignmentId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"SupplierQuote","cardinality":"N:1","storedIn":"quoteId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"Inspection","cardinality":"N:1","storedIn":"previousInspectionId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Inspection","to":"InspectionEvidence","cardinality":"1:1","storedIn":"evidence child path","mechanism":"subcollection nesting","fromOptional":true,"toOptional":true,"onDelete":"none (child can orphan)","confidence":"CONFIRMED"},
    {"from":"Requisition","to":"RequisitionItem","cardinality":"1:N","storedIn":"items path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"Requisition","to":"RequisitionReview","cardinality":"1:N","storedIn":"reviews path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"Requisition","to":"Assignment","cardinality":"1:N","storedIn":"assignments path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"RequisitionItem","to":"InventoryItem","cardinality":"N:1","storedIn":"itemId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"Consolidator","cardinality":"N:1","storedIn":"consolidatorId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"Supplier","cardinality":"N:1","storedIn":"supplierId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"RequisitionItem","cardinality":"N:1","storedIn":"dryLineId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"InventoryItem","cardinality":"N:1","storedIn":"dryItemId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"SupplierQuote","cardinality":"N:1","storedIn":"agreedQuoteId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"Inspection","cardinality":"N:1","storedIn":"pickup inspection ID fields","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"AssignmentReceipt","cardinality":"1:N","storedIn":"receipts path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"SupplierQuote","cardinality":"1:N","storedIn":"quotes path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"SupplierNotice","cardinality":"1:N","storedIn":"supplierNotices path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"Assignment","to":"PurchaseEvidence","cardinality":"1:N","storedIn":"purchaseEvidence path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"AssignmentReceipt","to":"InventoryItem","cardinality":"N:1","storedIn":"itemId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"AssignmentReceipt","to":"SupplierQuote","cardinality":"N:1","storedIn":"quoteId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"AssignmentReceipt","to":"Inspection","cardinality":"N:1","storedIn":"pickupInspectionId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"AssignmentReceipt","to":"Receiving","cardinality":"1:N","storedIn":"receivings path","mechanism":"subcollection nesting","fromOptional":false,"toOptional":true,"onDelete":"none (children remain)","confidence":"CONFIRMED"},
    {"from":"Receiving","to":"Supplier","cardinality":"N:1","storedIn":"supplierId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Receiving","to":"FermentationBatch","cardinality":"N:1","storedIn":"fermentationBatchId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Receiving","to":"StorageBatch","cardinality":"1:1","storedIn":"storageBatchId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"RequisitionReview","to":"Scan","cardinality":"1:N","storedIn":"scanIds","mechanism":"array of IDs","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Scan","to":"Requisition","cardinality":"N:1","storedIn":"requisitionId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Scan","to":"RequisitionReview","cardinality":"N:1","storedIn":"reviewId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"InventoryItem","to":"StockMovement","cardinality":"1:N","storedIn":"itemId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"InventoryItem","to":"StockMovement","cardinality":"1:1","storedIn":"lastMovementId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"StockMovement","cardinality":"N:1","storedIn":"reversalOf","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"StockCount","cardinality":"N:1","storedIn":"stockCountId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"ProductionRun","cardinality":"N:1","storedIn":"productionRunId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"DryingRun","cardinality":"N:1","storedIn":"dryingRunId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"FermentationBatch","cardinality":"N:1","storedIn":"fermentationBatchId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"Receiving","cardinality":"N:1","storedIn":"receivingId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockMovement","to":"StorageBatch","cardinality":"N:1","storedIn":"storageBatchId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockCount","to":"InventoryItem","cardinality":"N:1","storedIn":"itemId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockCount","to":"StockMovement","cardinality":"1:1","storedIn":"adjustmentMovementId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"FermentationBatch","to":"StockMovement","cardinality":"1:1","storedIn":"stockMovementId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"FermentationBatch","to":"DryingRun","cardinality":"1:N","storedIn":"dryingRunId/sourceBatchId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"DryingRun","to":"InventoryItem","cardinality":"N:1","storedIn":"fermentedItemId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"DryingRun","to":"InventoryItem","cardinality":"N:1","storedIn":"driedItemId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"DryingRun","to":"StockMovement","cardinality":"1:N","storedIn":"movementIds","mechanism":"array of IDs","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"ProductionRun","to":"InventoryItem","cardinality":"N:1","storedIn":"input and outputs item ID fields","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"ProductionRun","to":"StockMovement","cardinality":"1:N","storedIn":"movementIds","mechanism":"array of IDs","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"ProductionRun","to":"Requisition","cardinality":"N:1","storedIn":"requisitionId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StorageBatch","to":"AssignmentReceipt","cardinality":"N:1","storedIn":"receiptPath","mechanism":"DocumentReference field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StorageBatch","to":"StockMovement","cardinality":"N:1","storedIn":"stockMovementId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StorageBatch","to":"Receiving","cardinality":"1:1","storedIn":"receivingId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"HarvestRecord","to":"Supplier","cardinality":"N:1","storedIn":"supplierId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"HarvestRecord","to":"AuthUser","cardinality":"N:1","storedIn":"recordedBy","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Forecast","to":"AuthUser","cardinality":"N:1","storedIn":"adjustedBy","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Forecast","to":"HarvestRecord","cardinality":"1:N","storedIn":"periodMonth aggregation","mechanism":"denormalized copy","fromOptional":false,"toOptional":true,"onDelete":"recomputed aggregation","confidence":"CONFIRMED"},
    {"from":"StockpileAlert","to":"Forecast","cardinality":"1:1","storedIn":"same month ID","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"StockpileAlert","to":"Requisition","cardinality":"N:1","storedIn":"requisitionId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"WeeklyPurchaseReminder","to":"Requisition","cardinality":"N:1","storedIn":"requisitionId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"ActivityLog","to":"AuthUser","cardinality":"N:1","storedIn":"userId","mechanism":"ID string field","fromOptional":true,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"},
    {"from":"Alert","to":"AuthUser","cardinality":"N:1","storedIn":"userId","mechanism":"ID string field","fromOptional":false,"toOptional":true,"onDelete":"none","confidence":"CONFIRMED"}
  ]
}
```

---

# 6. Findings (for the application owner)

- **Subcollection cascade risk:** Firestore does not delete descendants with a parent document, and no Cloud Functions are configured. Deleting a Requisition, Assignment, AssignmentReceipt, or Inspection can leave nested child records. Rules restrict deletion for many core collections, but this is not a cascade. See `firestore.rules` lines 613-1238 and 1614-1808; repository deletion paths are in `lib/data/requisitions_repository.dart` and `lib/data/quality_repository.dart`.
- **Denormalized supplier quality summary:** Supplier `currentGrade`, defect rate/sample count, last inspection time, and last inspection ID are written alongside Inspection. The write plan is atomic in the client, but there is no background sync if data is later edited/deleted outside that flow. See `lib/data/quality_repository.dart` lines 54-105, 190-220 and `lib/data/inspection_write_plan.dart`.
- **Denormalized requisition counters and copies:** Requisition item/assignment ID arrays, open-assignment count and last assignment are maintained alongside child docs. Names and financial totals are also copied into requisition, assignment and receipt records. No server trigger repairs stale copies. See `lib/models/requisition.dart`, `lib/models/requisition_assignment.dart`, and `lib/data/requisitions_repository.dart`.
- **Missing rules match:** `harvestRecords` is read/written in client code but has no explicit rules match and appears excluded from the generic top-level fallback allowlist only by not being listed; therefore the fallback grants staff read/write under `/{collection}/{document=**}`. This is broader than a dedicated validated schema. See `lib/data/forecasting_repository.dart` lines 27-35 and `firestore.rules` lines 1885-1888.
- **Rules-only subcollections:** `requisitions/{id}/inspections` is referenced by rules for legacy inspection record handling but has no current client collection path/model discovered. The broad nested match at `firestore.rules` lines 1235-1237 grants staff reads only for nested reviews, not writes.
- **Index coverage:** Declared composite indexes cover suppliers, collection-group receivings, storage batches, fermentation batches, stock movements, requisitions, inspections, alerts and activity logs. Other multi-filter/order queries rely on Firestore automatic indexes or may prompt for a missing composite index. Reviewed definitions in `firestore.indexes.json`; no exact missing required index could be proven without executing every query against a populated database. `scans`, `evidence`, and `purchaseEvidence` disable indexing for `dataBase64`.
- **Inconsistent model shapes:** `ProductionRun.toFirestore()` writes legacy base form and richer batch form conditionally on `batchCode`; the rules allow start/finish shapes. `FermentationBatch` supports legacy receiving attributes directly, while current receiving has its own child entity. `Inspection` overlays supplier grading, dry pickup and wet pickup shapes in one collection. `AssignmentReceipt`/`Receiving` also have legacy and bean-type-specific fields. See `lib/models/production_run.dart`, `lib/models/fermentation_batch.dart`, `lib/models/inspection.dart`, `lib/models/assignment_receipt.dart`, `lib/models/purchase_receiving.dart`, and the matching validators in `firestore.rules`.
- **Potentially stale/unlinked fields:** `Requisition.triggerSourceId` is polymorphic and its target collection depends on trigger type; assignment names, supplier names, item names, and source-lot supplier names are snapshots. `ActivityLog.entityId` and Alert `targetType`/`targetId` are polymorphic rather than enforceable FKs. See `lib/models/requisition.dart`, `lib/models/activity_log.dart`, `lib/models/app_alert.dart`.
- **No Storage/RTDB/Functions:** `firebase.json` configures Auth and Firestore emulators, with one configured project (`cacao-app-9e4c8`). No Storage or RTDB rules/config or Cloud Functions codebase was found. Image data appears in Firestore Base64 (`avatarBase64`, `dataBase64`). Local scan capture uses SQLite, not a Firebase entity. See `firebase.json`, `.firebaserc`, `lib/firebase_options.dart`, `lib/models/app_user.dart`, `lib/models/scan.dart`, and `lib/features/requisitions/scan_capture_service.dart`.
- **Entity definition locations:** Auth/profile: `lib/models/app_user.dart`, `lib/data/users_repository.dart`; directories: `lib/models/consolidator.dart`, `lib/models/cashier.dart`, `lib/data/suppliers_repository.dart`; supplier/quality: `lib/models/supplier.dart`, `lib/models/inspection.dart`, `lib/models/pickup_inspection.dart`, `lib/models/wet_pickup_inspection.dart`, `lib/models/purchase_evidence.dart`; purchasing: `lib/models/requisition.dart`, `lib/models/requisition_item.dart`, `lib/models/requisition_review.dart`, `lib/models/requisition_assignment.dart`, `lib/models/supplier_quote.dart`, `lib/models/supplier_notice.dart`, `lib/models/assignment_receipt.dart`, `lib/models/purchase_receiving.dart`, `lib/models/scan.dart`; inventory/process: `lib/models/inventory_item.dart`, `lib/models/stock_movement.dart`, `lib/models/stock_count.dart`, `lib/models/fermentation_batch.dart`, `lib/models/drying_run.dart`, `lib/models/production_run.dart`; forecast/operations: `lib/models/harvest_record.dart`, `lib/models/forecast.dart`, `lib/models/stockpile_alert.dart`, `lib/models/activity_log.dart`, `lib/models/app_alert.dart`, `lib/models/app_setting.dart`, and `lib/data/weekly_purchasing.dart`.



