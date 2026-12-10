# BP41 criterion evidence register — 2026-12-10

**Branch:** `main`  
**Formal denominator:** 10 criteria from the BP17–BP44 streamlined acceptance catalogue.  
**Disposition:** **2 PASS · 7 PARTIAL · 1 UNVERIFIED — BP41 remains PARTIAL.** Latest focused mailbox/runtime verification: [run 48659307327](https://github.com/Joshuaogri/saltwater/actions/runs/48659307327), successful.  
**Scope rule:** Retain the existing compact reference service. No production Neon writes, migrations, seeds, imports or configuration changes.

## Evidence source

The existing BP41 focused workflow [run 48559783768](https://github.com/Joshuaogri/saltwater/actions/runs/48559783768) compiled `runtime/bp41_notifications_reporting.py` and passed the 11 focused tests recorded in the BP41 specification. Those tests verify the in-memory reference adapter and injected BP42 authorization hooks. They do not verify durable persistence, live provider delivery, complete source-domain integration or recovery.

## Criterion reconciliation

| Criterion | Result | Evidence and remaining boundary |
|---|---|---|
| BP41-AT-01 — Notification identity | PASS | `Notification` carries a stable UUID, source reference, recipient, purpose through rule ID, priority and creation tick. Creation and replay are covered by focused tests. |
| BP41-AT-02 — Authorised recipients | PARTIAL | BP42 authorization is required for source access, notification creation, notification reads and recipient interactions. Recipient identity is checked. The live Postgres directory now resolves active, non-player police personnel from BP03/BP06 canonical tables. Content-specific role, unit, assignment and case relationship restrictions are not yet applied. |
| BP41-AT-03 — Preference and channel | PARTIAL | Channel is explicit and required. Recipient preferences, frequency, quiet periods, opt-outs and mandatory-alert exceptions are not implemented. |
| BP41-AT-04 — Delivery lifecycle | PARTIAL | Queued, delivered, failed and unknown delivery outcomes are distinct; read, acknowledged, dismissed and archived interactions are separate. Direct messages now persist as BP38 records and support Inbox, Sent, opening/read and archive. Provider delivery attempts, deferred/cancelled states and acknowledgement receipts are not implemented. |
| BP41-AT-05 — Duplicate protection | PASS | Stable idempotency keys return the original notification on an identical replay and reject conflicting content. Covered by focused tests. |
| BP41-AT-06 — Content minimisation | PARTIAL | Report generation requires an injected redaction function and BP42 source checks; notification source/recipient checks fail closed. A complete recipient-specific preview policy and explicit hidden-truth filter are not composed at the BP41 boundary. |
| BP41-AT-07 — Report provenance | PARTIAL | Report snapshots retain stable ID, type, scope, period, source references, content, state, limitations, template version, actor, generated tick and supersession link. Query/filter definition, source versions and output integrity hash are not retained. |
| BP41-AT-08 — Reconciliation | UNVERIFIED | No executable reconciliation of report aggregates against canonical owner records, nor stale/missing-source reconciliation workflow, is present in the compact adapter. |
| BP41-AT-09 — Pause and persistence | PARTIAL | The mailbox now uses the existing BP38 Postgres record store in the composed application; NPC Director delivery is gated by BP42 and frozen while paused or the player is absent. A durable queued dispatch/retry workflow and BP39 recovery reconciliation remain absent. No persistence claim is made. |
| BP41-AT-10 — Evidence | PARTIAL | The focused workflow compiles BP41 and passes notification/report tests, mailbox tests, NPC Director/BP42 integration tests and bounded player-HTTP message-size tests. Durable queue recovery, report-source reconciliation and provider failure integration evidence remain absent. |

## Implementation boundaries

- `runtime/bp41_notifications_reporting.py` remains the compact in-memory reference adapter.
- The service requires injected BP42 authorization and source-scope/redaction callbacks; missing or denied authorization fails closed.
- No external provider is configured. A delivered state requires an explicit provider receipt.
- Unknown delivery outcomes cannot be overwritten blindly as successful delivery.
- Reports are immutable in-memory snapshots linked by supersession; this is not durable report storage.
- The separate notification/report service is not yet connected to the BP40 player workspace or live BP11/BP12/source-domain events.
- No production Neon writes, migrations, seeds, imports, uploads or configuration changes were performed. No Vercel operation was performed.

**Disposition:** BP41 is not complete. The compact reference baseline is retained and mapped to all ten formal criteria. The next implementation work is the smallest safe player/runtime integration over existing owner records, with current BP42 authorization and explicit unavailable-source states; durable persistence/provider integrations remain outside this no-Neon-write boundary.


## 2026-12-10 implementation update — mailbox integration

- `runtime/bp41_mailbox.py` now provides the durable BP38-backed mailbox service and a read-only `PostgresBP41PersonnelDirectory` over active non-player police personnel.
- `runtime/application.py` composes the mailbox by default without a migration, seed or production database write. Recipient lookup reads canonical BP03/BP06 personnel state.
- `runtime/simulation_director.py` exposes NPC-to-player delivery under a dedicated BP42 grant. The route checks the canonical player/runtime state and refuses delivery while paused or absent.
- The player command surface supports directory, inbox, sent, archived, send, open/read and archive operations. Player HTTP transport accepts bounded message payloads up to the defined request limit.
- The BP41 Messages screen now loads Inbox/Sent, opens messages, marks received messages read, archives received messages and composes messages using the active personnel directory. The screen uses the existing authenticated player command endpoint.
- Automatic notifications, report generation/retrieval, delivery attempts/receipts, report reconciliation and restart/queue recovery are still not complete. The 10-criterion disposition therefore remains unchanged.
- No Neon production writes, migrations, seeds or imports were performed; no Vercel operations were performed.
