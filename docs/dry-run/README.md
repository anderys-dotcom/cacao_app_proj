# Cacao app dry run

This kit checks the Android staff app against the isolated `cacao-app-9e4c8` dev/test project. Start with [reset and seed](00-reset.md), then work through the feature files in numeric order. Use [results-template.md](results-template.md) for observations and keep screenshots free of credentials or personal data.

The [approved reset record](reset-review.md) lists the original deleted paths. A future reset requires a new live manifest and separate approval.

The 33 checks cover startup, Auth and PIN, profile and administration, dashboard and activity, alerts, requisitions, approval, purchasing and receiving, inventory and production, reports and scanner, supplier quality, forecasting, offline behavior, and Firestore access rules. Each file lists its code location, data, actions, expected state, failure signs, and cleanup. [Seed data](data/README.md) uses existing test staff UIDs and fictional operational records.

Account invitation and password changes are emulator-only. Removed process and telemetry prototypes are documented in the [archive](../archive/process-and-telemetry-prototypes.md).

## Run order

1. Confirm the project, Auth roles, and approved removal manifest in [00-reset.md](00-reset.md).
2. Back up, wipe, and seed. Check item opening quantities and all three preserved profile hashes.
3. Run `01-session-restore.md` through `33-security.md` in filename order. Save evidence in a copy of the results template.
4. Restore the desired state using [00-reset.md](00-reset.md) and verify preserved profiles again.

## Feature files

Each numbered Markdown file in this folder is one feature check. The number is its run order. Run a feature independently after restoring the seed where possible; linked purchasing and production flows require their earlier prerequisites.

### Individual checks

- [Session restore and splash](01-session-restore.md)
- [Email sign-in and sign-out](02-email-sign-in.md)
- [PIN setup, lock, and unlock](03-pin-lock.md)
- [Own profile and avatar](04-profile.md)
- [Staff invitation and role management](05-account-admin.md)
- [Password change and reset](06-password.md)
- [Home dashboard and navigation](07-home.md)
- [Activity history, filters, paging](08-activity.md)
- [Alerts inbox, read, navigation, preferences](09-alerts.md)
- [Draft, triggers, numbering, submission](10-requisition.md)
- [Requisition PDF export](11-requisition-pdf.md)
- [Manager review and signed approval](12-review.md)
- [Purchase assignment and cash advance](13-assignment.md)
- [Supplier quotes and selection](14-quotes.md)
- [Pickup quality inspection and evidence](15-pickup.md)
- [Receipts, purchase evidence, supplier notice](16-purchase.md)
- [Cash reconciliation and override](17-cash.md)
- [Physical receiving and discrepancy closure](18-receiving.md)
- [Wet-bean box receiving](19-wet-receiving.md)
- [Catalog, search, filters, item detail](20-catalog.md)
- [Manual movement and reversal](21-stock.md)
- [Monthly count and correction](22-count.md)
- [Fermentation reminders and completion](23-fermentation.md)
- [Sun drying start, extension, finish](24-drying.md)
- [Tablea start, finish, packaging](25-production.md)
- [Inventory PDF and Excel reports](26-report.md)
- [Camera scan and manual item lookup](27-scan.md)
- [Supplier directory and contacts](28-supplier.md)
- [Supplier inspection and grade](29-quality.md)
- [Harvest records and forecast](30-forecast.md)
- [Planning demand and quality settings](31-settings.md)
- [Offline cache and queued writes](32-offline.md)
- [Firestore access controls](33-security.md)


