# BP41 criterion evidence register — 2026-12-10

**Branch:** `main`  
**Formal denominator:** 10 criteria from the BP17–BP44 streamlined acceptance catalogue.  
**Disposition:** **2 PASS · 7 PARTIAL · 1 UNVERIFIED — BP41 remains PARTIAL.** Latest event-notification integration verification: [run 48661359727](https://github.com/Joshuaogri/saltwater/actions/runs/48661359727), successful.  
**Scope rule:** Retain the existing compact reference service. No production Neon writes, migrations, seeds, imports or configuration changes.

## Evidence source

The existing BP41 focused workflow [run 48559783768](https://github.com/Joshuaogri/saltwater/actions/runs/48559783768) compiled `runtime/bp41_notifications_reporting.py` and passed the 11 focused tests recorded in the BP41 specification. Those tests verify the in-memory reference adapter and injected BP42 authorization hooks. They do not verify durable persistence, live provider delivery, complete source-domain integration or recovery.

## Criterion reconciliation

| Criterion | Result | Evidence and remaining boundary |
|---|---|---|
| BP41-AT-01 — Notification identity | PASS | `Notification` carries a stable UUID, source reference, recipient, purpose through rule ID, priority and creation tick. Creation and replay are covered by focused tests. |
| BP41-AT-02 — Authorised recipients | PARTIAL | BP42 authorization is required for source access, notification creation, notification reads and recipient interactions. Recipient identity is checked. The live Postgres directory now resolves active, non-player police personnel from BP03/BP06 canonical tables. Content-specific role, unit, assignment and case relationship restrictions are not yet applied. |
| BP41-AT-03 — Preference and channel | PARTIAL | Channel is explicit and required. Recipient preferences, frequency, quiet periods, opt-outs and mandatory-alert exceptions are not implemented. |
| BP41-AT-04 — Delivery lifecycle | PARTIAL | Queued, delivered, failed and unknown delivery outcomes are distinct; read, acknowledged, dismissed and archived interactions are separate. Direct messages and event notifications now persist as BP38 records. Completed allow-listed BP35 events create an idempotent player notification before the event is committed; failed notification persistence retries the event. Inbox, Notifications, Sent, opening/read and archive are exposed. External provider delivery attempts, deferred/cancelled states and delivery receipts are not implemented. |
| BP41-AT-05 — Duplicate protection | PASS | Stable idempotency keys return the original notification on an identical replay and reject conflicting content. Covered by focused tests. |
| BP41-AT-06 — Content minimisation | PARTIAL | Report generation requires an injected redaction function and BP42 source checks; notification source/recipient checks fail closed. A complete recipient-specific preview policy and explicit hidden-truth filter are not composed at the BP41 boundary. |
| BP41-AT-07 — Report provenance | PARTIAL | Report snapshots retain stable ID, type, scope, period, source references, content, state, limitations, template version, actor, generated tick and supersession link. Query/filter definition, source versions and output integrity hash are not retained. |
| BP41-AT-08 — Reconciliation | UNVERIFIED | No executable reconciliation of report aggregates against canonical owner records, nor stale/missing-source reconciliation workflow, is present in the compact adapter. |
| BP41-AT-09 — Pause and persistence | PARTIAL | The mailbox and notification records are composed over the existing BP38 Postgres record store. Notifications are emitted from completed BP35 event work through a retry-safe completion listener; the BP42-authorised NPC Director checks that the runtime is running and the player is present. The event queue already supplies bounded retry and pause-aware dispatch, but BP39 restart/recovery reconciliation and a separate delivery-attempt ledger remain outstanding. Production write-path evidence has not been executed. No persistence claim is made. |
| BP41-AT-10 — Evidence | PARTIAL | The focused workflow compiles the BP41 mailbox, BP35 event engine and player integration; it passes BP41 notification/report tests, BP41 mailbox tests, event-engine completion-listener retry tests, BP42-authorised Simulation Director event delivery tests and bounded player-HTTP message-size tests. The live event-to-Postgres write path, BP39 recovery, report-source reconciliation and provider failure integration remain unverified. |

## Implementation boundaries

- `runtime/bp41_notifications_reporting.py` remains the compact in-memory reference adapter.
- The service requires injected BP42 authorization and source-scope/redaction callbacks; missing or denied authorization fails closed.
- No external provider is configured. A delivered state requires an explicit provider receipt.
- Unknown delivery outcomes cannot be overwritten blindly as successful delivery.
- Reports are immutable in-memory snapshots linked by supersession; this is not durable report storage.
- BP41 mailbox and Notifications folder are connected to the player command surface. BP12 incident intake now atomically enqueues an `INCIDENT_CREATED` work item in the existing BP35 queue; the player application registers a BP12 read-only reconciler, after which the existing BP42-authorised completion listener writes the BP41 notification through BP38. The code path is covered by unit tests, but has not been exercised against a live PostgreSQL runtime.
- No production Neon writes, migrations, seeds, imports, uploads or configuration changes were performed. No Vercel operation was performed.

**Disposition:** BP41 is not complete. The compact reference baseline is retained and mapped to all ten formal criteria. Case-owner assignment, BP05 Chief-term lifecycle events and BP16 overdue investigative tasks now have source-backed BP35 bridges. Leave decisions remain outstanding, plus report reconciliation, delivery receipts and BP39 restart recovery; live persistence/provider verification remains outside this no-Neon-write boundary.


## 2026-12-10 implementation update — mailbox integration

- `runtime/bp41_mailbox.py` now provides the durable BP38-backed mailbox service and a read-only `PostgresBP41PersonnelDirectory` over active non-player police personnel.
- `runtime/application.py` composes the mailbox by default without a migration, seed or production database write. Recipient lookup reads canonical BP03/BP06 personnel state.
- `runtime/simulation_director.py` exposes NPC-to-player delivery under a dedicated BP42 grant. The route checks the canonical player/runtime state and refuses delivery while paused or absent.
- The player command surface supports directory, inbox, sent, archived, send, open/read and archive operations. Player HTTP transport accepts bounded message payloads up to the defined request limit.
- The BP41 Messages screen now loads Inbox/Sent, opens messages, marks received messages read, archives received messages and composes messages using the active personnel directory. The screen uses the existing authenticated player command endpoint.
- At the time of this mailbox update, automatic notifications and official reports were not connected. BP12 incident notifications were added subsequently in the implementation update below. Report generation/retrieval, delivery attempts/receipts, report reconciliation and restart/queue recovery remain incomplete; the 10-criterion disposition is unchanged.
- No Neon production writes, migrations, seeds or imports were performed; no Vercel operations were performed.


## 2026-12-10 implementation update — automatic event notifications

- `runtime/event_engine.py` now supports trusted completion listeners. A listener runs after the owner handler has succeeded but before the event work is committed. If notification persistence fails, the event is returned to the existing bounded retry path; a notification cannot silently be lost while its event is marked complete.
- `runtime/simulation_director.py` applies the dedicated BP42 `bp41.notification.deliver` grant and refuses notification delivery while the simulation is paused, stopped or the player is absent.
- `runtime/bp41_mailbox.py` stores deterministic, idempotent event alerts as BP38 `mail_message` records. Notification identity is derived from the stable event ID, and the event's due tick is used so retries do not create conflicting versions.
- The Notifications folder and `mail notifications` command now list those records separately from direct Inbox messages. Opening an alert marks it read; the recipient can archive it.
- The initial event rules cover the existing event-engine codes for unit deployment issue/acknowledgement/change/start/completion/cancellation, field-activity handover and organisational command handover. BP12 incident creation is now connected through the bridge documented below. Case assignments, overdue tasks, leave decisions and Chief updates still need their authoritative source events and recipient rules.
- Focused verification passed: [GitHub Actions run 48660732610](https://github.com/Joshuaogri/saltwater/actions/runs/48660732610). GitHub Pages deployment passed: [run 48660732792](https://github.com/Joshuaogri/saltwater/actions/runs/48660732792).
- The event-to-Postgres write path and restart recovery have not been exercised against a live database. No Neon production writes, migrations, seeds or imports were performed; no Vercel operations were performed.


## 2026-12-10 implementation update — BP12 incident notification bridge

- `PostgresIncidentService.create()` now enqueues `INCIDENT_CREATED` through the existing `sw_runtime.submit_event_work` function inside the same PostgreSQL transaction as canonical incident creation. If event-work insertion fails, the incident transaction rolls back; an idempotent repeat detects the existing work item and does not enqueue a duplicate.
- `runtime/bp12_incident_created_handler.py` verifies the canonical incident identity and original `created_event_id` causation link without recreating or changing the incident. The existing player application registers this handler with BP35.
- `runtime/bp41_mailbox.py` now recognises `INCIDENT_CREATED` as an allowed notification type. On successful BP35 reconciliation, the existing completion listener and BP42 NPC Director grant persist one deterministic BP38-backed alert in the Notifications folder.
- Verification: [Saltwater fast feedback run 48665712477](https://github.com/Joshuaogri/saltwater/actions/runs/48665712477) passed, including compilation, the BP12 incident-command group (99 tests) and runtime orchestration tests.
- The integration is source-code and unit-test verified only. No live PostgreSQL event queue, BP38 notification write, runtime dispatch or restart recovery was exercised. Case-owner assignment, overdue tasks, leave decisions, Chief updates, official reports and full BP41 reconciliation remain outstanding.
- Formal criterion disposition remains **2 PASS, 7 PARTIAL, 1 UNVERIFIED**. No Neon production writes, migrations, seeds or imports were performed; no Vercel operations were performed.


## 2026-12-10 implementation update — BP15 case-owner assignment notification bridge

- The player command path now exposes canonical BP15 case lookup and expected-owner compare-and-set assignment using the existing PostgreSQL case ledger.
- The assignment writer now records the BP15 case-history event, a canonical `sw_core.simulation_event` causation record and a `CASE_OWNER_ASSIGNED` BP35 work item in the same PostgreSQL transaction. Stable event/work idempotency keys bind the three records; missing event registration or a provenance mismatch aborts the transaction.
- Repository migration `0103_bp15_case_owner_assignment_event.sql` registers the event type. It has not been applied to production Neon.
- `runtime/bp15_case_owner_assigned_handler.py` verifies the append-only case event and its source event. The player application registers it with the existing BP35 engine; the BP41 mailbox allow-list displays **Case owner assigned**. The existing BP42-authorised NPC Director and BP38 mailbox record path are reused.
- Focused verification passed in [Saltwater fast feedback run 48670061172](https://github.com/Joshuaogri/saltwater/actions/runs/48670061172), including compile, BP15 case-management, runtime orchestration, BP41 notifications/reporting and player-interface groups. These are database-free tests; no live PostgreSQL event dispatch or BP38 notification write is claimed.
- Formal criterion disposition remains **2 PASS, 7 PARTIAL, 1 UNVERIFIED**. No production Neon writes, migrations, seeds or imports were performed; no Vercel operations were performed.


## 2026-12-11 implementation update — BP05 Chief-term lifecycle notification bridge

- The existing BP05 CHIEF_TERM_LIFECYCLE_RECORDED canonical event and append-only chief_term_event ledger are now connected to BP35 by migration 0104_bp05_chief_term_event_bp35_bridge.sql.
- An AFTER INSERT trigger queues one idempotent BP35 work item in the same transaction as the canonical BP05 lifecycle event. It carries the original simulation_event.event_id as causation and fails the source transaction if work cannot be queued.
- runtime/bp05_chief_term_lifecycle_handler.py performs read-only reconciliation of the lifecycle ledger row and canonical event attributes. The player application registers the handler; the BP41 mailbox allow-list labels the notification Chief term update.
- The existing BP42-authorised NPC Director and BP38 mailbox persistence are reused. The bridge does not choose a player/NPC renewal decision or create an appointment; it only reports a lifecycle decision already recorded by BP05.
- Focused verification passed in [BP41 focused run 48671509578](https://github.com/Joshuaogri/saltwater/actions/runs/48671509578), including the BP05 handler and migration-contract tests. The migration is repository code only and has not been applied to production Neon. No live PostgreSQL dispatch, BP38 notification write or BP39 restart recovery is claimed. BP41 remains 2 PASS, 7 PARTIAL, 1 UNVERIFIED.


## 2026-12-11 implementation update — BP16 overdue investigative tasks

- BP16 already stores optional task due_tick and status in its durable investigation snapshot. The new BP37 recurring scan reads those authoritative snapshots once per simulation tick and selects only tasks whose due_tick is earlier than the current tick and whose state remains OPEN, ASSIGNED, IN_PROGRESS or BLOCKED.
- Each overdue task is submitted through the existing BP35 event-work function with a stable SHA-256-derived idempotency key. Migration 0105 registers BP16_TASK_OVERDUE; it adds no tables and is repository-only.
- The read-only BP16 reconciler reopens the authoritative investigation snapshots and verifies the task is still overdue and open before BP42-authorised NPC Director delivery. Resolved tasks fail closed and are not announced as overdue.
- BP41 mailbox title: Investigative task overdue. The recurring schedule is registered only when the event engine is available and uses the existing BP37 scheduler.
- Focused verification is pending. No production Neon migration or write, live schedule execution, BP35 dispatch, BP38 notification persistence or BP39 restart recovery is claimed. BP41 remains 2 PASS, 7 PARTIAL, 1 UNVERIFIED.


## 2026-12-29 implementation update — production contracts, drafts and scheduled reports

**Production Neon installation:** Global migration 0026 and BP42 migration 0019 are installed. The live state was independently verified at global migration 26, BP42 migration 19, 25 canonical contracts (including both BP41 contracts), zero BP41 mail/report records seeded, 397 active player grants and 22 player-command grants. Exactly one new BP39 checkpoint was captured and validated at schema watermark 26. Database growth from the approved baseline was 40,960 bytes, within the separately approved 1 MiB ceiling. Checkpoint: `3b328143-aa24-414f-be6c-309254e78560`.

**Mailbox drafts:** Player commands and the Messages UI now support saving addressed drafts, listing/reopening the Drafts folder and sending a saved draft once. Drafts remain out of Sent until sent. The focused workflow [run 52512700992](https://github.com/Joshuaogri/saltwater/actions/runs/52512700992) passed. Disposable PostgreSQL [run 52512577635](https://github.com/Joshuaogri/saltwater/actions/runs/52512577635) passed draft persistence across service recreation and one successor version on send.

**First scheduled report producer:** `runtime/bp41_report_producers.py` reads BP16's authoritative investigation snapshots and issues a redacted daily overdue-task summary. It is registered on the shared BP37 scheduler at 1,440 simulation-tick intervals, carries source references and source versions, reports status aggregates only, marks capped scans partial, and checks for an already-issued period before retrying. The runtime composition registers it with the existing BP41 report service and Simulation Director. Focused workflow [run 52513732274](https://github.com/Joshuaogri/saltwater/actions/runs/52513732274) passed, including six producer tests and all existing BP41 focused groups.

**Provider receipt persistence:** Global migration 0027 and schema manifest 0027 now define the restricted BP38 `bp41.notification_delivery` contract and `notification` reference namespace. `NotificationReportService.record_delivery` now requires a named service actor, provider identity and trusted simulation tick when durable storage is configured. Confirmed delivery requires a receipt; failed/unknown outcomes cannot claim one. The record stores only notification identity, provider/state/receipt metadata, service actor and tick—never notification body/content. It replays from BP38 after service recreation and rejects conflicting terminal outcomes. The running application deliberately keeps `authorize_service` set to deny, so no provider can currently send or record a live delivery. Focused workflow [run 52514212552](https://github.com/Joshuaogri/saltwater/actions/runs/52514212552) passed; disposable PostgreSQL workflow [run 52514324311](https://github.com/Joshuaogri/saltwater/actions/runs/52514324311) passed, including a service-restart receipt replay and confirmation that message body content is absent.

**Still outstanding:** Migration 0027 is repository/disposable-tested only and has not been applied to production Neon; the prior production approval covered only migrations 0026 and BP42 0019. A separate exact production approval is required before applying 0027. No external provider is configured, no live provider calls have occurred, and no scheduled report has yet been observed executing in the live runtime. Runtime deployment and live schedule verification are not claimed complete. No new production Neon writes, Vercel deployment or Render operation were performed for this work.

BP41 remains **PARTIAL**. Production schema installation for migrations 0026/0019 is complete; the new receipt contract 0027, provider activation and live scheduled execution remain pending.


## 2026-12-29 implementation update — receipt outcome coverage and deferred scheduler registration

- Durable receipt replay now validates the exact BP41 contract field set, canonical notification UUID, terminal-only delivery state, provider identity, service actor identity, nonnegative integer simulation tick, stable idempotency key, and receipt/state consistency. Malformed records and conflicting duplicate outcomes fail closed.
- Disposable PostgreSQL coverage now verifies that both `FAILED` and `UNKNOWN` delivery outcomes survive service recreation, retain no success receipt, and cannot be silently changed to `DELIVERED`. The receipt ledger contains no notification body. [Run 52515700358](https://github.com/Joshuaogri/saltwater/actions/runs/52515700358) passed.
- The daily report schedule is now registered lazily by the existing BP37 retirement/tick coordinator after the canonical runtime is running and the player is present. Application construction during bootstrap no longer attempts to create gameplay schedules. A lifecycle test verifies that no schedule is created while stopped/ready, exactly one is created after activation, and repeated registration is idempotent. BP41 focused workflow [run 52516035696](https://github.com/Joshuaogri/saltwater/actions/runs/52516035696) passed; runtime-orchestration regression in [run 52516035731](https://github.com/Joshuaogri/saltwater/actions/runs/52516035731) is being checked separately.
- A read-only production Neon audit confirmed global migration 0026, BP42 migration 0019, and the BP41 `mail_message`/`report_snapshot` contracts in `sw_core.record_schema_contract`. The production record registry does not yet contain `bp41.notification_delivery`; migration 0027 remains unapplied. This is expected and remains approval-gated.
- No production writes, external provider calls, Vercel operations or Render operations were performed. BP41 remains PARTIAL; provider activation, live report execution, and production installation of migration 0027 remain outstanding.


## 2026-12-29 implementation update — migration 0027 read-only production preflight

- The BP41 production preflight workflow was refreshed to target only global migration 0027 and to verify that BP42 migration 0019 is already current. It runs with PostgreSQL default transaction read-only enabled and has no production apply path.
- Read-only preflight passed against the exact production target: project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4` (`production`), database `neondb`, direct connection. Evidence: [run 52516929841](https://github.com/Joshuaogri/saltwater/actions/runs/52516929841).
- Current baseline: database size **158,638,080 bytes** (151.289 MiB); global migration 26; BP42 migration 19; 25 canonical contracts; 2 BP41 contracts; zero BP41 canonical records; 397 active player grants; 22 player-command grants; one validated BP39 checkpoint at watermark 26 with 25 domain groups (2 BP41 groups).
- The sole pending global migration is `0027_bp41_notification_delivery_receipt_contract.sql`, artifact size **2,111 bytes**. SQL SHA-256: `313cc1aec1289edc59f6ba3a019c5bc8eea89f596c6403edabca1a9a59b73742`. Manifest SHA-256: `4933e888495a5dac094dd7dfd194439df8a5ca9b3ff1578e76b820fbfc6fa4d2`. Exact plan SHA-256: `85d7eb4310e9aa8556ab753370b7bbc63532d32f60f263e6cd2224f34d767d51`; the runner's plan-bound reference is `APPROVED:85d7eb4310e9aa8556ab753370b7bbc63532d32f60f263e6cd2224f34d767d51`.
- The plan-bound reference is not user authorization. Migration 0027 remains unapplied; no production write or provider activation occurred. A separate explicit chat authorization is still required before any production installation, and the install workflow must enforce the exact preflight plan and a newly approved growth ceiling.


## 2026-12-29 implementation update — migration 0027 and BP39 watermark-27 checkpoint installed

- The user explicitly approved production migration 0027 and exactly one BP39 checkpoint at schema watermark 27, with a maximum total database growth of 1,048,576 bytes. Approval reference: `CHAT-AUTHORIZATION-2026-12-29-BP41-NEON-INSTALL-0027-APPROVE-1MIB`.
- The guarded installer applied only global migration 0027. The migration runner verified the reviewed target, SQL checksum, manifest checksum and plan hash, and enforced the growth ceiling inside the migration transaction. Migration application measured zero database growth.
- A follow-up read-only preflight verified migration 0027 was installed with the exact expected SQL and manifest checksums, global migration 27, BP42 migration 19, 26 canonical contracts, 3 BP41 contracts, 0 BP41 canonical records, and 1 BP41 `notification_delivery` contract. Evidence: [read-only preflight run 52519567526](https://github.com/Joshuaogri/saltwater/actions/runs/52519567526).
- The installer then captured and validated exactly one new BP39 checkpoint at watermark 27: `e591af2d-09e8-4219-9064-629c6ec5a55a`. Its checkpoint state is stopped runtime, player absent, world tick 0, population 9,500 and businesses 0. It contains 26 domain-record groups, including 3 BP41 groups.
- Final independent read-only verification passed in [installer run 52519636695](https://github.com/Joshuaogri/saltwater/actions/runs/52519636695). The database grew from 158,638,080 bytes to 158,662,656 bytes: **24,576 bytes total**, below the approved 1 MiB ceiling. There are 14 BP39 checkpoints total, including exactly one validated watermark-27 checkpoint.
- Final BP41 storage state: 3 BP41 contracts; zero BP41 canonical records seeded; one restricted `bp41.notification_delivery@1` contract. No gameplay messages, reports, notifications or delivery receipts were seeded.
- No external provider was configured, enabled or called. Application service authorization remains disabled. Provider activation, live provider delivery, and live scheduled-report execution remain outstanding.

BP41 production schema installation for migrations 0026, 0027 and BP42 0019 is complete. BP41 remains **PARTIAL** overall because provider integration/activation and live scheduled-report execution have not been completed.
