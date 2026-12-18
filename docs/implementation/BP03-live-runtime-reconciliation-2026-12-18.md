# BP03 live-runtime reconciliation — 2026-12-18

## Scope and safety

This report records a read-only inspection of the active Saltwater game-runtime branch and an isolated migration test derived from that branch.

- Neon project: `misty-breeze-20463094`
- Active game-runtime branch: `saltwater-game-runtime` (`br-small-frog-bdu9xqr9`)
- Database: `neondb`
- Isolated validation branch: `bp03-live-residence-preservation-validation-20261218` (`br-icy-resonance-bdy3nyxl`)

No production migration, schema change, ledger update, import, or data write was performed. The 9,000-person production dataset was not imported again. The isolated branch is a child of the active game-runtime branch and was used to test migration 0118 and residence preservation.

## Actual live BP03 data

The active game-runtime branch is running at world tick 56 with a player present and bootstrap closed.

| Measure | Live value |
|---|---:|
| Canonical people | 9,003 |
| Usual residents | 9,000 |
| Active police-service people | 3 |
| Population counter | 9,003 |
| Current permanent residence records | 9,000 |
| Residence-history records | 9,000 |
| Active BP02 addresses | 420 |
| Active BP02 parcels | 420 |

All 9,000 usual residents have a current permanent residence. All current residence address references resolve to active BP02 addresses. The 9,000 resident person source references are distinct and use the opening civilian seed prefix. The 9,000 residence source references are distinct and use the BP03 opening dwelling-allocation prefix.

The 9,000 resident people were created at world tick 56. Their current permanent residences were effective at tick 56. The other three people predate that cohort and are active police-service people.

**Production data is already materialised. Do not run the 9,000-person importer again.** The earlier disposable PostgreSQL proof remains useful evidence for a clean import and exact replay, but it is not permission or a reason to repeat the import against live production.

## Live schema and migration blockers

The active game-runtime branch still uses the legacy `sw_people.person_residence` and `sw_people.person_residence_history` relations. Each contains 9,000 records. The clean `sw_bp03` schema is not yet installed in production.

The main `sw_ops.schema_migration` ledger contains exactly versions 1, 2, 40, 41, 42, 43, 44 and historical version 102. Version 102 is the known historical player-command-authorisation migration identity, not the current migration 0102. The rest of the migration chain is not a verified contiguous prefix. The latest recorded schema fingerprint is not a valid fingerprint of the complete current live catalogue.

Migration 0117 is not installed in production. The obsolete 10,000 population ceiling remains in:
- `sw_core.world_config.living_population_limit`;
- `sw_people.population_counter.living_included` check constraint; and
- `sw_people.population_state` trigger `population_cap_guard`, which invokes `sw_people.enforce_population_cap()`.

The current population of 9,003 is below that old ceiling, but the migration baseline and cap model must be reconciled before declaring the production schema ready. Do not fabricate ledger rows or replay the full migration chain against the running tick-56 world.

## Isolated clean-namespace preservation test

The updated migration `0118_bp03_clean_residence_namespace.sql` was applied to the isolated child branch. It creates the BP03-owned residence tables and copies existing legacy residence records and their full history without deleting or changing the legacy source rows.

Verified on the isolated child branch:

- 9,000 legacy residence rows and 9,000 clean-namespace residence rows.
- 9,000 legacy residence-history rows and 9,000 clean-namespace history rows.
- Exact row-by-row comparison: zero residence mismatches and zero history mismatches.
- Original residence IDs, event IDs, source references, effective ticks, timestamps and provenance retained.
- Identity sequence advanced to the existing maximum residence ID (9,000).
- Existing source-reference replay returned the original residence ID.
- A conflicting replay using the same source reference but a different residence kind was rejected.
- Runtime remained running, player-present, bootstrap-closed at tick 56.
- Population counter remained 9,003.

The migration is also being rechecked by the disposable GitHub Actions importer workflow against a fresh database where the legacy residence tables are absent. In that case the migration must create an empty clean namespace without requiring legacy tables.

Migration 0117 was also applied on the same isolated branch before 0118, matching repository order. It removed the old population ceiling and installed the replacement counter-maintenance trigger while preserving all 9,003 people, the 9,003 population counter, all 9,000 clean current residences, and the running player-present runtime at tick 56. The resulting `living_population_limit` is NULL, and the old cap trigger/function are absent. This is isolated validation only; production remains unchanged.

## BP03 decision

The resident data target is already present in live production: 9,000 residents and 9,000 current permanent residences. The remaining work is schema ownership and migration governance, not another population import.

BP03 is **not declared production-ready** yet. Remaining blockers:

1. Complete the production migration baseline reconciliation using exact object, definition, constraint, trigger, index, grant and provenance evidence.
2. Resolve the historical migration-version-102 identity collision without rewriting its recorded history.
3. Plan and validate migration 0117's population-cap removal as a forward-only change compatible with the live tick-56 runtime and existing 9,003 people.
4. Apply the clean BP03 residence namespace and its data-preservation migration only after the reviewed migration path is approved.
5. Recheck production read-only counts and runtime state after any separately authorised production operation.

No production migration or data operation is authorised by this report. The source candidate's production-authorisation flags remain unchanged.
