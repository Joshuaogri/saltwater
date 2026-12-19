# BP03 canonical person cutover dependency manifest

Date: 2026-12-19
Branch: `bp03-clean-schema-integration`

## Purpose

Record repository-visible dependencies on the legacy `sw_people` namespace before any production BP03 cutover. The canonical BP03 namespace is `sw_bp03`. This document is an evidence-backed working manifest, not a declaration that the migration is complete.

## Safety boundary

- Production Neon remains unchanged. The latest read-only check confirms `sw_bp03` is absent and `sw_people.person` is still present on the live runtime branch.
- Do not drop, rename, truncate, or revoke legacy `sw_people` objects during this work.
- Do not run the identity-preserving transfer against production without explicit cutover authorization.
- The 9,000-person canonical importer and exact replay passed only on disposable PostgreSQL.
- Historical migration files are immutable history; new forward migrations or compatibility views/functions must be used rather than rewriting applied history.

## Confirmed runtime and application dependencies

| File | Legacy object references observed | Cutover implication |
|---|---|---|
| `runtime/sw_db_001_resident_residence_materializer.py` | `sw_people.person`, `person_residence`, `population_state`, `set_person_residence` | Disposable SW-DB-001 fixture materializer; retains the legacy fixture schema for its isolated acceptance path. Not an active game-runtime consumer and not part of production cutover. |
| `runtime/postgres_npc_action_population.py` | Previously `sw_people.person`, `population_state` | **Ported** to `sw_bp03.person`, `person_lifecycle`, and `person_qualification`; unit assertions updated; focused GitHub Actions run passed. |
| `runtime/bp33_civilian_candidate_profiles.py` | Previously legacy BP03 attribute-claim view and population state | **Ported** to `sw_bp03.person_attribute_claim_current` and `sw_bp03.person_lifecycle`; unit assertions updated; focused GitHub Actions run passed. |
| `runtime/bp33_civilian_employment_postgres.py` | Previously `sw_people.person` | **Ported** resolver lookup to `sw_bp03.person`; unit assertion updated; focused GitHub Actions run passed. |
| `runtime/bp33_civilian_roster_postgres.py` | Previously `sw_people.person` | **Ported** roster identity join to `sw_bp03.person`; unit tests passed in canonical-reader workflow run `50413137307`. |

## Confirmed migration and database dependencies

| File | Legacy object references observed | Classification |
|---|---|---|
| `db/migrations/0050_bp03_person_residence.sql` | Legacy person, population state/counter, residence tables and writer | Historical legacy migration. Preserve as history; do not rerun on a clean BP03 installation. |
| `db/migrations/0051_bp03_household_membership.sql` | Legacy person, population state, residence and household tables/writers | Historical legacy migration. Preserve as history. |
| `db/migrations/0073_bp03_historical_population_state_reader.sql` | `sw_people.population_history` and `population_state_at_tick` | Historical reader. A canonical replacement is required if this API remains in use. |
| `db/migrations/0108_bp06_existing_person_recruit_appointment.sql` | Legacy person and population state | Cross-blueprint recruitment appointment must resolve canonical BP03 identity and service qualification. |
| `db/migrations/0116_bp03_runtime_movement_api_permissions.sql` | Legacy movement event and writer permissions | Historical permission migration; confirm current runtime role grants on canonical movement objects. |
| `db/migrations/0119_bp03_identity_preserving_transfer.sql` | Reads legacy people, population, residence, household, simulation and evidence tables | One-time transfer migration; only for an explicitly approved controlled cutover. |
| `db/migrations/0125_bp03_shared_name_registry_adapter.sql` | Checks canonical BP03 first, then legacy BP03 fallback | Transitional compatibility adapter; fallback cannot remain after legacy identity is retired. |

## Focused reader test evidence

The focused workflow `.github/workflows/bp03-canonical-reader-unit.yml` completed successfully twice: run **50407285547** on the workflow-add commit, and run **50407386552** on commit `152181eacdf195314b09b761a59a1586b14d7df4` after strengthening the delayed-event `resolve()` assertions. All four test modules passed in both runs:

- `tests.test_postgres_npc_action_population`
- `tests.test_bp33_civilian_employment_postgres`
- `tests.test_bp33_civilian_roster_postgres`
- `tests.test_bp33_civilian_candidate_profiles`

This proves the Python adapter contracts and query expectations, not a live database integration against production.

## Canonical migration chain already present

- `0118_bp03_clean_residence_namespace.sql`: creates BP03-owned canonical tables/views and a clean-install namespace.
- `0119_bp03_identity_preserving_transfer.sql`: transfers legacy identities and associated BP03 data, with count and row comparisons.
- `0120`–`0126`: native qualification/residence, household, simulation/routine/movement, knowledge/attribute, lifecycle, name-registry and death-replay writers.

These migrations passed selected isolated validation. That does not prove every cross-blueprint caller or every production catalog dependency has been migrated.

## Production catalog evidence — read-only audit, 2026-12-19

The live production branch `saltwater-game-runtime` was queried with SELECT-only catalog SQL. The result is a direct inbound-FK inventory, not an inferred source-code search:

- `sw_people.person` has **18 inbound foreign keys**:
  - `sw_auth.principal` and `sw_auth.session`
  - `sw_core.event_person_ref`
  - 12 legacy `sw_people` tables (movement, relevance, residence/history, routines, simulation/history, population/history/qualification, profile history)
  - `sw_player.identity_binding`
  - `sw_police.personnel` (both personnel person and supervisor person)
- `sw_people.person_routine` has **1 inbound self-reference** from `sw_people.person_routine` (`supersedes_routine_id`).
- These 19 FK dependencies are still present in production. They must be migrated or deliberately retained through a compatibility strategy before the legacy person/routine objects can be retired.
- The production catalog was not changed by this audit.

## Hard population ceiling preservation

Saltwater's hard population ceiling is **10,000**, not unlimited. The live production database confirms `sw_core.world_config.living_population_limit=10000`, with a CHECK constraint fixing that value, and the legacy population counter also has a 0–10,000 CHECK plus `population_cap_guard`.

The earlier draft of migration 0117 would have removed this ceiling. It has been corrected on this branch (the historical filename `0117_bp03_uncapped_population.sql` is retained for version continuity): it now replaces the legacy counter-accounting trigger while preserving the 10,000 limit and rejecting any adjusted counter above it. Migration 0118 now gives the canonical `sw_bp03.population_counter` a `BETWEEN 0 AND 10000` check. Migration 0131 refuses retirement unless both the world-config cap and canonical counter check are present. The disposable acceptance workflow attempts to set the counter to 10,001 and requires PostgreSQL to reject it.

The final disposable run **50414155060** passed the corrected 0117/0118/0131 chain and explicitly verified that 10,001 is rejected. The previous 50412355344 result is superseded for hard-cap acceptance.

## Production migration-ledger reconciliation — read-only evidence, 2026-12-19

The live production ledger contains only eight rows: versions `1, 2, 40, 41, 42, 43, 44, 102`.

The stored SHA-256 checksums were independently recomputed from the current repository SQL source. Exact matches were confirmed for versions **1, 2, 40, 41, 42, 43 and 44**. Version **102** matches the repository's documented historical alias checksum for `0111_player_command_authorization_lookup.sql`; it must not be replayed as a new version-0111 migration.

Only version 2 has a stored global schema fingerprint. Versions 1, 40–44 and 102 have NULL fingerprints. There are no ledger rows for versions 3–39, 45–101, or 103–131. The 0118–0131 BP03 migrations remain unledgered and have not been applied to production.

Additional catalog checks found **zero** external triggers calling a function owned by `sw_people`, zero external RLS policies, zero external column defaults, zero external non-FK constraints, zero external index expressions, zero external table columns using `sw_people` composite types, and zero external routine signatures using `sw_people` types. The only external catalog dependencies observed are the six person foreign keys listed above. The expanded SELECT-only audit is in `scripts/inspect_bp03_cutover.sql`.

A read-only sample of critical objects found:
- Present: 0045 schedule; 0046 event-work tables; 0048 name-registry tables; 0049 qualification history and writers; 0050 residence table/writer; 0052 simulation state; 0053 routine/movement tables; 0056 BP02 identity map.
- Missing: 0047 checkpoint-manifest/recovery tables; 0051 BP04/BP02 address link and household tables; 0054 knowledge-item table; 0055 attribute-claim table.

These object observations do **not** prove which unledgered migrations were applied. The full production schema-to-migration baseline remains unverified and is a hard production-cutover blocker. The forward-only sequence, maintenance gates and approval conditions are recorded in `docs/production/BP03-production-cutover-runbook-2026-12-19.md`. A reproducible SELECT-only inspection script, `scripts/inspect_bp03_cutover.sql`, now captures the legacy tables, history, inbound foreign keys, external function references, views, triggers, RLS policies, grants and population-cap controls. `scripts/audit_migration_baseline.py` now also reports canonical BP03 object presence and counts. A private, attested `pg_dump --schema-only` snapshot and complete catalog comparison are still required before any production migration history can be adopted or advanced.

## Complete legacy BP03 table inventory — production read-only snapshot

The live `sw_people` schema has 14 base tables and four views. Exact base-table row counts:

| Legacy table | Rows | Canonical destination / treatment |
|---|---:|---|
| `person` | 9,003 | `sw_bp03.person` (0119) |
| `population_state` | 9,003 | `person_lifecycle` + `person_qualification` (0119) |
| `population_counter` | 1 | Rebuilt from canonical qualifications (0119) |
| `population_history` | 18,005 | `person_lifecycle_event` (0129) |
| `population_qualification_history` | 9,003 | `population_qualification_event` (0119) |
| `person_residence` | 9,000 | `person_residence` (0119) |
| `person_residence_history` | 9,000 | `residence_event` (0119) |
| `person_simulation_state` | 9,003 | `person_simulation_profile` (0119) |
| `person_simulation_history` | 9,003 | `person_simulation_event` (0119) |
| `person_movement_event` | 56 | `person_movement` (0119) |
| `person_routine` | 0 | `person_routine` (0119) |
| `person_relevance_promotion` | 0 | `person_relevance_promotion` (0119) |
| `profile_history` | 9,003 | `person_profile_event` (0130) |
| `residence` | 0 | Empty legacy table; no data to transfer |

Production does not currently contain legacy `person_knowledge_item` or `person_attribute_claim` tables, so there is no hidden row set in those names to transfer. The four legacy views are replaced by the four BP03-owned views created in 0118.

## Final fresh-install proof after legacy schema removal

The final cap-corrected disposable PostgreSQL workflow passed on run **50414155060** after applying migrations 0117–0131, retiring `sw_people`, and then importing the approved BP02 geography and BP03 residents.

Verified in the same fresh database:

- BP02: all **9,000** BP04 address/parcel crosswalks validated and imported.
- BP03: **9,000** distinct people, **9,000** current permanent residences, population counter **9,000**.
- History: **9,000** lifecycle events, **18,000** qualification events, **9,000** profile events; the tick-zero historical projection returned **9,000** included living residents.
- The legacy `sw_people` schema was absent, and no external stored function still referenced it.
- The 10,000 world-config ceiling and canonical population-counter check were present; the attempt to set the counter to 10,001 was rejected.
- Exact import replay returned `ALREADY_IMPORTED_EXACTLY`; persistent database growth on replay was **0.000 MB**.
- Initial import increased the disposable database from **9.060 MB** to **67.641 MB**, a measured growth of **58.581 MB**.

This is the strongest current BP03 import-and-retirement proof, including the 10,000 hard-cap test. The measured 58.581 MB is a disposable-run observation, not a guaranteed production upload size. Production remains unchanged.

## Migration 0131 guarded legacy schema retirement

Migration `0131_bp03_legacy_schema_retirement.sql` now provides the final legacy-schema retirement path. It is deliberately destructive and refuses to run unless the caller explicitly sets `saltwater.allow_legacy_bp03_retirement=true`. Before dropping the schema it:

- Requires all six new shared-identity foreign keys to be validated.
- Requires exactly six external foreign keys to remain on the legacy schema.
- Requires every source lifecycle, profile and qualification-history row to exist identically in canonical BP03.
- Checks canonical people and optional residence, simulation, movement, routine, relevance, knowledge, attribute and household transfers are not behind the legacy source.
- Rejects any remaining external stored function or view dependency on `sw_people`.
- Replaces the two name-registry compatibility functions with canonical-only BP03 versions and removes the legacy schema from the `sw_names.sync_person_name` trigger function search path (the trigger itself disappears with the legacy person table).
- Conditionally adapts BP39 `sw_runtime.capture_checkpoint_manifest` and `validate_checkpoint_manifest` to read `sw_bp03.population_counter`, when those optional functions are installed.
- Drops the six old cross-domain foreign keys, then drops `sw_people` with CASCADE.

**Full isolated cutover test passed** on Neon branch `bp03-live-residence-preservation-validation` using a fresh `sw_bp03_validation_0131` schema. The complete 0118–0130 chain transferred the live snapshot, and 0131 removed the legacy schema:

- 9,003 canonical people.
- 18,005 lifecycle events.
- 9,003 profile events.
- 9,000 current residences and 9,000 residence events.
- Six validated shared-identity foreign keys.
- Zero external stored-function references to `sw_people`.
- `to_regnamespace('sw_people')` returned false after retirement.

The destructive retirement migration has **not** been run on production. It is included in the disposable importer workflow with the explicit test-only GUC, a post-retirement 9,000-person import acceptance check and the canonical 10,000 hard-cap assertion.

## Final canonical-reader and migration-source regression — 2026-12-19

GitHub Actions run **50413137307** completed successfully on the working branch. It passed:
- Full migration source inventory validation (all 131 migration files represented exactly once).
- Python compilation of the production baseline audit tooling.
- Canonical BP03 NPC population, BP33 employment, BP33 roster and candidate-profile reader tests.
- Repository-wide static runtime boundary guard (only the isolated SW-DB-001 legacy fixture materializer remains allowlisted).
- MCP worker TypeScript type-check and regression tests.
- Ten affected BP02/BP04/BP05/BP11/BP18/BP36/BP41/NPC dispatch/staffing/runtime-kernel test modules.

Run: https://github.com/Joshuaogri/saltwater/actions/runs/50414505521 (latest complete regression run; includes the corrected hard-cap audit fields and expanded read-only catalog SQL guard). Earlier run 50413137307 also passed.

This closes the previously unverified roster-reader test item. It does not close the production migration-baseline blocker.

## Migration 0130 profile-history preservation

The production inventory found two additional legacy tables not handled by migration 0119: `sw_people.profile_history` and `sw_people.residence`. The first contains **9,003** initial profile snapshots (one per canonical person); all 9,003 snapshots match the current legacy person name/source fields. The second contains **zero rows**.

Migration `0130_bp03_profile_history_projection.sql` adds append-only `sw_bp03.person_profile_event`, copies all profile-history rows with their original event IDs, values, effective ticks and timestamps, and updates `sw_bp03.create_person` to write a canonical initial profile event for newly created people.

Isolated Neon shadow validation passed: **9,003** source profile events copied to **9,003** canonical events, with **zero row-level mismatches**. The empty legacy `sw_people.residence` table has no data to transfer and remains part of the legacy retirement checklist.

## Active runtime legacy-schema guard

A repository-wide static regression test now scans Python runtime modules, API modules and MCP worker TypeScript for `sw_people.` references. The only allowlisted source is `runtime/sw_db_001_resident_residence_materializer.py`, which is the isolated legacy-schema SW-DB-001 acceptance fixture.

After porting the staffing, mailbox, social-context, Python and TypeScript movement, BP04 lookup, Chief selection, NPC dispatch, police-cohort, road-travel, suspect/offender and dispatch-assignment callers, the guard passed in GitHub Actions run **50410205417**. The expanded canonical-reader run **50410990183** passed the four canonical Python reader suites, repository-wide legacy-reference guard, MCP worker TypeScript type-check and regression tests, plus ten affected BP02/BP04/BP05/BP11/BP18/BP36/BP41/NPC-dispatch/staffing/runtime-kernel test modules. A further run **50412965644** passed the same suites and the migration-inventory validator, confirming all 131 migration files are represented exactly once in `docs/production/migration-reconciliation-inventory-2026-12-19.json`; the 2026-12-17 inventory remains preserved as its original historical snapshot. Run **50413137307** also passed after adding Python compilation checks for the production baseline audit tooling. After the hard-cap correction, run **50414214358** passed the 131-file inventory validation, audit-script compilation, SELECT-only inspection guard, canonical-reader tests, runtime-boundary guard, MCP worker type-check/regressions and all ten affected BP02/BP04/BP05/BP11/BP18/BP36/BP41/NPC-dispatch/staffing/runtime-kernel suites.

## Migration 0129 historical lifecycle projection

The repository-wide guard exposed a deeper BP03 gap: the clean schema had current lifecycle state and qualification history, but no canonical lifecycle-history table or tick-specific historical reader. BP05 Chief selection still depended on legacy `sw_people.population_state_at_tick`.

Migration `0129_bp03_lifecycle_history_projection.sql` now:

- Creates append-only `sw_bp03.person_lifecycle_event`.
- Transfers the full legacy `sw_people.population_history` into the canonical lifecycle event table after identity transfer.
- Replaces person creation and death writers so new lifecycle and qualification events are recorded in canonical BP03.
- Adds `sw_bp03.person_population_state_at_tick`, reconstructing historical life status and exact legacy scope status from lifecycle and qualification event streams. The lifecycle event stores the original old/new scope values so legacy scope status 2 is not collapsed into 0.
- Preserves fail-closed behavior when either historical stream is missing.

Isolated Neon shadow validation against the live tick-56 snapshot passed:

- **18,005** lifecycle events copied from **18,005** legacy history rows.
- **9,003** qualification events copied from **9,003** legacy qualification-history rows.
- **9,003** canonical people returned historical state.
- The legacy scope distribution was 9,000 rows at status 0, 9,003 at status 1, and 2 at status 2. Compared every person at tick 56 against the legacy population-history projection: **zero exact mismatches** in life status, scope status, or effective tick.

`runtime/chief_selection_store.py` now calls the canonical historical projection. The 0129 migration is integrated into the disposable canonical importer workflow; the full 9,000-person rerun will verify its fresh-import history counts and tick-zero projection.

## TypeScript player movement integration

The MCP player runtime also had a live BP03 movement writer call outside the Python readers. `mcp-worker/src/runtime-kernel.ts` now writes through `sw_bp03.record_person_movement` and verifies against `sw_bp03.person_movement`, including the returned simulation-event ID used to update runtime state.

A regression test `mcp-worker/tests/runtime-kernel-bp03.test.mjs` asserts that the runtime uses the canonical writer/table and contains no `sw_people.` reference. The combined Python/TypeScript reader workflow passed on run **50409426941**, including TypeScript type-check and MCP worker regression tests.

## Migration 0128 and BP06 shared-function validation

Migration `0128_bp03_shared_identity_writer_adapters.sql` now replaces the shared identity paths that were still coupled to legacy BP03:

- Name reservation now locks/checks `sw_bp03.person` first, retaining a legacy fallback while the old schema is still live.
- Player identity binding now joins canonical BP03 person, lifecycle and qualification records instead of legacy `sw_people.person/population_state`.
- BP06 application-to-intake linking now checks the canonical BP03 person identity.
- Recruit appointment now uses the final 0110 Academy Commandant gate, latest append-only Personnel File version, age 0–35 check, BP42 Director audit condition, and canonical BP03 living/inclusion checks. It reuses the applicant's person ID and sets `active_police_service=true` through the BP03 qualification writer while preserving usual-resident and physically-present flags.

The adapter migration was applied successfully to an isolated shadow BP03 schema after installing the full 0118 schema and 0120 population writer there. Catalog checks confirmed:

- No `sw_people` references remain in the player binder, BP06 application linker, or final recruit appointment function.
- The recruit appointment function retains the Academy decision gate and Personnel File link, and calls the BP03 qualification writer.
- The name-reservation function retains only the deliberate legacy compatibility fallback.

This validates function creation and dependency wiring against the shadow schema. End-to-end execution of the full recruitment transaction still requires a purpose-built disposable Personnel File/Academy fixture.

## Production function-body evidence — read-only audit, 2026-12-19

A catalog scan of user-defined functions/procedures whose stored definitions contain `sw_people.` found **27 functions**:

- Cross-domain functions: `sw_names.guard_reservation`, `sw_names.reserve_name`, `sw_player.bind_accepted_identity`, and `sw_police.accept_recruit_intake`.
- Legacy BP03 functions in `sw_people`: person creation, residence/population qualification, population-cap enforcement, simulation/routine/movement writers, death, history recorders, and immutability/identity guards.
- The recruit appointment function in particular still validates applicants against `sw_people.person` and `sw_people.population_state`; a forward migration must replace that body with BP03 lifecycle/qualification checks before the old tables can be retired.
- This is a stored-definition text scan. It does not prove the absence of dynamic SQL assembled at runtime, application SQL, external clients, or dependencies not tracked by PostgreSQL catalogs.

## Production versus branch function divergence

A direct read of live production function definitions found material divergence from the branch's forward migration set:

- Production `sw_police.accept_recruit_intake` is still the older implementation: it creates a new `sw_people.person`, inserts `sw_people.population_state`, and checks the old 10,000-person cap. The branch's migration 0108 instead requires an existing Personnel File person and reuses that identity. The live production ledger contains only versions `1, 2, 40, 41, 42, 43, 44, 102`; it does not show version 0108 (or the BP03 clean-schema chain 0118–0126).
- Production `sw_player.bind_accepted_identity` still joins `sw_people.person` and `sw_people.population_state` to verify an accepted living recruit.
- Production `sw_names.guard_reservation` and `sw_names.reserve_name` still validate PERSON identities exclusively against `sw_people.person`. The branch's migration 0125 adapter is not reflected in the live function definitions.
- Therefore the current production functions are not aligned with the branch's intended clean BP03 architecture. Do not apply isolated replacement functions before the full migration ledger, shared foreign keys, and cross-domain transaction paths are reconciled.

## Production views, triggers, and row-security evidence — read-only audit, 2026-12-19

- Four production views in `sw_people` have catalog-tracked dependencies on legacy BP03 relations: `person_movement_summary`, `person_routine_current`, `person_simulation_summary`, and `population_summary`.
- Seventeen non-internal triggers remain on legacy `sw_people` tables. They include identity-delete/update guards, name-registry synchronization, profile/simulation initialization, append-only history guards, and the old population-cap guard/history writers.
- The `sw_people` schema currently has **zero row-level security policies** according to `pg_policies`.
- Together with the 19 inbound foreign keys and 27 function-body references above, this confirms the old schema is still deeply integrated. No drop/rename/retirement SQL is safe at this stage.

## Production privilege evidence — read-only audit, 2026-12-19

For the 18 relations in `sw_people`, production grants show:

- `saltwater_runtime_app`: SELECT on all 18; INSERT, UPDATE, and DELETE on 17.
- `saltwater_bp03_import` and `saltwater_bp03_preflight`: SELECT only on all 18.
- `sw_game_readonly`: SELECT only on all 18.
- The database owner retains full table privileges.
- Column-level privileges show the same split: runtime app has INSERT/UPDATE on 141 columns and SELECT on 155; both BP03 import/preflight roles have SELECT on 155 only.

This is additional proof that the legacy schema is still an active runtime write surface. A retirement plan must include role-grant transfer/revocation sequencing, not just table and FK changes. No grants were changed.

## Migration 0127 validation evidence — isolated Neon copy

Migration `0127_bp03_shared_identity_foreign_keys.sql` adds six validated canonical-person FKs while deliberately retaining all six legacy FKs:

- `sw_auth.principal.person_id`
- `sw_auth.session.active_person_id`
- `sw_core.event_person_ref.person_id`
- `sw_player.identity_binding.person_id`
- `sw_police.personnel.person_id`
- `sw_police.personnel.supervisor_person_id`

The first attempt against the existing test schema correctly failed closed: that schema had only three test canonical people while authentication/player/personnel rows referenced legacy IDs 1–3 and 60 sessions referenced person 3. No data was changed by that failed transaction.

Because the Neon project has reached its branch limit, a new branch could not be created. The migration was then exercised transactionally on the existing isolated live-preservation validation branch using a separate shadow canonical-person table populated with all **9,003** legacy person IDs. Results:

- 3 principals, 60 active-person sessions, 1 identity binding and 3 personnel links were checked.
- All six new foreign keys were installed and marked validated.
- All six legacy foreign keys remained in place.
- The test used a shadow target schema, not the production `sw_bp03` namespace; this proves the FK migration logic and data coverage against the live snapshot, but does not replace a final exact-schema upgrade rehearsal after 0118/0119.
- Production remained untouched.

## Foreign-key and shared-identity risk

The canonical person table has a new BP03-owned identity key. The live catalog confirms 18 inbound foreign keys to `sw_people.person` and one self-reference to `sw_people.person_routine`. Existing domains also store person IDs without declared foreign keys. Replacing the person table therefore requires a dependency-ordered FK migration and validation that every shared person ID is preserved exactly. A simple schema rename or table drop is unsafe.

## Required remaining audit before cutover

1. Continue the repository-wide search of tracked source files, SQL migration/proposal, view, function, trigger, and tests for `sw_people` references; classify each as historical, active runtime, compatibility, or unrelated. The four active Python readers above have been ported; the SW-DB-001 materializer is a disposable legacy-schema fixture.
2. Enumerate all inbound foreign keys to `sw_people.person` and BP03-owned legacy tables in a disposable clone of the current production catalog.
3. Complete the remaining dynamic-SQL and application-query audit. Production read-only checks have identified four dependent views, 17 non-internal triggers, zero `sw_people` RLS policies, 27 function bodies containing `sw_people.`, and active runtime DML grants on 17 legacy tables.
4. Identify and port any remaining active BP06 recruitment appointment consumer to canonical BP03 identity and qualification, preserving existing authorization. The 0108 migration remains immutable historical SQL.
5. Add integration tests using actual BP04 dwelling/property tables (not mock-only tables) and validate NPC population, civilian employment, roster, recruitment, materialization and history readers against canonical BP03.
6. Build a forward-only compatibility/retirement migration with an explicit dependency-ordered object manifest and rollback/restore plan.
7. Reconcile the full production migration ledger and full live catalog fingerprint before considering any production migration. Preserve historical ledger version 102; do not stamp a synthetic contiguous prefix.
8. Obtain explicit production cutover authorization only after reporting the exact import/change size in MB and the expected object/data changes.

## Current conclusion

The disposable 9,000-person import and exact replay are proven. The repository still contains active legacy BP03 callers, and the complete production catalog/migration baseline remains unverified. BP03 is therefore **not yet ready for production cutover**.
