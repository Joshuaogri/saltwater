# BP03 canonical person cutover dependency manifest

Date: 2026-12-19
Branch: `bp03-clean-schema-integration`

## Purpose

Record repository-visible dependencies on the legacy `sw_people` namespace before any production BP03 cutover. The canonical BP03 namespace is `sw_bp03`. This document is an evidence-backed working manifest, not a declaration that the migration is complete.

## Safety boundary

- Production Neon remains unchanged.
- Do not drop, rename, truncate, or revoke legacy `sw_people` objects during this work.
- Do not run the identity-preserving transfer against production without explicit cutover authorization.
- The 9,000-person canonical importer and exact replay passed only on disposable PostgreSQL.
- Historical migration files are immutable history; new forward migrations or compatibility views/functions must be used rather than rewriting applied history.

## Confirmed runtime and application dependencies

| File | Legacy object references observed | Cutover implication |
|---|---|---|
| `runtime/sw_db_001_resident_residence_materializer.py` | `sw_people.person`, `person_residence`, `population_state`, `set_person_residence` | Materializer remains bound to legacy identity, residence and qualification state. Must be ported to BP03 writers and canonical tables, including its own audit/ledger foreign keys. |
| `runtime/postgres_npc_action_population.py` | `sw_people.person`, `population_state` | NPC population query and action eligibility need canonical BP03 reads. |
| `runtime/bp33_civilian_candidate_profiles.py` | `sw_people.person_attribute_claim_current`, `population_state` | Civilian profile reader needs BP03 attribute-claim view and canonical qualification/lifecycle join. |
| `runtime/bp33_civilian_employment_postgres.py` | `sw_people.person` | Employment persistence needs canonical person lookup. |
| `runtime/bp33_civilian_roster_postgres.py` | `sw_people.person` | Civilian roster reader needs canonical person lookup. |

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

## Canonical migration chain already present

- `0118_bp03_clean_residence_namespace.sql`: creates BP03-owned canonical tables/views and a clean-install namespace.
- `0119_bp03_identity_preserving_transfer.sql`: transfers legacy identities and associated BP03 data, with count and row comparisons.
- `0120`–`0126`: native qualification/residence, household, simulation/routine/movement, knowledge/attribute, lifecycle, name-registry and death-replay writers.

These migrations passed selected isolated validation. That does not prove every cross-blueprint caller or every production catalog dependency has been migrated.

## Foreign-key and shared-identity risk

The canonical person table has a new BP03-owned identity key. Existing domains may have foreign keys to `sw_people.person(person_id)` or store person IDs without declared foreign keys. Replacing the person table therefore requires a complete inbound-FK and code-reference inventory, plus validation that every shared person ID is preserved exactly. A simple schema rename or table drop is unsafe.

## Required remaining audit before cutover

1. Search every tracked source file, SQL migration/proposal, view, function, trigger, and test for `sw_people` references; classify each as historical, active runtime, compatibility, or unrelated.
2. Enumerate all inbound foreign keys to `sw_people.person` and BP03-owned legacy tables in a disposable clone of the current production catalog.
3. Enumerate views, materialized views, functions, triggers, row-level security policies, grants, and dynamic SQL that depend on legacy BP03 objects.
4. Port the five confirmed runtime consumers above and the BP06 recruitment appointment path to canonical BP03 reads/writers, preserving identity IDs and existing authorization rules.
5. Add integration tests using actual BP04 dwelling/property tables (not mock-only tables) and validate NPC population, civilian employment, roster, recruitment, materialization and history readers against canonical BP03.
6. Build a forward-only compatibility/retirement migration with an explicit dependency-ordered object manifest and rollback/restore plan.
7. Reconcile the full production migration ledger and full live catalog fingerprint before considering any production migration. Preserve historical ledger version 102; do not stamp a synthetic contiguous prefix.
8. Obtain explicit production cutover authorization only after reporting the exact import/change size in MB and the expected object/data changes.

## Current conclusion

The disposable 9,000-person import and exact replay are proven. The repository still contains active legacy BP03 callers, and the complete production catalog/migration baseline remains unverified. BP03 is therefore **not yet ready for production cutover**.
