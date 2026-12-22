# Neon Migration-Lineage Reconciliation

**Audit date:** 2026-12-12  
**Repository:** `Joshuaogri/saltwater`  
**Git ref:** `main`  
**Neon project:** `misty-breeze-20463094`  
**Neon branch inspected:** `saltwater-game-runtime` (`br-small-frog-bdu9xqr9`)  
**Mode:** Read-only inspection; no Neon writes, migrations, imports, permission changes, or data changes.

## Executive finding

The Neon migration ledger is selective rather than a complete sequential record of the 113 migration files currently present on GitHub `main`. Seven ledger entries (versions 1, 2, and 40–44) have SHA-256 checksums that exactly match the corresponding current GitHub migration files.

The apparent version-102 mismatch is explained by Git history. Neon records the original `0102_player_command_authorization_lookup` migration. Its historical GitHub file has an exact SHA-256 match with Neon. GitHub later removed the duplicate 0102 filename and preserved the SQL as `0111_player_command_authorization_lookup.sql`. The only line-level difference between the historical file and current 0111 file is the first-line comment changing the migration label from 0102 to 0111. The live PostgreSQL function exists and the `saltwater_runtime_app` role can execute it.

**Do not rewrite the version-102 ledger row and do not replay migration 0111.** It represents an already-applied historical migration, not an unapplied migration.

## 1. Exact checksum reconciliation

SHA-256 was computed over the UTF-8 contents retrieved from GitHub `main` and compared with `sw_ops.schema_migration.checksum_sha256`.

| Neon version | Neon migration name | GitHub file used for comparison | Checksum result |
|---:|---|---|---|
| 1 | `foundation` | `0001_foundation.sql` | Exact match |
| 2 | `migration_integrity` | `0002_migration_integrity.sql` | Exact match |
| 40 | `0040_game_execution_roles` | `0040_game_execution_roles.sql` | Exact match |
| 41 | `0041_runtime_population_foundation` | `0041_runtime_population_foundation.sql` | Exact match |
| 42 | `0042_actor_session_authorization` | `0042_actor_session_authorization.sql` | Exact match |
| 43 | `0043_single_player_recruit_entry` | `0043_single_player_recruit_entry.sql` | Exact match |
| 44 | `0044_player_identity_activation` | `0044_player_identity_activation.sql` | Exact match |
| 102 | `0102_player_command_authorization_lookup` | Historical `0102_player_command_authorization_lookup.sql` at commit `2b2c7a5d0a88e4fa00656fad04d95bc718fd7e9e` | Exact match |

The current `0111_player_command_authorization_lookup.sql` has SHA-256:

`bad6593491f4e2ca6d7f1bd7b1ee9e3d9f5d6716a440323fce0d6bb472b26299`

The historical 0102 file has SHA-256:

`cfd3fad84c3a5def430736427be8db07b56084be0e857232c84f3bf188abb288`

The historical checksum is exactly the value stored in Neon for version 102. A line-by-line comparison of the historical file and current 0111 file found only this difference:

- Historical line 1: `-- Saltwater migration 0102: trusted player permission lookup.`
- Current line 1: `-- Saltwater migration 0111: trusted player permission lookup.`

All remaining lines are identical. Git commit `9fa93f5635226f4a7f476f5c5ab843c463f76127` is titled “Remove duplicate migration version after preserving its SQL at 0111_player_command_authorization_lookup.sql” and removes the old 0102 path. This is the documented renumbering event.

Live database verification:
- `sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)` exists.
- Its definition matches the permission-lookup SQL body.
- `saltwater_runtime_app` has explicit EXECUTE privilege and USAGE on `sw_auth`.
- The function is in `sw_auth`, not `sw_runtime`.
- **Live ACL divergence:** `aclexplode(proacl)` shows EXECUTE granted to PUBLIC as well as `saltwater_runtime_app` and the owner. This conflicts with the migration's `REVOKE ALL ... FROM PUBLIC`. The `sw_auth` schema itself does not grant USAGE to PUBLIC, but it does grant USAGE to `sw_game_command` and `sw_game_readonly`; those roles therefore inherit function EXECUTE through PUBLIC. The function is SECURITY INVOKER. A direct privilege check confirms `sw_game_command` and `sw_game_readonly` do not have SELECT on `sw_auth.permission_grant`, `sw_auth.session`, or `sw_auth.principal`; `saltwater_runtime_app` does. Therefore the PUBLIC EXECUTE ACL is a least-privilege/configuration mismatch, but these game roles cannot use this invoker function to read those protected tables with their current grants. The ACL should still be corrected in a controlled, tested permission change; **no production permission change was made during this audit**.

## 2. Ledger coverage and missing entries

The main `sw_ops.schema_migration` ledger contains exactly these versions: **1, 2, 40, 41, 42, 43, 44, 102**.

The repository contains 113 numbered SQL migration files. The ledger has no entries for versions 3–39, 45–101, or 103–113. This is a ledger-coverage gap, but absence of a ledger row alone does not prove that every object from a migration is absent. The live schema contains objects associated with some unrecorded migrations.

Do not fill the missing version numbers with guessed rows. A migration row is evidence of an applied file and checksum; it must not be fabricated from object-name resemblance.

## 3. Unledgered runtime objects: limited evidence only

The following relations exist in Neon under `sw_runtime`:

- `schedule`
- `event_work`
- `event_work_attempt`
- `event_work_prerequisite`

Their live columns were inspected and are consistent with the expected scheduler/event-work domain. This establishes object presence. It does **not** yet establish that migrations 0045 and 0046 were applied in full, that all their constraints/triggers/functions match the repository, or which exact SQL created them. Record their provenance as **unresolved**, not as confirmed full migrations.

The checkpoint/recovery relations checked for migration 0047 were not present:
- `sw_runtime.checkpoint_manifest`
- `sw_runtime.event_claim_recovery`

## 4. BP03/SW-UNS/BP04/BP02 bridge preflight findings

The following expected objects were absent in the inspected branch:

| Migration | Expected object(s) checked | Live finding |
|---|---|---|
| 0048 | `sw_names.name_reservation` | Missing; `sw_names` schema absent |
| 0049 | `sw_people.population_qualification_history` | Missing |
| 0050 | `sw_people.person_residence` | Missing |
| 0051 | `sw_people.household` | Missing |
| 0052 | `sw_people.person_simulation_state` | Missing |
| 0053 | `sw_people.person_routine`, `person_movement_event` | Missing |
| 0054 | `sw_people.person_knowledge_item` | Missing |
| 0055 | `sw_people.person_attribute_claim` | Missing |
| 0056 | `sw_runtime.bp02_identity_map` | Missing |

Relevant live data and runtime conditions:
- `sw_people.person`: 3 rows.
- `sw_people.population_state`: 3 rows.
- `sw_police.personnel`: 3 rows.
- One person record has incomplete name fields; do not infer or fabricate the missing name.
- Runtime singleton: state 2 (running), world tick 0, player present.
- `sw_property` prerequisites required by migration 0051 are not installed on this branch.

The original migration preflights make blind replay unsafe:
- 0049 explicitly requires empty person and population-state tables; both currently contain three rows.
- 0052 explicitly requires installation before canonical people are imported; three people already exist.
- 0051 requires BP04 property relations and columns that are absent.
- 0056 requires SW-UNS, BP03/BP04 foundations and a stopped runtime at tick zero. The runtime is currently running, and its identity map is absent.

Therefore, do not replay migrations 0049, 0051, 0052, or 0056 unchanged. Existing person, personnel and geography records must be preserved.

## 5. BP02's independent geography ledger

BP02 geography has its own ledger, `sw_geo.bp02_schema_migration`, with:

| Version | Migration | Recorded checksum |
|---:|---|---|
| 1 | `0001_source_archive` | `0801ca73441e3170df270d55747ca18ad3b2ede4937dec11c74b106b490c1850` |
| 2 | `0002_operational_geography` | `1c483229b407dc824cbb2464944394f8b1e997517e6f95d77372010bdec4eb22` |

The accepted operational geography release remains present:
- Release: `SW-BP02-OPERATIONAL-GEOGRAPHY-V1`
- Gameplay accepted: true
- Production seed approved: true
- Package SHA-256: `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10`
- Verified counts: 8 districts, 24 neighbourhoods, 420 parcels, 420 addresses, 42 roads, 367 road nodes, 685 road segments and 2,948 access points.

This BP02 import ledger is separate from `sw_ops.schema_migration`. Preserve it and the accepted geography.

## 6. Reconciliation decisions

1. **Accept versions 1, 2 and 40–44 as checksum-verified.**
2. **Accept Neon version 102 as historically checksum-verified** against the original 0102 file. Record the current canonical GitHub location as 0111 and retain the Git history as provenance. Separately track and resolve the live PUBLIC EXECUTE ACL divergence. Separately track and resolve the live PUBLIC EXECUTE ACL divergence.
3. Do not change the Neon ledger, replay 0111, or manufacture missing ledger rows.
4. Treat 0045/0046 as existing-object evidence only until their complete definitions and migration provenance are compared.
5. Treat missing migrations as a dependency and schema-reconciliation task, not a sequential replay task.
6. Preserve the three people, three personnel records, current runtime state, BP02 release and all BP02 source geography.
7. Design any required compatibility work as a new, additive, idempotent migration after its exact dependencies and data-preservation strategy are tested on a disposable database.
8. No production Neon writes are authorised by this audit.

## 7. Evidence still outstanding

This reconciliation is structurally and checksum verified for the eight recorded ledger entries. It is not a full object-by-object provenance audit of every migration 0003–0113.

Remaining work:
- Compare complete DDL, constraints, indexes, triggers, functions, grants and dependencies for the unledgered 0045/0046 runtime objects.
- Establish the origin of the live BP04/runtime objects and reconcile migration files 0003–0039 against the current branch.
- Build a dependency-aware manifest for the migrations actually required by the running game, including exact checksums and object-level status.
- Only then prepare a compatible BP02 identity bridge for isolated testing.

**Final audit status:** recorded migration checksums reconciled; version-102 renumbering explained; live function ACL divergence identified; main ledger coverage incomplete; no production database changes made.
