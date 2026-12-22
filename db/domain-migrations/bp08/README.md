# BP08 executable owner migration chain

The historical SQL proposals remain preserved under source-proposals. The executable chain is the reviewed current-contract integration surface for unit profiles, unit membership, command authority, roster planning, qualification and full-shift eligibility, controlled NPC assignment, release/cancellation, and auditable reassignment.

## Ordered migrations

1. 0001 — unit deployment and effective membership, temporal post ownership, substantive command-role and post-staffing readers. It consumes BP05 ownership and BP06 service-reader interfaces. Acting-command output remains explicitly NULL until a BP05-owned acting-authority reader is installed; no proposal-only interface is assumed.
2. 0002 — roster plans, civilian classification and qualification policy, already-appointed NPC roster candidates, BP33 employment/leave/attendance/work-rest readiness and consolidated eligibility.
3. 0003 — controlled NPC slot assignment, release/cancellation history, and submit/authorise/publish roster-plan lifecycle.
4. 0004 — capability-qualification requirement ledger and immutable readiness guard; extends unit readiness with qualification coverage and adds the BP42 permission-checked, session-scoped roster reader.

The chain adapts legacy proposal references to the current BP06 dossier/service model and BP42 boolean player-binding reader. It does not use the obsolete `sw_player.identity_binding` table or `personnel.service_status` field. BP06 and BP33 remain owners of their source facts.

## Required provider interfaces

- BP02 0004–0005: spatial location resolver and canonical location-record resolver; BP08 consumes `sw_geo.resolve_bp02_location_record(text)`.
- BP03 0003: read-only person-reference interface for HR.
- BP04 0038–0039: read-only organisation/employer interface and canonical police employer.
- BP05 0014: HR read-only Chief-term interface and police-schema usage.
- BP05: authorised-post ownership/occupancy and reporting relationships.
- BP06 0014: read-only current-service view and effective-tick service reader for BP08.
- BP06 0015: read-only qualification-reference history for BP08.
- BP07: career episodes, substantive post appointments, occupancy and rank history.
- BP33 0005: read-only employment, leave, attendance and work/rest interfaces for BP08.
- BP42 0006: execute-only player-binding predicate for BP08; no principal/session table access.
- BP35/BP37: simulation event ledger and runtime tick/lock interfaces; BP37 0008 grants BP08 the read-only temporal-configuration reader.
- BP42: execute-only permission-match reader for the protected roster reader; no principal/session table access.

## Production Neon release — 2026-12-22

**BP08 production schema/interface release: SUCCESS — migrations 0001–0004 installed (4/4).** The guarded production read-only/preflight/apply audit completed successfully in [GitHub Actions run 51170968656](https://github.com/Joshuaogri/saltwater/actions/runs/51170968656), commit `02d6dae56672266bf02467170b6f7bf620139859`. The complete owner-chain disposable acceptance passed in [run 51170968650](https://github.com/Joshuaogri/saltwater/actions/runs/51170968650). The earlier 3/3 release record is superseded by this 4/4 release.

The prerequisite production ledgers are reconciled: BP02 5/5, BP03 3/3, BP04 39/39, BP05 12/12, BP06 12/12, BP07 9/9, BP07 operations 1/1, BP33 8/8, BP35 3/3, BP37 8/8 and BP42 7/7. BP02 supplies both location resolver contracts; BP37 supplies the temporal-configuration reader; BP05/BP06 supply the HR/provider grants; BP04 0039 supplies the canonical police employer; BP33 supplies its eight HR owner migrations; BP42 supplies the session/permission checks.

Direct Neon read-back after release:

- Database size: 134,488,064 bytes (release baseline 134,356,992 bytes; total growth 131,072 bytes / 0.125 MiB; BP08 migration 0004 itself added 114,688 bytes).
- All four BP08 owner migrations and checksums are present. The unit-readiness view exposes 20 columns, including capability-qualification readiness; both capability-requirement objects and the protected `unit_roster_at_tick` reader are installed.
- 31 unit profiles are installed.
- Unit memberships, deployments, roster plans, shift instances, coverage slots, roster assignments, roster-plan events and capability-qualification requirements: all zero.
- HR employment episodes and work/rest policy versions: zero.
- Police baseline remains 500 personnel, 500 career episodes, 918 career events and 418 rank assignments.
- Career post appointments and Chief terms: zero. Auth principals and sessions: zero.
- No police personnel is player-bound. Runtime remains unopened at tick 0, player absent and bootstrap open.

This completes BP08's production migration and owner-interface installation. It does **not** claim that opening rosters or personnel assignments have been materialised. Those remain deliberately absent while the production world is unopened; this chain does not create a player, appoint a Chief, or fabricate NPC career/post history.

## Migration runner and validation

`scripts/migrate_bp08.py` is read-only by default. Production apply requires explicit `--apply`, `--allow-production`, the expected database name, an approval reference and a database-growth ceiling. CI validates the owner chain in disposable PostgreSQL and exercises NPC assignment/release/reassignment while rejecting player-bound identities. No production cohort materialisation is performed by this migration chain.
