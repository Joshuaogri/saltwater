# BP03 production catalogue snapshot — 2026-12-18

## Scope

Read-only catalogue inspection of Saltwater's active production game-runtime branch:

- Neon project: `misty-breeze-20463094`
- Branch: `saltwater-game-runtime` (`br-small-frog-bdu9xqr9`)
- Database: `neondb`
- Runtime: state 2, player present, bootstrap closed, world tick 56

No production SQL write, migration, import, grant change, or ledger change was performed. This document is evidence only and does not authorise a production change.

## Current live object inventory

The live PostgreSQL catalogue reported:

| Object class | Count |
|---|---:|
| User-defined functions | 120 |
| Indexes | 399 |
| Constraints | 1,218 |
| Non-internal triggers | 64 |
| Role table grants | 1,055 |
| Column-level grants | 5,823 |

Relation/function counts by schema:

| Schema | Tables | Views | Sequences | Functions |
|---|---:|---:|---:|---:|
| sw_auth | 7 | 0 | 3 | 7 |
| sw_core | 10 | 3 | 2 | 4 |
| sw_geo | 18 | 0 | 1 | 4 |
| sw_governance | 3 | 0 | 1 | 3 |
| sw_names | 4 | 1 | 3 | 45 |
| sw_ops | 2 | 0 | 1 | 0 |
| sw_people | 14 | 4 | 4 | 23 |
| sw_player | 2 | 0 | 1 | 2 |
| sw_police | 9 | 0 | 1 | 14 |
| sw_runtime | 6 | 0 | 2 | 18 |

These are live catalogue counts, not proof that any specific migration is fully applied. The next reconciliation pass must compare the actual definitions and dependencies, not just object names.

## Migration source and ledger reconciliation

The current `main` repository tree contains the numbered main migration source sequence 0001–0117. The live `sw_ops.schema_migration` ledger still contains only eight rows: versions 1, 2, 40, 41, 42, 43, 44 and historical 102.

The ledger retains these exact historical identities:

- 1: `foundation`
- 2: `migration_integrity`
- 40–44: current migration names 0040–0044
- 102: `0102_player_command_authorization_lookup`, checksum `cfd3fad84c3a5def430736427be8db07b56084be0e857232c84f3bf188abb288`

The version-102 row is a historical alias of the old player-command-authorization SQL body now represented by current migration 0111. It is not current migration 0102. Preserve the existing ledger row and its checksum; do not overwrite it or replay 0111. Current migration 0102 is a different BP20 schema-contract migration.

Only version 2 has a non-null schema fingerprint. Versions 1, 40–44 and 102 have null fingerprints. No production fingerprint may be fabricated or copied from a disposable branch.

## BP03-relevant live object check

| BP03 dependency | Live result |
|---|---|
| Canonical person table | Present |
| Population qualification history | Present |
| Population qualification writer | Present |
| Person simulation state | Present |
| Person routine | Present |
| Person movement event | Present |
| Legacy person residence | Present |
| Legacy residence history | Present |
| Household | Absent |
| Household member | Absent |
| BP04-to-BP02 address link | Absent |
| Person knowledge item | Absent |
| Person attribute claim | Absent |
| Clean `sw_bp03.person_residence` | Absent |
| Clean `sw_bp03.person_residence_history` | Absent |

The BP03 production opening cohort itself is already present: 9,003 canonical people, population counter 9,003, 9,000 current legacy residence records, and 9,000 legacy residence-history records. All 420 BP02 addresses are active. The runtime remains live at tick 56.

The old 10,000 ceiling remains installed in `sw_core.world_config` and population accounting; the old `population_cap_guard` trigger remains. Migration 0117 is not installed. The clean BP03 namespace migration 0118 is not installed.

## Production readiness decision

The 9,000-person data target is materialised, and the separate disposable importer proof has passed exact import and replay. Production BP03 is not ready for schema migration or final acceptance because:

1. The live catalogue has not yet been reconciled definition-by-definition against the full source migration set, including all table/column definitions, constraints, indexes, triggers, function bodies/security modes, views, grants, and dependencies.
2. The main migration ledger is selective and does not form a verified contiguous prefix.
3. The historical version-102 identity collision must be preserved and resolved through a reviewed forward-only baseline strategy.
4. Migration 0117 and migration 0118 remain isolated-only changes and require a reviewed production deployment plan.
5. No production operation has been authorised.

Do not replay the whole migration chain, stamp guessed migration rows, alter the live schema, rerun the 9,000-person importer, or change grants. Continue with read-only reconciliation and isolated tests only.
