# BP08 executable owner migration chain

The historical SQL proposals remain preserved under source-proposals. The executable chain is a reviewed current-contract integration surface for unit membership, command authority, roster planning, qualification and full-shift eligibility, controlled NPC assignment, and auditable reassignment.

## Ordered migrations

1. 0001 — unit deployment and effective membership, temporal post ownership, substantive command-role and post-staffing readers. It consumes BP05 ownership and BP06 service-reader interfaces. Acting-command output remains explicitly NULL until a BP05-owned acting-authority reader is installed; no proposal-only interface is assumed.
2. 0002 — roster plans, civilian classification and qualification policy, already-appointed NPC roster candidates, BP33 employment/leave/attendance/work-rest readiness and consolidated eligibility.
3. 0003 — controlled NPC slot assignment, release/cancellation history, and submit/authorise/publish roster-plan lifecycle.

The chain adapts legacy proposal references to the current BP06 dossier/service model and BP42 boolean player-binding reader. It does not use the obsolete sw_player.identity_binding table or personnel.service_status field. BP06 and BP33 remain owners of their source facts.

## Required provider interfaces

- BP05: authorised-post ownership/occupancy and reporting relationships.
- BP06 0014: read-only current-service view and effective-tick service reader for BP08.
- BP06 0015: read-only qualification-reference history for BP08.
- BP07: career episodes, substantive post appointments, occupancy and rank history.
- BP33 0005: read-only employment, leave, attendance and work/rest interfaces for BP08.
- BP42 0006: execute-only player-binding predicate for BP08; no principal/session table access.
- BP35/BP37: simulation event ledger and runtime tick/lock interfaces.

scripts/migrate_bp08.py is read-only by default and permits apply only to an explicitly named disposable database. It has no production apply mode. CI validates the owner chain in disposable PostgreSQL and exercises NPC assignment/release/reassignment while rejecting player-bound identities. No production Neon writes or cohort materialisation are performed by this migration chain.
