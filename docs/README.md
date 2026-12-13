# Cacao app documentation

The [current Android release and installation guide](releases/README.md) is the starting point for downloading the app. The [project README](../README.md) summarizes the app and development workflow.

## Getting started

- [Firebase setup](getting-started/firebase-setup.md) explains project access, Android configuration, and rules deployment.

## Current feature guides

- [Activity history](features/activity-history.md) describes the audit feed and filters.
- [Alerts inbox and preferences](features/alerts-inbox-and-preferences.md) covers operational alerts and per-user choices.
- [Drying runs](features/drying-runs.md) follows fermented beans into dried stock.
- [Harvest history and forecast](features/harvest-history-and-forecast.md) explains seasonal projections.
- [Inventory scan and reports](features/inventory-scan-and-reports.md) covers item lookup and reports.
- [Manual stock movements](features/manual-stock-movements.md) covers entries, dispatches, and reversals.
- [Staff access and profile](features/staff-access-and-profile.md) covers sign-in, PIN, roles, and profile editing.
- [Supplier contacts and quality](features/supplier-contacts-and-quality.md) covers the directory and grading.

## Dry run

- [Dry run kit](dry-run/README.md) is the ordered feature checklist and setup guide.
- [Reset and restore](dry-run/00-reset.md) identifies approved data scopes, backups, seeding, and recovery.
- [Approved reset record](dry-run/reset-review.md) lists every deleted Firestore path and protected profile.
- [Seed data](dry-run/data/README.md) describes fictional records tied to existing staff UIDs.
- [Results template](dry-run/results-template.md) records pass, fail, and evidence.
- [Private backups](dry-run/backup/) are ignored by Git and must stay on the operator's machine.

## Archive

- [Feature audit](archive/feature-audit.md) is the historical implementation audit.
- [Flowchart pre-push checklist](archive/flowchart-pre-push-checklist.md) is a device-specific older checklist.
- [Test data](archive/test-data.md) is the older scenario catalog.
- [Inventory fix and redesign plan](archive/inventory-fix-and-redesign-plan.md) records completed phases and earlier interim states.
- [Inventory UI plan](archive/inventory-ui-plan.md) is the superseded screen proposal.
- [Phase 4 live manifest](archive/phase4-live-manifest.json) is a historical data manifest. Do not execute it.
- [Process and telemetry prototypes](archive/process-and-telemetry-prototypes.md) records the removed experimental screens.

## Dry run feature checks

- [Session restore and splash](dry-run/01-session-restore.md) checks session restore and splash.
- [Email sign-in and sign-out](dry-run/02-email-sign-in.md) checks email sign-in and sign-out.
- [PIN setup, lock, and unlock](dry-run/03-pin-lock.md) checks pin setup, lock, and unlock.
- [Own profile and avatar](dry-run/04-profile.md) checks own profile and avatar.
- [Staff invitation and role management](dry-run/05-account-admin.md) checks staff invitation and role management.
- [Password change and reset](dry-run/06-password.md) checks password change and reset.
- [Home dashboard and navigation](dry-run/07-home.md) checks home dashboard and navigation.
- [Activity history, filters, paging](dry-run/08-activity.md) checks activity history, filters, paging.
- [Alerts inbox, read, navigation, preferences](dry-run/09-alerts.md) checks alerts inbox, read, navigation, preferences.
- [Draft, triggers, numbering, submission](dry-run/10-requisition.md) checks draft, triggers, numbering, submission.
- [Requisition PDF export](dry-run/11-requisition-pdf.md) checks requisition pdf export.
- [Manager review and signed approval](dry-run/12-review.md) checks manager review and signed approval.
- [Purchase assignment and cash advance](dry-run/13-assignment.md) checks purchase assignment and cash advance.
- [Supplier quotes and selection](dry-run/14-quotes.md) checks supplier quotes and selection.
- [Pickup quality inspection and evidence](dry-run/15-pickup.md) checks pickup quality inspection and evidence.
- [Receipts, purchase evidence, supplier notice](dry-run/16-purchase.md) checks receipts, purchase evidence, supplier notice.
- [Cash reconciliation and override](dry-run/17-cash.md) checks cash reconciliation and override.
- [Physical receiving and discrepancy closure](dry-run/18-receiving.md) checks physical receiving and discrepancy closure.
- [Wet-bean box receiving](dry-run/19-wet-receiving.md) checks wet-bean box receiving.
- [Catalog, search, filters, item detail](dry-run/20-catalog.md) checks catalog, search, filters, item detail.
- [Manual movement and reversal](dry-run/21-stock.md) checks manual movement and reversal.
- [Monthly count and correction](dry-run/22-count.md) checks monthly count and correction.
- [Fermentation reminders and completion](dry-run/23-fermentation.md) checks fermentation reminders and completion.
- [Sun drying start, extension, finish](dry-run/24-drying.md) checks sun drying start, extension, finish.
- [Tablea start, finish, packaging](dry-run/25-production.md) checks tablea start, finish, packaging.
- [Inventory PDF and Excel reports](dry-run/26-report.md) checks inventory pdf and excel reports.
- [Camera scan and manual item lookup](dry-run/27-scan.md) checks camera scan and manual item lookup.
- [Supplier directory and contacts](dry-run/28-supplier.md) checks supplier directory and contacts.
- [Supplier inspection and grade](dry-run/29-quality.md) checks supplier inspection and grade.
- [Harvest records and forecast](dry-run/30-forecast.md) checks harvest records and forecast.
- [Planning demand and quality settings](dry-run/31-settings.md) checks planning demand and quality settings.
- [Offline cache and queued writes](dry-run/32-offline.md) checks offline cache and queued writes.
- [Firestore access controls](dry-run/33-security.md) checks firestore access controls.


