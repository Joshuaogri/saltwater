# BP03 production deployment preparation — 2026-11-28

## Status

Preparation only. No production Neon schema changes, seed imports, or database writes have been performed. No migration files have yet been promoted from disposable proposals into `db/migrations`.

Repository: `Joshuaogri/saltwater`, branch `main`.
Main commit inspected: `6be5a0c0dd55b1d711cd1d6d04bda07d923f8af2`.

## Live production-branch snapshot

Neon project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`:

- PostgreSQL 18.7.
- 21 user relations in the `sw_*` schemas; no `sw_people`, `sw_names`, or `sw_runtime` relations.
- BP02 canonical geography relations and its source archive are present.
- BP03 people, population, residence, and household relations are absent.
- BP04 property relations and source archive are absent.
- `sw_core.simulation_event` and `sw_core.event_type` are both empty (0 rows each).
- `sw_core.simulation_event` does not yet have the BP03 proposal's `world_tick` column.
- `sw_ops.schema_migration` contains versions 1 and 2, both with checksums; version 2 has a schema fingerprint.
- `pg_trgm` is available on this PostgreSQL installation but is not installed.
- The `sw_game_readonly` and `sw_game_command` NOLOGIN roles do not yet exist.

This is a point-in-time read-only inspection, not a deployment preflight approval.

## Migration sequence design

The repository currently contains contiguous migrations `0001` through `0039`. The migration runner (`scripts/migrate.py`) requires contiguous versions from 0001 and verifies each applied migration's name and SHA-256 checksum. Existing migration filenames and contents must not be renumbered or rewritten.

The proposed BP03 production sequence is therefore appended after the current 0039 sequence:

| Proposed version | Source proposal | Purpose / dependency |
|---|---|---|
| 0040 | `0002_runtime_city_population.sql` | Runtime foundation, event envelope extension, canonical person/population foundation, geography entity/version roots and event references. The current live event tables are empty, satisfying the proposal's empty-event precondition at inspection time. Must be reviewed as a production migration, not copied blindly. |
| 0041 | `0009_universal_name_registry.sql` | SW-UNS shared name registry; requires the person and geography foundations from 0040. `pg_trgm` is available. |
| 0042 | `0010_bp03_population_qualification_union.sql` | Qualification union and canonical person routines; requires 0040 and 0041. |
| 0043 | `0034_bp03_person_residence.sql` | Person-to-BP02 address residence history; requires BP02 canonical address records. |
| 0044 | `0035_bp03_household_membership.sql` | Household and BP04 dwelling/address bridge; depends on BP02 and BP04 property tables already established by the existing 0003–0039 migration sequence. |
| 0045 | `0036_bp03_individual_simulation_promotion.sql` | Individual simulation tiers and persistent police-relevance promotion. |
| 0046 | `0037_bp03_person_routines_and_movement.sql` | NPC routines and sourced movement history. |
| 0047 | `0038_bp03_person_knowledge_boundary.sql` | Sourced NPC knowledge boundary. |
| 0048 | `0039_bp03_person_attribute_claims.sql` | Sourced, effective-dated person attribute claims. |

The existing BP33 migration 0030 creates employment records with a runtime person-register existence check. It does not create substitute people. Appending BP03 at 0040 preserves the existing migration history; the BP33 trigger can resolve canonical BP03 identities once they are installed.

The proposals are explicitly disposable-acceptance SQL. Before promotion, each must be reviewed for production-safe ownership, grants, schema fingerprint behaviour, idempotency, existing BP02/BP04 dependencies, and the runner's single-transaction wrapper. The 0040 migration must preserve BP02's existing `sw_geo.bp02_*` tables and separate geography migration ledger.

## Import package and record boundaries

The accepted compressed BP03 source package currently consists of:

| Source | Records | Compressed bytes |
|---|---:|---:|
| Civilian resident candidates | 9,000 | 253,576 |
| Police-person candidates | 500 | 14,044 |
| Resident dwelling allocations | 9,000 | 244,206 |
| **Total** | **18,500 source rows/allocations** | **511,826 bytes** |

Total compressed source payload: **0.512 MB** (decimal) / **0.488 MiB**. This is the source-file size, not a claim about resulting Neon storage growth. PostgreSQL row, index, TOAST and WAL overhead mean the database storage increase must be measured from an approved representative/staging import before a production upload estimate is stated.

The opening population is 9,000 civilian usual-resident candidates plus 500 police-person candidates, with a shared 10,000-person cap. The 500 police identities belong in the canonical BP03 person population; police appointments, service records, ranks and positions remain separate BP06 concerns. The dwelling allocation file is explicitly candidate matching only: it does not itself create residence or household records and must not be treated as proof of actual occupancy.

## Required deployment order

1. Finish production review and prepare immutable migration files 0040–0048 on `main`; do not change existing migration files.
2. Run the migration runner's read-only verification against the exact production branch and confirm checksums, pending list and schema fingerprint behaviour.
3. Obtain explicit approval for the exact migration set before applying it to production Neon.
4. Import BP04 property/business source data after its schema exists and before applying BP03 dwelling-based residence/household links.
5. Import BP03 canonical person identities, qualification/population states and SW-UNS reservations from the accepted manifests.
6. Resolve the 9,000 candidate dwelling matches against the imported BP04/BP02 canonical identities, then create only the approved residence records. Do not infer household membership or occupancy capacity.
7. Reconcile counts, uniqueness, provenance, population cap, migration checksums, database bytes and storage delta.

The schema migration runner will apply pending migrations in version order. Consequently, BP04 schema migrations 0003–0039 are created before the appended BP03 schema migrations 0040–0048. BP03 people can be imported after all schema migrations; BP04 property source data must be imported before the BP03 dwelling-linked residence/household stage.

## Upload-size reporting requirement

Before any production data upload, report separately:
- exact compressed source payload size in MB;
- any SQL/migration source size in MB;
- estimated database storage increase (only when supported by a measured staging/representative import);
- current database size and projected post-upload size.

After deployment, report actual database size and storage delta. No production Neon write is authorised by this preparation record.
