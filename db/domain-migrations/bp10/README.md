# BP10 owner migrations

This is the canonical BP10 PostgreSQL owner-migration chain. It restores the already implemented BP10 field-activity and patrol persistence interfaces into the current owner-migration architecture; it does **not** restore the retired \`db/proposals\` tree.

The 26 SQL sources were recovered from the last pre-retirement repository state (\`777ad61ff589f2f9b25702c05934d281531dba91\`) and assigned unique, contiguous BP10 versions. Migration 0001 adds a fail-closed guard for incident deployments when the BP12 incident owner is not installed.

## Migration contents

1. Field-activity lifecycle and authoritative start/arrival/completion.
2. Field-activity read model.
3. Attendance recording.
4. Field-activity movement.
5. Movement read model.
6. Field-activity observations.
7. Observation read model.
8. Field-activity review read model.
9. Accepted handover.
10. Director-managed handover.
11. Terminal outcomes.
12. Offer/accept/decline handover.
13. Pause/resume.
14. Patrol beats and coverage plans.
15. BP09-backed mobile patrol vehicle readiness.
16. Patrol coverage lifecycle readers.
17. Contacts, traffic events, assistance requests and checkpoints.
18. Patrol coverage evidence.
19. BP02 authoritative access-node connector.
20. Field reports and review.
21. External handoff outbox.
22. Player-authorised BP02 gameworld approval and mapping.
23. Distance-exception road mapping.
24. BP11 read-only deployment reconciliation grant.
25. BP11 operator duty/qualification, communications readiness and handover-aware sign-off readers.

## Dependencies and deliberate exclusions

- Requires BP02 8/8, BP08 17/17, BP09 26/26, BP12 5/5, BP30 6/6, BP35 9/9, BP37 21/21 and BP42 10/10. Provider-owned consumer grants give sw_police_owner only the BP02 geography reads, BP30 governance reads, BP42 session reference and boolean/session-validation interfaces it needs.
- Does not install the BP12-owned incident timeline projection (historical proposal 0144 / BP12 migration 0097). Incident field activities are rejected by migration 0001 until \`sw_incident.incident\` exists. Non-incident patrol activity remains available.
- Does not install the separate access-point review queue proposal (historical proposal 0194): its durable worker identity and database adapter are not wired in the current runtime.
- Uses BP35's durable sw_runtime event-work API (submit, prerequisite, claim and finish) backed by the append-only sw_core.simulation_event log. BP35 migration 0004 must install the queue and grant BP10's owner role before BP10 can be applied. BP10 does not read BP42 principal/session tables directly. Creates schema and functions only. It does not create beats, coverage plans, player approvals, access-point mapping decisions, connectors, field activities, reports or handoff records. Those require their own authoritative runtime actions.

## Installation

\`scripts/migrate_bp10.py\` is read-only by default. It checks upstream ledgers, owner privileges, checksums, object ownership, game-role ACLs and that all BP10 operational tables remain empty. Production apply requires explicit \`--allow-production\`, a reviewed database-size baseline, a maximum growth ceiling and an approval reference. All pending migrations execute in one transaction.


## BP11 owner-boundary extensions

- Migration 0024 grants the BP11 communications owner read-only access to the canonical BP08 deployment ledger for restart reconciliation.
- Migration 0025 installs BP11 operator duty/qualification, BP09 console/channel/recipient/fallback readiness and BP10 handover-aware sign-off readers under `sw_police_owner`. It is applied only after BP11 migrations 0001–0017 exist.
- The runner supports `--through-version 0024` so the deployment reader grant can be installed before BP11, then `--through-version 0025` after BP11. The final BP10 ledger is 26/26.


## 0026 BP11 dispatch route evidence

Migration 0026 adds an append-only BP10-owned route-assessment ledger and controlled writer for the BP11 dispatch selector and deployment port. It stores feasible BP02/BP10 route evidence used at the committed dispatch tick, checks that the assessment matches an authorised BP08 deployment, and enforces idempotency. The database never fabricates or recalculates the route. No operational records are seeded.


## 0028 Dispatch route acknowledgement source/port contract

Migration 0028 aligns the acknowledgement writer with the BP11 runtime port: the port resolves the route-update queue row from the assessment, then submits the update ID, issued authority, source reference and idempotency key. The BP12 timeline records the supplied source reference; only the assigned non-player crew member can acknowledge the latest route at the current world tick.


## 0029 Backward-compatible route acknowledgement writer

Migration 0029 retains the earlier five-argument acknowledgement signature as a restricted wrapper over the six-argument BP11 runtime contract. This preserves older trusted callers while the current runtime supplies the explicit source reference through the six-argument writer.
