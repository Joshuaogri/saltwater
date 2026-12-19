## Old Neon branch rehearsal evidence

On 2026-12-19, an existing non-production Neon branch was reused instead of creating a new branch (the project was already at its ten-branch limit):

- Branch: `saltwater-game-runtime-pre-production`
- Branch ID: `br-rapid-hill-bdj4gfpz`
- Parent: `saltwater-game-runtime` at the 2026-12-13 snapshot
- Existing BP02 geography: 420 addresses and 420 parcels
- Legacy source snapshot: 3 people, 3 simulation profiles, 3 simulation-history events, 5 lifecycle events, 3 profile events, 56 movement events, 0 current residences, 0 residence-history events, and population counter 3.
- Migration ledger before rehearsal: versions 1, 2, 40, 41, 42, 43, 44 and 102.

The branch was upgraded using migrations 0117–0130. The older snapshot lacked the BP06 intake-link function required by migration 0128; migration 0107 was applied on this isolated branch to supply that existing prerequisite, after confirming the relevant column/index were absent. Migration 0128 then passed. Migrations 0129 and 0130 passed.

The bidirectional, field-level parity audit in `scripts/verify_bp03_live_transfer_parity.sql` then passed in a read-only transaction. It checked both directions with `EXCEPT ALL`, required live source relations, matched all mapped fields and verified source/destination counts and population counters.

Migration 0131 was then executed on this non-production branch only, with its explicit retirement setting enabled for that transaction. It passed its preflight and postflight and retired `sw_people`. Postflight confirmed:
- `sw_people` absent and `sw_bp03` present
- 3 canonical people, 0 canonical residences, 5 lifecycle events, 3 profile events, 56 movements
- population counter 3 and hard population ceiling 10,000
- all 420 BP02 addresses and 420 parcels retained
- runtime state preserved: world tick 56, calendar day 0/minute 0, bootstrap closed, player present
- 27 validated foreign keys now reference canonical `sw_bp03` identities; zero external foreign keys still reference `sw_people`
- zero external stored functions still contain `sw_people` references

The branch's temporary 0.25-CU compute endpoint was suspended immediately after verification. No production branch, production schema, production data, or production migration ledger was changed.

**Scope limitation:** this is migration and field-mapping rehearsal evidence for the three-person snapshot, not a full 9,003-person production parity proof. Production's separately verified source baseline remains 9,003 people and 9,000 current residences. A full production-sized rehearsal and the complete migration-baseline reconciliation remain required before cutover.

## Transfer-parity audit source mapping review

The read-only parity audit has now been checked field-by-field against migration 0119 and the canonical DDL in 0118, 0129 and 0130. Its transfer projections match the migration's source-to-target column lists for person, lifecycle, qualification, residences, residence events, simulation profiles/events, movement, and the optional household, routine, knowledge, relevance and attribute-claim relations. The history projections match the exact source and destination columns defined by 0129 and 0130.

The audit now fails closed if any of the seven live-required legacy history/source relations are absent: population qualification history, simulation state, simulation history, movement events, population history, profile history, or residence history. This prevents an incomplete rehearsal database from silently skipping a required parity comparison.

This is a source review and guard improvement only. The parity SQL has not yet been executed against a complete live-upgrade rehearsal copy. A smaller validation branch lacks several of the live source relations and is not suitable for claiming full parity. Production remains unchanged and cutover remains blocked.

# BP03 production cutover runbook — 2026-12-19

## Current decision

**Clean-install importer and disposable acceptance: passed. Live production upgrade: not yet proven safe. Production cutover: blocked pending complete schema/migration baseline and explicit authorization.**

No production migration, import, schema deletion, or write was performed while preparing this runbook.

## Repository-to-ledger inventory reconciliation

The migration directory on `bp03-clean-schema-integration` contains **131 SQL migration files**, numbered continuously from `0001` through `0131`, with no missing or duplicate numeric prefixes.

The live production ledger contains only eight entries: versions `1`, `2`, `40`–`44`, and `102`. Therefore **123 repository migration identities are not represented as ordinary ledger entries**. The version-102 ledger row is the documented historical alias for `0111_player_command_authorization_lookup.sql`; it must not be confused with the distinct repository file `0102_bp38_bp20_surveillance_schema_contract.sql`.

The seven other ledgered migrations (`0001`, `0002`, `0040`–`0044`) have checksums matching their current repository sources. The historical version-102 alias checksum matches the documented `0111` source. This confirms the eight recorded identities only; it does **not** establish whether any of the 123 unledgered migrations were applied historically, represented by the pre-existing schema baseline, superseded, or intentionally omitted.

The separate rehearsal prerequisite `0107_bp06_recruit_intake_personnel_file_link.sql` was applied only to the reused non-production branch. It remains unledgered and unapplied on production unless independently proven otherwise.

## Confirmed production starting point

- Database branch: `saltwater-game-runtime`.
- Runtime: running, player present, bootstrap closed, world tick 56.
- Canonical people: 9,003 total; 9,000 usual residents and 3 active police-service people.
- Current legacy residences: 9,000, with 9,000 history rows.
- Legacy profile history: 9,003 rows.
- Legacy population lifecycle history: 18,005 rows.
- Legacy population qualification history: 9,003 rows.
- Legacy simulation profiles: 9,003; simulation history: 9,003; movement events: 56.
- Legacy BP03 cap: 10,000 still present.
- `sw_bp03` is absent; `sw_people` is present.
- The migration ledger contains only versions 1, 2, 40–44 and historical alias 102. Checksums for 1, 2 and 40–44 match current source exactly; 102 matches the documented historical alias for source 0111.

Object presence samples do not establish migration application. Versions 3–39, 45–101 and 103–131 still need a complete baseline reconciliation.

## Live source integrity results

A read-only production audit returned zero failures across 15 checks:
- Person and population-state completeness in both directions.
- Simulation profile/history, movement, profile/lifecycle/qualification history references all resolve to known people.
- Population inclusion flags agree with scope status.
- Current residences reference known people; no person has duplicate current residences.
- Lifecycle, profile, simulation-history and movement identifiers are unique.

This validates source consistency only. It is not proof that a transfer preserved destination values.

## Required preconditions — do not bypass

1. Obtain a private plain-SQL schema-only dump of the production database using `pg_dump --schema-only`. Do not include table data, secrets, or connection strings in the shared artifact.
   Use your local protected `DATABASE_URL` environment variable; do not paste or upload it. Preserve owners and ACLs (do not pass `--no-owner` or `--no-privileges`):

   ```bash
   pg_dump --schema-only --format=plain --file=saltwater-production-schema-only.sql "$DATABASE_URL"
   pg_dump --version
   python scripts/preflight_production_schema_snapshot.py saltwater-production-schema-only.sql \
     --project-id misty-breeze-20463094 \
     --branch-id br-small-frog-bdu9xqr9 \
     --database-name neondb \
     --server-version "18.7 (fc890652)" \
     --pg-dump-version "$(pg_dump --version)" \
     --schema-only-confirmed \
     --output bp03-schema-snapshot-metadata.json
   ```
   The preflight prints only metadata (including byte/MB size and SHA-256), rejects likely data statements, and does not restore or change production. Review the dump privately for secrets before sharing it.
2. Run `scripts/preflight_production_schema_snapshot.py` with the `--schema-only-confirmed` attestation and record its SHA-256 and file size.
3. Run `scripts/inspect_bp03_cutover.sql` inside a read-only transaction, then compare the complete production catalog against a clean replay and the repository migration inventory. Reconcile every table, column, type, sequence, constraint, index, function, trigger, view, policy, grant, role membership and extension.
4. Resolve all unledgered migration identities and the historical version-0102 alias. Never fabricate migration ledger rows or replay a migration solely because an object exists.
5. Take and verify a recoverable production backup and agree a maintenance window. Before the first migration, quiesce world-tick advancement through the supported runtime pause/maintenance control; preserve the existing player session and tick 56. Do not reset the runtime, remove the player, or reopen bootstrap.
6. Obtain explicit approval for the specific production migration and, separately, the destructive legacy-schema retirement. The existing rule against production Neon writes remains in force until that approval.

## Forward-only migration sequence after baseline approval

Apply only after the exact live schema has been reconciled:

1. `0117_bp03_uncapped_population.sql` (historical filename) — replace the legacy population-accounting trigger while preserving the hard 10,000-person ceiling in `sw_core.world_config` and the legacy counter.
2. `0118_bp03_clean_residence_namespace.sql` — create the canonical BP03-owned schema.
3. `0119_bp03_identity_preserving_transfer.sql` — transfer existing people, current population state, residences/history, simulation state/history, routines, movements and other optional legacy BP03 data while preserving IDs.
4. `0120`–`0128` — install native BP03 writers and shared identity adapters; validate replacement foreign keys before removing any legacy foreign keys.
5. `0129_bp03_lifecycle_history_projection.sql` — transfer all 18,005 lifecycle-history rows and install the historical state reader.
6. `0130_bp03_profile_history_projection.sql` — transfer all 9,003 profile-history rows and make new person creation write canonical profile events.
7. Before retirement, run `scripts/verify_bp03_live_transfer_parity.sql` using a read-only database role. It performs bidirectional `EXCEPT ALL` comparisons over all mapped person, lifecycle, qualification, residence, simulation-profile, simulation-history, movement, lifecycle-history and profile-history columns. It fails on missing, extra, duplicate or field-different rows and checks the verified live row counts and population counter. The audit script is `scripts/verify_bp03_live_transfer_parity.sql` (latest audit-script commit `224b92282b2b152b84e048cf3668c7dbc0c91f79`). Its mapped source columns were checked against the live production `information_schema.columns` inventory for all 12 existing source relations. It also compares optional household, knowledge and attribute-claim relations when present, and rejects unexpected canonical rows when a legacy optional relation is absent. Because production confirms that `person_routine` and `person_relevance_promotion` exist (both currently empty), the audit now requires both source relations instead of silently treating them as optional. The audit **passed in a read-only transaction on the reused pre-production branch** (3 people, 0 residences; see the rehearsal evidence at the top of this runbook). The audit now also requires complete lifecycle, qualification and simulation-state coverage; checks that the legacy `scope_status` value is exactly representable by the canonical qualification flags; and fails if either population-counter singleton is missing or duplicated. The corresponding read-only production source check returned 9,003 people, 9,003 population-state rows, 9,003 simulation-state rows, one counter row, and zero scope-projection violations. It has **not yet been executed against a complete 9,003-person/9,000-residence live-upgrade copy**, because no suitable full-size untouched branch is available and Neon currently rejects new branches at its project branch limit.
8. Confirm current residences still resolve to active BP02 addresses, tick advancement remains quiesced, runtime state/player session/world tick are preserved exactly, and population counter remains 9,003.
9. Only after separate explicit approval, apply `0131_bp03_legacy_schema_retirement.sql` with `saltwater.allow_legacy_bp03_retirement=true`. This removes six old cross-domain foreign keys and drops `sw_people` after its preflight proves all source histories have canonical copies and no external functions/views depend on the old schema.

**Do not run the 9,000-person importer against production.** Production already contains the 9,000 residents. Migration 0119 transfers them; it is not a fresh import.

## Acceptance gates

- 9,003 canonical people, preserving existing person IDs.
- 9,000 current permanent residences and their history, with exact source-reference and address integrity.
- 18,005 lifecycle-history rows and 9,003 original qualification-history rows preserved.
- 9,003 profile-history rows preserved.
- 9,003 simulation profiles and 9,003 simulation-history rows preserved.
- All 56 existing movement events preserved.
- Population counter remains 9,003; no duplicate residents.
- The hard ceiling remains exactly 10,000 in `sw_core.world_config`, and the canonical `sw_bp03.population_counter` rejects 10,001.
- Six new shared-identity foreign keys are validated before old FK removal.
- Name reservation, recruit appointment, player identity binding, checkpoint population reads and runtime movement all use canonical BP03.
- After retirement: `sw_people` absent, zero external stored-function references to `sw_people`, and all canonical readers/tests pass.
- Runtime can resume with the same player session and unchanged world tick after the approved maintenance window; no tick-zero/bootstrap operation is replayed.

## Disposable evidence

The final cap-corrected disposable workflow passed on run **50414155060** after applying migrations 0117–0131, retiring `sw_people`, and then importing the 9,000-person opening population:

- GitHub Actions run: https://github.com/Joshuaogri/saltwater/actions/runs/50414155060
- 9,000 distinct people and 9,000 current permanent residences.
- 9,000 lifecycle events, 18,000 qualification events, 9,000 profile events.
- Tick-zero historical projection included all 9,000 living residents.
- `sw_people` absent; no external stored function still referenced it.
- The 10,000 world-config ceiling and canonical population-counter check were present; a test update to 10,001 was rejected.
- Exact replay: `ALREADY_IMPORTED_EXACTLY`, zero database growth.
- Initial disposable database growth: **58.581 MB** (9.060 MB to 67.641 MB). This is a measured disposable-run result, not a guaranteed production upload size.

The production cutover remains unexecuted until the baseline artifact, complete live-upgrade rehearsal, backup, maintenance window and explicit approvals are in place.

## Read-only production catalog snapshot — 2026-12-19

A structured catalog snapshot was captured from production branch `br-small-frog-bdu9xqr9` in database `neondb` and committed as `docs/bp03/production-catalog-inventory-2026-12-19.json` (commit `12b3b9c95c2909f35ddd33be43e4cf001901ca9e`). It records the 11 non-system schemas, relation identifiers/kinds, 120 user-schema function signatures/languages, and all 64 non-internal trigger identifiers. The capture is metadata only; it contains no table rows, credentials, or connection strings.

The exact catalog counts from the same capture are 75 tables, 9 views, 19 sequences, 120 functions, 64 non-internal triggers, 1,024 constraints, and 169 indexes. These replace the earlier rough inventory figures of 1,218 constraints and 399 indexes, which were not reproducible from the catalog-count query and must not be used as authoritative totals. The snapshot is a point-in-time inventory, not a migration provenance record: matching current objects to migration files still requires replay/schema comparison and historical evidence.

The next reconciliation pass must compare this complete object inventory and the private schema-only dump against the ordered migration source, recording each migration as evidenced-applied, evidenced-not-applied, superseded/altered, baseline-origin, or unresolved. No migration ledger entries are to be fabricated.

## Production catalog definition capture

A second read-only catalog capture was committed as `docs/bp03/production-catalog-definitions-2026-12-19.json` (commit `1054e0ed9bc1076a893a8aea67a7e34c16f3206c`). It records all 696 live columns (including type, nullability and default), all 1,024 constraints (including validation state and definition), all 169 index definitions, 12 non-system roles with login/superuser/inherit/BYPASSRLS attributes, and installed extensions. The JSON is 428,275 bytes. It contains schema metadata only, no application table rows or connection secrets.

The two catalog files together now preserve object names/signatures plus column, constraint and index definitions for the observed production schema. Still outstanding are complete grant/role-membership and ownership/ACL comparison, policies and other dependency details in a schema-only dump, plus a migration-by-migration replay comparison. The catalog capture alone does not establish migration provenance and does not close the 123 unledgered migration identities.

## Complete repository migration-to-production-ledger manifest

Committed `docs/bp03/production-migration-ledger-reconciliation-2026-12-19.json` at `a5998937bf97052749fd87dd60bfdfa641bb90e5`. It enumerates all 131 SQL migration files from `db/migrations` and joins them to the read-only production migration ledger.

The manifest classifies 8 identities as ledger-recorded and checksum-verified, and 123 as `unaccounted_requires_historical_reconciliation`. The latter status deliberately does **not** mean unapplied. The ledger's version 102 is explicitly mapped to repository migration 0111 by matching checksum; repository migration 0102 remains a separate unaccounted identity. The manifest includes every migration filename and sequence number, plus the evidence category and a per-file reconciliation instruction.

This is a complete inventory of the mismatch, not a completed schema provenance analysis. No migration was applied, no ledger entry was fabricated, and production remains unchanged.

## Production privilege and dependency catalog capture

Committed `docs/bp03/production-privileges-dependencies-2026-12-19.json` at `3b97b3389ae381aab5f5b81094143f04ae5cbd36`. This read-only capture records 272 relation owner/ACL entries, 16 schema owner/ACL entries, 19 role memberships, 19 default-privilege entries, all 64 non-internal trigger definitions and their function definitions, and 106 view dependency edges. The relation and dependency queries were rerun with an expanded row limit and confirmed complete (not truncated).

At capture time, all 272 catalogued relations were owned by `neondb_owner`; 102 had explicit relation ACL values. No row-level security policies were returned by `pg_policies`. These observations are environment-specific and must be compared with the intended target-role/security model before cutover; absence of policies is not itself proof that privileges are correct.

The capture advances the catalog evidence, but does not replace a complete schema-only dump, full function/dependency graph, grant validation under the actual runtime roles, or migration-by-migration replay comparison. It does not resolve the 123 unaccounted migration identities. No production DDL, DML, grants, or migration ledger changes were made.

## Runtime-role privilege audit

A read-only privilege audit is committed as `docs/bp03/production-runtime-role-privilege-audit-2026-12-19.json` (`431b93b`). In the inspected eight application schemas, the production role grants resolve as follows:

- `saltwater_runtime_app`: SELECT on 67 relations; INSERT, UPDATE and DELETE on 66 relations each; EXECUTE on 47 of 108 functions.
- `sw_game_command`: SELECT on 6 relations; no direct INSERT/UPDATE/DELETE; EXECUTE on 67 of 108 functions.
- `sw_game_readonly`: SELECT on 53 relations; no direct INSERT/UPDATE/DELETE; EXECUTE on 43 of 108 functions.

The two non-login game roles have no elevated role attributes. The inspected membership query showed `neondb_owner` as a member of both game roles with admin option; it did not show `saltwater_runtime_app` as a member of either. The movement API contract in migration 0116 is present on the live legacy namespace: runtime can SELECT the movement ledger, cannot directly INSERT/UPDATE/DELETE it, and can EXECUTE the SECURITY DEFINER movement writer.

**Privilege review remains open:** the runtime application role has broad DML on many other relations. The capture does not prove those grants are wrong, but no reviewed role/object allowlist has yet been compared. Before cutover, classify each runtime grant as required, excessive, or obsolete and validate the final allowlist against application behavior. Do not revoke or modify production grants as part of this audit.

No production privileges or data were changed.


## 2026-12-19 follow-up: migration 0050 is not safe to replay

A fresh read-only inspection of the live runtime branch `saltwater-game-runtime`
(`br-small-frog-bdu9xqr9`) confirmed:

- `sw_ops.schema_migration` contains versions `1, 2, 40, 41, 42, 43, 44, 102`.
- It contains no ordinary ledger entries for BP03 migrations `0049` through `0055`.
- Both `sw_people.person_residence` and `sw_people.person_residence_history` already exist in the live catalog, and the residence table contains 9,000 rows.
- Repository migration `0050_bp03_person_residence.sql` explicitly raises an exception if either of those two relations already exists. Therefore replaying 0050 against the live branch is not a valid way to repair the missing ledger entry; it is expected to fail at its own preflight.
- The same production catalog contains the legacy BP03 population, simulation, routine and movement relations. Their presence is evidence of current schema state, not proof of which migration created them.
- The BP02 domain ledger is separate (`sw_geo.bp02_schema_migration`) and records versions 1 and 2; it must not be conflated with the application migration ledger.

Conclusion: the production baseline remains **unreconciled**, and migrations 0049–0055 must not be blindly replayed. The next reconciliation must compare the full definitions (columns, constraints, indexes, triggers, functions, grants and dependencies) of each existing object with its repository migration source, then classify the result as exact match, compatible drift, conflicting drift, or unknown provenance. Where an object predates the migration ledger or has no trustworthy provenance, record that uncertainty rather than manufacturing an applied-migration entry.

All queries for this follow-up were read-only. No production schema, data, migration ledger or permissions were changed.


### 0050 object-signature comparison (read-only)

The live `sw_people.person_residence` and `sw_people.person_residence_history` definitions were compared with the corresponding DDL in repository migration 0050:

- Both tables have the same ordered column names, data types, nullability and declared defaults as the migration source.
- The residence table has the expected person/address/event foreign keys, residence-kind and status checks, nonnegative effective tick, end/current consistency check, unique source reference and unique event reference.
- The expected partial unique current-residence index and address-history index are present.
- The history table has the expected event/person/address foreign keys, event-kind check, nonnegative effective tick and append-only update/delete trigger.
- The live tables contain 9,000 rows each (current residence and history).

This is a strong **definition-level match** for migration 0050, but not proof of migration provenance: catalog definitions do not establish whether the migration ran, was manually applied, or was produced by an earlier equivalent schema path. The ledger entry is still absent. Classification for 0050: **schema definition matches; migration provenance unknown; replay unsafe**.


### BP03 migration 0049–0055 object-presence reconciliation (read-only)

A fresh live-catalog check on `br-small-frog-bdu9xqr9` found:

| Migration | Expected object family | Live evidence | Classification |
|---|---|---|---|
| 0049 | Population qualification state/history and counter | `population_state`, `population_qualification_history`, `population_counter` exist | Present; definition/provenance comparison still required |
| 0050 | Current residence and residence history | Both exist; 0050 definition-level comparison above matches | Definition match; provenance unknown |
| 0051 | Household, household-member/history and BP04↔BP02 address link | All four relations absent | Expected effects absent; prerequisites must be checked before any apply |
| 0052 | Individual simulation state/history and relevance promotion | All three relations exist | Present; definition/provenance comparison still required |
| 0053 | Person routine and movement event | Both relations exist | Present; definition/provenance comparison still required |
| 0054 | Person knowledge item | Relation absent | Expected effect absent |
| 0055 | Person attribute claim | Relation absent | Expected effect absent |

The live branch therefore does **not** have a complete 0049–0055 schema footprint. This is not merely a missing ledger-row problem. In particular, 0051's household relations are absent and its migration source requires BP04 property relations (`sw_property.property_site`, `street_address`, `unit_space`, `premises`) and a geography crosswalk. Migrations 0054 and 0055 also have missing expected target relations. These migrations must not be represented as applied based on adjacent BP03 objects.

The live catalog additionally contains two similarly named partial unique indexes on current residence (`person_one_current_residence` and `person_one_current_residence_uq`). Their definitions and dependency/ownership details require reconciliation; do not drop or rename either as cleanup.

Next safe step: inspect migration prerequisites and the exact 0049/0052/0053 definitions against the catalog, then build a dependency-aware migration plan that distinguishes absent effects from equivalent existing effects. No production DDL or DML was run.


### 0049, 0052 and 0053 deeper catalog review; prerequisite findings

Further read-only inspection produced these results:

**0049 — population qualification**
- The expected `population_state`, `population_qualification_history`, `population_counter`, `population_summary`, and supporting functions/triggers exist.
- Live row counts: 9,003 people; 9,003 population states; 9,003 qualification-history rows.
- The current population-state columns and summary view express the qualification union used by 0049. The live catalog also contains the 0049-named history trigger/function family.
- The migration's full trigger/function bodies, grants and all constraint definitions have not yet been proven byte-for-byte or semantically equivalent. Classification: **strong object-family match; full definition/provenance comparison outstanding**.

**0052 — individual simulation**
- `person_simulation_state`, `person_simulation_history`, `person_relevance_promotion` and `person_simulation_summary` exist.
- State and history each contain 9,003 rows; permanent relevance promotion contains zero rows.
- Core keys and supporting indexes exist. Full function, trigger, grant and constraint comparison is still outstanding. Classification: **object-family match; full definition/provenance comparison outstanding**.

**0053 — routines and movement**
- `person_routine`, `person_movement_event`, `person_routine_current`, `person_movement_summary` and the expected recorder functions exist.
- Current row counts: routines 0; movement events 56.
- Expected source-reference, event-reference, chronology and person-time indexes are present. Full DDL/grant/function-body comparison remains outstanding. Classification: **object-family match; full definition/provenance comparison outstanding**.

**0051 — hard prerequisite blocker**
- No `sw_property` schema or BP04 property tables are present on this branch; `sw_geo.bp04_bp02_address_link` is absent.
- Migration 0051 explicitly requires `sw_property.property_site`, `street_address`, `unit_space` and `premises`, plus the BP02↔BP04 address crosswalk contract. Therefore 0051 cannot safely be applied on this branch until the correct BP04 dependency package is available and validated. Do not fabricate those property tables as part of BP03.

**0054 and 0055**
- 0054's listed base prerequisites (person, population state, simulation state, runtime state, simulation events and event types) are present, but `person_knowledge_item` is absent. Its migration is a candidate for isolated rehearsal after its complete preflight is independently validated.
- 0055 depends on `person_knowledge_item` from 0054 and is therefore blocked behind 0054.

**Correction to the earlier index note**
The two similarly named indexes are not duplicates on the same relation. `person_one_current_residence` belongs to `sw_people.person_residence`; `person_one_current_residence_uq` belongs to the separate legacy `sw_people.residence` relation and predicates on `valid_to_tick IS NULL`. No duplicate-index cleanup is indicated by this finding.

No production DDL/DML or migration-ledger edits were performed. These results are read-only catalog evidence, not proof of migration provenance.


### Detailed live-definition review and privilege drift (read-only)

A deeper catalog pass confirms the expected columns, constraints, indexes, recorder functions, summary views, event types and append-only triggers for the 0052/0053 object families are present. The 0052 backfill populations are internally consistent at 9,003 simulation-state and 9,003 history rows. The 0053 tables contain 56 movement events and zero routines. This remains a live-definition review, not migration provenance: production/runtime branch ledger still does not identify 0052 or 0053 as applied.

**New material finding — runtime role grants exceed the migration's narrow role model.**
The live ACLs show `saltwater_runtime_app` has direct INSERT/UPDATE/DELETE privileges on:
- `population_state` and `population_qualification_history`;
- `person_simulation_state`, `person_simulation_history`, `person_relevance_promotion`;
- `person_routine`.

It has SELECT-only on `person_movement_event`. It has EXECUTE on `record_person_movement`, but not on the other inspected 0049/0052/0053 recorder functions (which are executable by `sw_game_command`). In particular, direct DML grants on state tables are broader than the migrations' explicit `sw_game_command` writer / `sw_game_readonly` reader grants. Append-only triggers block some UPDATE/DELETE paths but do not make broad INSERT privileges equivalent to controlled recorder execution; `population_state` and `person_simulation_state` are mutable state tables.

This may be an intentional later runtime-role overlay, but its source and intended authority are not yet established. Treat as **privilege-governance blocker for production cutover** until the grant source, runtime application write path and least-privilege contract are reconciled. Do not revoke or alter privileges autonomously.

No production data, schema, grants or migration ledger were changed. No workflow or deployment was triggered.


### Runtime application ACL provenance trace (repository review)

A targeted source review traced the observed `saltwater_runtime_app` permissions against the repository branch `bp03-clean-schema-integration`:

- Migration 0040 creates only the NOLOGIN/NOINHERIT execution roles `sw_game_readonly` and `sw_game_command`; it does not create `saltwater_runtime_app`.
- Migration 0116 explicitly documents the intended API model for the movement ledger: the runtime application may SELECT `person_movement_event` and EXECUTE `record_person_movement`, but direct table DML is revoked. It requires `saltwater_runtime_app` to have been provisioned already; it does not provision that role or grant it broad population/simulation/routine DML.
- The API server connects using `SALTWATER_RUNTIME_DATABASE_URL`. The checked-in API server source contains no direct SQL writes to the BP03 population, simulation-state, or routine tables in the searched server module. This does not exclude writes in other modules or external runtime provisioning.
- A repository code search for the role name and the observed broad table grants returned no indexed matches. This search is limited by GitHub's code-search index/default-branch behavior; it is not proof that no external provisioning exists.

**Classification:** the source of the live broad grants remains unlocated. The repository's explicit movement API permission migration supports a narrow function-mediated writer model, which is inconsistent with direct DML grants observed on several mutable BP03 state tables. The runtime connection credential's actual Neon branch target and the role's external provisioning history also remain unverified. Keep this as a **production cutover blocker**; do not revoke grants or alter production roles without an approved, source-backed least-privilege plan.

No secrets were read or displayed. No production database writes, schema changes, grant changes, migration-ledger changes, workflows, or deployments were performed during this trace.


### Runtime connection and BP03 write-path follow-through

A focused review of the checked-in runtime entry points and BP03 writer migrations adds the following evidence:

- `api/server.py` creates its PostgreSQL connection exclusively through `psycopg.connect(os.environ["SALTWATER_RUNTIME_DATABASE_URL"])`. Its diagnostic helper exposes only hostname and database path; the credential value was not read or displayed.
- The player command path resolves the authenticated session and player context, then dispatches through `PostgresPlayerCommandRuntime` and the authorized command gateway. That gateway is not a direct BP03 table writer in the inspected path.
- The server's explicit SQL writes inspected in this pass concern OAuth/session/authentication, authorization audit, recruitment/personnel-file record storage and BP10 approval. No direct INSERT/UPDATE/DELETE against the BP03 population, simulation-state, routine or movement tables was found in `api/server.py` or the inspected player command/authentication adapters.
- The later BP03 writer migrations 0120–0124 consistently revoke public/game-role function access before granting the relevant SECURITY DEFINER writer functions to `sw_game_command`. Migration 0122 specifically grants the simulation-tier, persistent-promotion, routine and movement writers to `sw_game_command`; it does not grant direct table DML to `saltwater_runtime_app`.
- Migration 0116 independently specifies the runtime app's narrow movement permission: SELECT on the movement ledger and EXECUTE on the movement recorder, with direct movement-table DML revoked.

This strengthens the evidence that the repository's intended BP03 mutation boundary is function-mediated through `sw_game_command`, not broad direct DML by `saltwater_runtime_app`. It still does **not** identify who granted the live direct DML privileges, prove which code/runtime process actually uses the connection credential, or establish the connection credential's Neon branch target. Other runtime modules and external provisioning remain outside this focused trace.

**Disposition:** retain the live ACL mismatch as a cutover blocker. The next required proof is a read-only verification of the active runtime credential's target branch/role without exposing the secret, plus a complete deployment/provisioning inventory for the role. No ACL changes or production writes are authorized or required for that proof.

No secrets were read or displayed. No production DDL, DML, grants, migration-ledger changes, workflow runs or deployments were performed.


### 0054 isolated-rehearsal target validation

The existing branch previously selected for isolated BP03 rehearsal, `br-rapid-hill-bdj4gfpz` (`saltwater-game-runtime-pre-production`), is **not a valid rehearsal target for migration 0054**. A read-only catalog inspection found that this branch has already moved to the newer `sw_bp03` schema family (including `sw_bp03.person_knowledge` and `sw_bp03.person_attribute_claim`), while migration 0054 in this BP03 production migration series creates `sw_people.person_knowledge_item` and explicitly requires the legacy `sw_people.person`, `sw_people.population_state`, and `sw_people.person_simulation_state` relations. The branch has no `sw_people.person` relation. Its migration ledger also still reports only versions 1, 2, 40–44 and 102, so its newer schema objects cannot be attributed to this migration series from that ledger.

A read-only preflight query against the rehearsal branch failed because `sw_people.person` does not exist. No DDL was attempted and no branch was changed. Therefore 0054 remains an isolated-rehearsal candidate only in principle; there is currently no verified compatible rehearsal target. Migration 0055 remains blocked behind 0054. Do not run either migration on this branch or production. A compatible disposable PostgreSQL fixture or explicitly approved isolated branch with the exact legacy BP03 prerequisite schema is required before testing.

No production or rehearsal data, schema, grants or migration ledgers were changed in this check.


### 0049/0052/0053 live-definition and invariant follow-through

A read-only catalog pass on the populated `saltwater-game-runtime` branch (`br-small-frog-bdu9xqr9`) fetched the live PostgreSQL definitions for the 0049/0052/0053 writer and trigger functions, trigger attachments, and constraints on the corresponding population, simulation, routine and movement tables.

**Positive definition evidence:**
- 0049's live qualification-history recorder, append-only rejection function and population-cap trigger function are present. The live population scope consistency check enforces that `scope_status=1` exactly when at least one of usual-resident, physically-present or active-police-service is true.
- 0052's live simulation-state initializer, tier-change writer, persistent-promotion writer and append-only history guards are present. Tier bounds, required provenance lengths, event foreign keys, permanent promotion and history uniqueness checks are represented in live constraints.
- 0053's live routine and movement recorder functions and append-only guards are present. Routine validity/supersession constraints, movement chronology, confidence, travel-mode and provenance constraints are represented in the live catalog.
- The live trigger attachments include the expected qualification history append/cap guards, person simulation-state initializer, and immutable qualification/simulation/promotion/routine/movement history triggers.
- Current invariants reconcile: 9,003 people, 9,003 population states, 9,003 countable living union, and population counter 9,003; this consists of 9,000 usual residents and 3 active police-service people. There are 9,003 simulation states and 9,003 simulation-history rows; 56 movement events and zero routines.

**Limit of conclusion:** this is a definition-and-invariant review, not migration provenance or a full byte-for-byte semantic equivalence proof. The migration ledger still does not record 0049, 0052 or 0053 as applied on this branch. The live catalog therefore supports “expected objects and key invariants present; provenance unresolved,” not “migrations verified applied.” It does not clear the previously recorded direct-DML privilege-governance blocker or the incomplete migration-baseline reconciliation.

All checks were read-only. No production DDL, DML, grants, migration ledger, workflow, deployment or secret values were changed or accessed.


### BP03 0054/0055 acceptance evidence boundary

The repository's existing BP03 Individual Simulation Acceptance workflow does **not** exercise production migrations 0054/0055. Its workflow installs proposal SQL files `db/proposals/0038_bp03_person_knowledge_boundary.sql` and `db/proposals/0039_bp03_person_attribute_claims.sql`, then runs the corresponding acceptance fixtures. The workflow's push paths also track those proposal files and fixtures, not `db/migrations/0054_bp03_person_knowledge_boundaries.sql` or `db/migrations/0055_bp03_person_attribute_claims.sql`.

This distinction matters because production migration 0055 deliberately has a narrower `attribute_code` CHECK list (preferred name, language, nationality descriptor, birth date/place, age range, occupation, education, skill, routine preference and residency descriptor) than proposal 0039. Proposal 0039 and its acceptance fixture additionally cover protected `health_event_ref`, `care_access_ref` and BP30-authorised `civil_registration_ref` references. Those historical proposal acceptance results cannot be cited as direct acceptance of the narrower production migration 0055. The production migration's narrower catalogue may be intentional domain-boundary hardening; do not widen it merely to make the old proposal fixture pass.

**Disposition:** production 0054 and 0055 currently lack a verified, matching acceptance run in the checked-in workflow set. The older proposal acceptance evidence remains valid for the proposal implementation only. To close this gap, add production-migration-specific disposable PostgreSQL acceptance coverage using a fixture that has the exact 0049–0053 production prerequisite schema, then run it without connecting to Neon production. The previously selected Neon rehearsal branch is not suitable because it has the newer `sw_bp03` schema family rather than the required `sw_people` prerequisites.

No workflow was triggered, no Neon branch was created, and no database was changed in this review.


### Production 0054/0055 disposable acceptance harness prepared

Added a dedicated manual-only GitHub Actions workflow and a PostgreSQL acceptance fixture on `bp03-clean-schema-integration`:

- `.github/workflows/bp03-production-0054-0055-disposable.yml`
- `tests/pkg001/bp03_production_0054_0055_acceptance.sql`

The workflow builds a disposable PostgreSQL 16 schema from the existing minimal foundation/name/population proposal fixtures, creates the required execution roles using production migration 0040, then applies the **actual production** migrations 0052, 0054 and 0055. Its acceptance transaction creates only disposable test people and verifies sourced knowledge and attribute claims, replay idempotency, chronology rejection, append-only enforcement, supersession/current projection, summary reconciliation, command-function execution grants and absence of direct command-role table INSERT grants. The fixture rolls back its test people and records.

The workflow is deliberately `workflow_dispatch` only: no push or schedule trigger. It has not yet been run, so this is a prepared validation harness, **not a PASS**. It does not connect to Neon, Render or Vercel. The production migration provenance and the previously identified live runtime ACL mismatch remain separate cutover blockers.


The initial harness review caught and corrected an ordering issue before execution: the disposable 0002 foundation creates NOLOGIN roles with PostgreSQL's default INHERIT attribute, while production migration 0040 requires NOINHERIT. The workflow now hardens those disposable roles to NOINHERIT and validates them with migration 0040 **before** applying the name-registry and population proposals that grant privileges to those roles. This is test-fixture setup only; it changes no Neon role.


### First production 0054/0055 disposable run: migration apply passed; fixture invocation corrected

GitHub Actions run `50483733439` (attempt 1) successfully built the disposable prerequisite schema and applied production migrations 0052, 0054 and 0055. The acceptance step failed immediately before executing its SQL assertions because the fixture's first line contained a malformed doubled-backslash psql meta-command (`\\set`). This was a harness syntax error, not a migration application failure.

Removed the unnecessary meta-command; the workflow already invokes psql with `-v ON_ERROR_STOP=1`. The correction is commit `a69ba973e63570582008a0982bd4ddc92556e8c4`. A new path-filtered push run `50483826225` (attempt 2) was created and is queued. No Neon database was involved; the failed disposable job's PostgreSQL service container was stopped and removed normally. Acceptance remains unverified until attempt 2 completes.


### Production 0054/0055 disposable acceptance: PASS

GitHub Actions run `50483826225` completed successfully. Its job log confirms the canonical disposable prerequisite schema built; production migrations 0052, 0054 and 0055 all applied; the complete 0054/0055 acceptance SQL completed its assertion block and rolled back its fixtures; and the disposable database footprint was 9,960,471 bytes (about 9.50 MiB / 9.50 MB decimal conversion: 9.96 MB). The workflow then stopped and removed its PostgreSQL service container.

This proves those migrations and the tested writer/replay/chronology/immutability/grant behaviors on the canonical disposable prerequisite schema. It does not prove live production migration provenance, complete schema reconciliation, or runtime least-privilege readiness. No Neon writes occurred.
