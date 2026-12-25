# BP10 owner migrations

This is the canonical BP10 PostgreSQL owner-migration chain. It restores the already implemented BP10 field-activity and patrol persistence interfaces into the current owner-migration architecture; it does **not** restore the retired \`db/proposals\` tree.

The 23 SQL sources were recovered from the last pre-retirement repository state (\`777ad61ff589f2f9b25702c05934d281531dba91\`) and assigned unique, contiguous BP10 versions. Migration 0001 adds a fail-closed guard for incident deployments when the BP12 incident owner is not installed.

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

## Dependencies and deliberate exclusions

- Requires BP02 7/7, BP08 16/16 (including migration 0016), BP09 24/24, BP30 3/3, BP35 3/3, BP37 21/21 and BP42 10/10. Provider-owned consumer grants give sw_police_owner only the BP02 geography reads, BP30 governance reads, BP42 session reference and boolean/session-validation interfaces it needs.
- Requires BP09 24/24, BP02 geography, BP30 governance, BP35 event history, BP37 temporal configuration and BP42 identity/permission interfaces.
- Does not install the BP12-owned incident timeline projection (historical proposal 0144 / BP12 migration 0097). Incident field activities are rejected by migration 0001 until \`sw_incident.incident\` exists. Non-incident patrol activity remains available.
- Does not install the separate access-point review queue proposal (historical proposal 0194): its durable worker identity and database adapter are not wired in the current runtime.
- Uses BP35's append-only sw_core.simulation_event log through a BP10-owned event writer; it does not depend on the retired sw_runtime event-work queue or read BP42 principal/session tables directly. Creates schema and functions only. It does not create beats, coverage plans, player approvals, access-point mapping decisions, connectors, field activities, reports or handoff records. Those require their own authoritative runtime actions.

## Installation

\`scripts/migrate_bp10.py\` is read-only by default. It checks upstream ledgers, owner privileges, checksums, object ownership, game-role ACLs and that all BP10 operational tables remain empty. Production apply requires explicit \`--allow-production\`, a reviewed database-size baseline, a maximum growth ceiling and an approval reference. All pending migrations execute in one transaction.
