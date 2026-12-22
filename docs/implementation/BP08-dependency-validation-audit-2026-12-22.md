# BP08 dependency and validation audit

Audit date: 2026-12-22  
Audited branch: `main`  
Audited source state: `af414ed64c3c78a4d072ab666576ebad2066ee5e` (before this audit note)

## Findings

1. The BP08 directory contains a recovered 47-file source-proposal archive, not an ordered migration chain. There are no numbered, owner-managed BP08 production migrations in `db/domain-migrations/bp08/`.
2. The archive now contains all 47 BP08 proposal files present in historical parent commit `777ad61ff589f2f9b25702c05934d281531dba91`. This is a complete recovery of that historical source set, but not proof that every proposal is current, non-overlapping, or suitable for production. Superseded drafts and duplicate object definitions still require reconciliation.
3. `.github/workflows/pkg001-disposable-postgres.yml` still invokes 226 files under the removed `db/proposals/` path. A tree comparison against `main` found all 226 references missing. This workflow is not a valid current disposable validation route until it is migrated to the current owner-migration layout.
4. No production migration, Neon write, opening-cohort allocation, unit membership, post appointment, classification, or roster publication was performed by this audit.

## Confirmed ordering constraints in the recovered SQL

- **Base unit model first:** 0026 creates `unit_profile`, `unit_membership`, deployment/status structures, and readiness readers. It depends on the established BP05/BP06/BP07 organisational, personnel, authorised-post, career-appointment, event and current-organisation contracts.
- **Effective membership interval correction:** 0048 alters membership indexes/guards and replaces readiness logic; it must follow 0026.
- **Temporal ownership integration:** 0070 replaces the membership writer/readers to use BP05's effective-dated post ownership reader; it must follow 0026/0048 and the BP05 owner interface.
- **Protected roster reader:** 0122 depends on BP42 session/permission matching and the BP07/BP08 career/personnel projections; it follows the membership model and its upstream access contracts.
- **Geographic responsibility/attachments:** 0242 creates the responsibility and temporary-attachment tables and lifecycle writers. It depends on the unit model, event writer, command-role authority and runtime pause/event-work contracts.
- **Deployment-order integration:** 0241 references the geographic responsibility tables and geographic event functions created by 0242. Therefore 0242 must precede 0241, notwithstanding their numeric filenames.
- **Attachment duration guard:** 0245 alters the temporary-attachment lifecycle and reads BP37's active temporal configuration. It follows 0242 and requires the BP37 temporal configuration interface.
- **Unit lifecycle/status controls:** 0243 depends on the base unit/status model, geographic attachment structures, event-work/runtime contracts, and duty-roster structures.
- **Profile integrity:** 0244 adds constraints to the 0026 unit profile table; it follows 0026.
- **Civilian classification gate:** 0246 depends on BP06 personnel/service identity, BP07 career-post appointments and BP05 position definitions; it creates classification definitions and guards but deliberately seeds no individual classifications.
- **Qualification policy gate:** 0247 depends on BP05 position definitions and BP32 qualification references/requirements. It is fail-closed when policy is absent.
- **Opening allocation ledger:** 0248 references personnel, position definitions, unit profiles, authorised posts and civilian classification definitions. It must follow 0026 and 0246, and cannot be populated until a separately reviewed and authorised allocation execution exists.

## Required reconciliation before a migration chain can be authored

1. Recover and inventory every BP08 source proposal referenced by the extant acceptance suite and historical integrated workflow; identify superseded drafts and the canonical replacement for each.
2. Compare every proposal against current BP05/BP06/BP07/BP32/BP33/BP37/BP42 owner interfaces, schemas, columns, function signatures, roles and grants. Do not infer compatibility from names.
3. Produce an explicit dependency DAG (not filename ordering), resolve duplicate/replaced objects, and define owner roles, grants, transaction boundaries, rollback/recovery and migration checksums.
4. Implement the reconciled sequence as BP08-owned migrations with an idempotent BP08 migration runner/ledger integration.
5. Replace or supersede the stale integrated disposable workflow so it applies current owner migrations and executes the BP08 acceptance suite against a disposable PostgreSQL service.
6. Run the complete disposable suite and record exact pass/skip/fail results. Only after that can production preflight be considered; production writes still require explicit user authorization.

## Important staffing boundary

The opening staffing allocation remains 500 people: 370 proposed unit-post allocations, 20 reserves, and 110 progression-pool members. This audit does not convert those proposed allocations into live appointments. The source allocation continues to declare `production_import_authorized: false`. No player career or personnel linkage is created by this work.
