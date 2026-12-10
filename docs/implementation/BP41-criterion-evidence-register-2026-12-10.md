# BP41 criterion evidence register — 2026-12-10

**Branch:** `main`  
**Formal denominator:** 10 criteria from the BP17–BP44 streamlined acceptance catalogue.  
**Disposition:** **2 PASS · 7 PARTIAL · 1 UNVERIFIED — BP41 remains PARTIAL.**  
**Scope rule:** Retain the existing compact reference service. No production Neon writes, migrations, seeds, imports or configuration changes.

## Evidence source

The existing BP41 focused workflow [run 48559783768](https://github.com/Joshuaogri/saltwater/actions/runs/48559783768) compiled `runtime/bp41_notifications_reporting.py` and passed the 11 focused tests recorded in the BP41 specification. Those tests verify the in-memory reference adapter and injected BP42 authorization hooks. They do not verify durable persistence, live provider delivery, complete source-domain integration or recovery.

## Criterion reconciliation

| Criterion | Result | Evidence and remaining boundary |
|---|---|---|
| BP41-AT-01 — Notification identity | PASS | `Notification` carries a stable UUID, source reference, recipient, purpose through rule ID, priority and creation tick. Creation and replay are covered by focused tests. |
| BP41-AT-02 — Authorised recipients | PARTIAL | BP42 authorization is required for source access, notification creation, notification reads and recipient interactions. Recipient identity is checked. A live authoritative resolver for role, unit, assignment and case relationships is not composed. |
| BP41-AT-03 — Preference and channel | PARTIAL | Channel is explicit and required. Recipient preferences, frequency, quiet periods, opt-outs and mandatory-alert exceptions are not implemented. |
| BP41-AT-04 — Delivery lifecycle | PARTIAL | Queued, delivered, failed and unknown delivery outcomes are distinct; read, acknowledged, dismissed and archived interactions are separate. Sent, deferred, cancelled and durable attempt history are not implemented. |
| BP41-AT-05 — Duplicate protection | PASS | Stable idempotency keys return the original notification on an identical replay and reject conflicting content. Covered by focused tests. |
| BP41-AT-06 — Content minimisation | PARTIAL | Report generation requires an injected redaction function and BP42 source checks; notification source/recipient checks fail closed. A complete recipient-specific preview policy and explicit hidden-truth filter are not composed at the BP41 boundary. |
| BP41-AT-07 — Report provenance | PARTIAL | Report snapshots retain stable ID, type, scope, period, source references, content, state, limitations, template version, actor, generated tick and supersession link. Query/filter definition, source versions and output integrity hash are not retained. |
| BP41-AT-08 — Reconciliation | UNVERIFIED | No executable reconciliation of report aggregates against canonical owner records, nor stale/missing-source reconciliation workflow, is present in the compact adapter. |
| BP41-AT-09 — Pause and persistence | PARTIAL | The reference service is explicitly in-memory. It has no BP38/BP39 durable queue, restart recovery or BP37 pause-aware dispatch integration. No persistence claim is made. |
| BP41-AT-10 — Evidence | PARTIAL | The focused workflow and 11 service regressions provide bounded unit evidence for identity, idempotency, BP42 fail-closed access, recipient scope, redaction and supersession. Durable recovery, source reconciliation and provider failure integration evidence remain absent. |

## Implementation boundaries

- `runtime/bp41_notifications_reporting.py` remains the compact in-memory reference adapter.
- The service requires injected BP42 authorization and source-scope/redaction callbacks; missing or denied authorization fails closed.
- No external provider is configured. A delivered state requires an explicit provider receipt.
- Unknown delivery outcomes cannot be overwritten blindly as successful delivery.
- Reports are immutable in-memory snapshots linked by supersession; this is not durable report storage.
- The separate notification/report service is not yet connected to the BP40 player workspace or live BP11/BP12/source-domain events.
- No production Neon writes, migrations, seeds, imports, uploads or configuration changes were performed. No Vercel operation was performed.

**Disposition:** BP41 is not complete. The compact reference baseline is retained and mapped to all ten formal criteria. The next implementation work is the smallest safe player/runtime integration over existing owner records, with current BP42 authorization and explicit unavailable-source states; durable persistence/provider integrations remain outside this no-Neon-write boundary.
