# BP03 production deployment preparation — 2026-11-28

> **Population policy supersession — SW-CANON-003 (2026-12-17):** References in this dated record to a 10,000-person ceiling, 500-person headroom, cap enforcement or cap rejection describe the former policy and historical evidence only. Current canon has no fixed or dynamic citywide population admission ceiling; the 9,500 opening cohort remains a target, not a maximum. BP03 migration 0028 and SW_CORE migration 0029 remove legacy database ceilings; fresh disposable acceptance is required. This notice does not authorise a production Neon write.


## Status

Preparation only. Production Neon schema changes, seed imports and database writes have not been performed. Production migration sources 0040–0055 have been adapted from disposable proposals and committed on `main`; they have not been applied.

Repository: `Joshuaogri/saltwater`, branch `main`.
Migration 0047 source commit: `c190ba908b78814d4d13c6a85f291ba5a19ef81c`; subsequent deployment-plan and README updates are also committed on `main`.

## Live production-branch snapshot

Neon project `misty-breeze-20463094`, branch `br-still-cloud-bdvaw8u4`, database `neondb`:

- PostgreSQL 18.7.
- BP02 canonical geography relations and the BP02 source archive are present.
- BP03 people, population, residence, household and naming relations are absent.
- BP04 property relations and property source archive are absent.
- The BP02 schema uses `sw_geo.bp02_*` relations. There is currently no `sw_geo.entity` relation, so the proposed BP03 spatial-root table does not collide by name with the live BP02 tables.
- `sw_ops.schema_migration` contains versions 1 and 2, both with checksums; version 2 has a schema fingerprint.
- `sw_game_readonly` and `sw_game_command` roles do not exist. Both are referenced by the runtime and naming proposals.
- `pg_trgm` is available at version 1.6 but is not installed. The SW-UNS proposal requests installation into `sw_names`; extension creation permission and the exact production extension state must be rechecked in the deployment preflight.
- BP33 migration 0030 creates employment structures against existing BP04 tables and uses a runtime `to_regclass`/dynamic-query guard for BP03 person existence. It does not require `sw_people.person` to exist while migration 0030 itself is created; the person identity must exist before employment rows are written.

This is a point-in-time, read-only inspection, not a deployment approval.

## Migration ordering and dependency correction

The production migration directory currently contains contiguous versions `0001` through `0039`. The deterministic runner in `scripts/migrate.py` requires contiguous versions from 0001 and verifies applied migration names and SHA-256 checksums. Existing migration files 0001–0039 must remain unchanged.

The earlier draft sequence 0040–0049 was incomplete: proposal `0009_universal_name_registry.sql` explicitly declares that it follows proposals 0002–0008. Its declared prerequisite chain must not be silently skipped. The revised proposed sequence therefore reserves versions 0040–0055:

| Proposed version | Source proposal | Purpose / dependency |
|---|---|---|
| 0040 | `db/migrations/0040_game_execution_roles.sql` | Authored on `main` (1,243 bytes). Creates only the two required database execution roles as `NOLOGIN` and `NOINHERIT` (`sw_game_readonly`, `sw_game_command`) before any proposal grants to them. Existing role definitions are validated fail-closed. These are database roles, not NPC accounts or additional human players. |
| 0041 | `db/migrations/0041_runtime_population_foundation.sql` | Authored on `main` (22,166 bytes), adapted from proposal 0002. Removes the duplicate role creation now handled by 0040 and removes the premature `storage_operation='succeeded'` record. It still requires full production review of grants, ownership, strict empty-event preconditions and BP02 coexistence. |
| 0042 | `db/migrations/0042_actor_session_authorization.sql` | Authored on `main` (9,097 bytes), adapted from proposal 0003 and wrapped in the transaction format required by `scripts/migrate.py`. It depends on the canonical BP03 person table from 0041. NPCs receive no login accounts or authentication sessions. |
| 0043 | `db/migrations/0043_single_player_recruit_entry.sql` | Authored on `main` (17,344 bytes), adapted from proposal 0004. Adds a unique singleton index enforcing exactly one human player profile; NPCs are not player profiles or authentication principals. Recruit acceptance creates a new canonical person and active police-service population state, checks the shared 10,000 cap under lock, requires an authorised recruitment approver and an established authorised supervisor, and records lifecycle events. Depends on 0041–0042. |
| 0044 | `db/migrations/0044_player_identity_activation.sql` | Authored on `main` (6,048 bytes), adapted from proposal 0005. Creates immutable one-to-one principal/player/person binding and resolves the canonical person only through an accepted active recruit career. The function is invoker-rights only; PUBLIC and ordinary game roles cannot execute it. A trusted server-side authentication/session integration must call it transactionally; this migration does not issue credentials or sessions. |
| 0045 | `db/migrations/0045_bp37_tick_scheduling.sql` | Authored on `main` (16,170 bytes), adapted from proposal 0006. Adds indexed due-time scheduling, deterministic due/priority ordering, idempotent schedule creation, claim tokens, bounded retry metadata, recurring schedules, immutable definitions, and append-only lifecycle records. Expiration is processed one schedule at a time with an event record; internal tables/sequences and helper functions remain inaccessible, while only validated create/claim/finish functions are executable by the NOLOGIN `sw_game_command` role as SECURITY DEFINER entry points with fixed search paths. Depends on runtime/event foundation 0041. |
| 0046 | `db/migrations/0046_bp35_event_dispatch.sql` | Authored on `main` (20,261 bytes), adapted from proposal 0007. Adds event intake, deterministic due/priority dispatch, versioned handler/schema contracts, idempotent event envelopes, causal prerequisites with cycle prevention, claim tokens, bounded retries, quarantine and append-only attempt history. Four SECURITY DEFINER entry points are fixed-search-path and executable only by `sw_game_command`; work tables, attempt sequence and internal trigger functions are inaccessible to ordinary game roles. Pause/stop/recovery is blocked while either event work or BP37 schedules remain claimed; migration 0047 must provide explicit abandoned-claim recovery. Depends on runtime/event foundation 0041 and scheduler 0045. |
| 0047 | `db/migrations/0047_bp39_checkpoint_recovery.sql` | Authored on `main` (29,564 bytes), adapted from proposal 0008. Adds repeatable-read/serializable checkpoint manifests with immutable source evidence, runtime/event/schedule/population watermarks, a deterministic integrity fingerprint and explicit validation gates; manifests are consistency markers, not database backups or exports. Adds audited, idempotent recovery of abandoned BP35 event claims, including effect-committed/effect-absent/indeterminate decisions and quarantine resolution. Recovery functions are SECURITY DEFINER with fixed search paths and granted only to `sw_game_command`; checkpoint/recovery tables and internal guards are not directly accessible. Checkpoint capture requires a paused/frozen runtime with no active player. BP37 claimed schedules are deliberately fail-closed: this migration refuses BP35 recovery while a BP37 schedule claim remains, so separate schedule-claim recovery is still required before full recovery can proceed. Depends on 0041, 0045 and 0046. |
| 0048 | `db/migrations/0048_universal_name_registry.sql` | Authored on `main` (33,073 bytes), adapted from proposal 0009. Creates the shared SW-UNS registry, immutable reservations/events, versioned normalisation, exact/fuzzy collision checks, generation-manifest preflight, and controlled read/write functions. Initial domain adapters cover BP02 geography and BP03 people only; the remaining SW-UNS entity domains still require their authoritative adapters before those records are imported. Requires 0040–0047 plus the BP02/BP03/BP04 prerequisite relations. |
| 0049 | `db/migrations/0049_bp03_population_qualification_union.sql` | Authored on `main` (18,437 bytes), adapted from proposal 0010. Adds the distinct living-population union (usual resident OR physically present OR active police service), append-only qualification history, a serialized 10,000-person cap, read-only population summary, canonical person creation, qualification changes and death transitions. Fails closed unless person/population-state tables are empty and the counter singleton is zero. Fixed-search-path SECURITY DEFINER writers and command-only write grants. A malformed dollar-quote delimiter found during the next migration's dependency review was corrected before continuing. Requires 0041 and 0048. |
| 0050 | `db/migrations/0050_bp03_person_residence.sql` | Authored on `main` (12,130 bytes), adapted from proposal 0034. Adds current/historical person residence links to active canonical BP02 addresses, immutable residence history, effective ticks, source/event provenance, and controlled set/end writers. Preflight verifies BP02 `source_id`/`operational_status`, BP03 person/population/runtime/event prerequisites and execution roles. Writers serialize on canonical person and source reference; only the command role can invoke them, while the read-only role receives SELECT. Requires 0041, 0048, 0049 and BP02 address records. |
| 0051 | `db/migrations/0051_bp03_household_membership.sql` | Authored on `main` (25,124 bytes), adapted from proposal 0035. Adds evidence-adjudicated BP04/BP02 address crosswalks, current household/dwelling records, person membership, event provenance and immutable history. The BP04 phase-one schema has no structured parcel-source column on its address/property rows, so the migration does not use the proposal's invalid `source_record` references or claim automatic parcel matching. Requires BP04 property/address/unit relations from the earlier migration sequence and evidence-backed crosswalk inputs. |
| 0052 | `db/migrations/0052_bp03_individual_simulation_promotion.sql` | Authored on `main` (12,964 bytes), adapted from proposal 0036. Initializes every newly created canonical person at detail tier 0, records immutable tier history, supports controlled tier changes and permanent police-relevance promotion to tier 3. Fixed-search-path SECURITY DEFINER trigger/writers, command-only execution and read-only reporting. Fails closed if canonical people already exist, so it must precede person imports/recruit creation. |
| 0053 | `0037_bp03_person_routines_and_movement.sql` | NPC routines and sourced movement history. |
| 0054 | `0038_bp03_person_knowledge_boundary.sql` | Sourced NPC knowledge boundary. |
| 0055 | `0039_bp03_person_attribute_claims.sql` | Sourced, effective-dated person attribute claims. |

This ordering preserves all existing migration IDs and honours the explicit proposal dependency chain. It is a proposed production ordering, not a statement that these disposable SQL files are already production-ready. Every proposal still requires a production review; do not copy them unchanged into `db/migrations`.

### Production conversion blockers to resolve before migration promotion

1. Migration 0040 now creates the two `NOLOGIN`/`NOINHERIT` execution roles. Confirm the target role state and the migration runner's ability to create cluster roles before applying it. Migration 0041 has had the duplicate unconditional `CREATE ROLE` statements removed.
2. Migration 0048 now checks that `pg_trgm` is absent or already installed in `sw_names`; it fails closed if the extension exists in another schema. The live snapshot showed the extension available but not installed. Recheck extension placement and creation permission in the deployment preflight.
3. Review ownership, default privileges, function `search_path`, grants/revokes, extension schema placement and schema-fingerprint behaviour across the complete 0040–0055 set. Migration 0048 revokes PUBLIC function execution and direct table/sequence access, grants only named reader/command entry points, and removes `public` from the generation preflight function's search path. Migration 0041 revokes PUBLIC access across the shared `sw_geo` schema and grants SELECT to `sw_game_readonly`; the current BP02 tables have default ACLs and the only current BP02 function is owner-only, but this cross-division privilege effect must remain explicit in the review.
4. Migration 0041 requires both `sw_core.simulation_event` and `sw_core.event_type` to be empty. They are empty in the current live snapshot. Recheck after the pending BP04 migrations 0003–0039 and immediately before 0041; do not rely on this earlier snapshot.
5. The 0044 identity-binding function is deliberately not granted to ordinary game roles and does not issue sessions. Before player activation can be used end-to-end, the trusted authentication/session integration must invoke it in the same transaction as initial session issuance; verify that integration's privileged execution boundary without granting direct table/function access to player or NPC processes.\n6. Preserve the separate BP02 geography schema and migration ledger. Do not replace or rename any `sw_geo.bp02_*` relation. Reconcile the declared prerequisites of each proposal with its actual SQL references before production conversion. Keep the single-player model: database execution roles do not create NPC logins or multiplayer access.
7. Migration 0041 no longer creates the two roles and no longer inserts a premature `storage_operation` success record; migration 0048 likewise leaves migration-ledger and storage-operation recording to the authoritative runner and post-apply measurement. Recheck the live migration ledger, schema fingerprint, current table inventory and source checksums immediately before any production deployment.
8. Migration 0048 is a shared registry foundation, not proof that all 44 blueprint divisions already have live naming adapters. Its initial typed adapters are BP02 geography and BP03 person identities. BP04 business, organisation, property/building/premises and all other SW-UNS domains must be connected to their authoritative stable IDs before their names are imported or the universal standard is declared fully operational.

## Source package and upload-size reporting

Accepted compressed BP03 source files:

| Source | Records / allocations | Compressed bytes |
|---|---:|---:|
| Civilian resident candidates | 9,000 | 253,576 |
| Police-person candidates | 500 | 14,044 |
| Resident-to-dwelling candidate allocations | 9,000 | 244,206 |
| **Total** | **18,500 source rows/allocations** | **511,826** |

Compressed source payload: **0.512 MB** (decimal) / **0.488 MiB**. This is the source-file size, not estimated Neon storage growth.

The original 15 SQL proposal files total **224,817 bytes / 0.225 MB**. Proposals 0002–0010 and 0034 have been adapted into production migrations 0041 (**22,166 bytes**), 0042 (**9,097 bytes**), 0043 (**17,344 bytes**), 0044 (**6,048 bytes**), 0045 (**16,170 bytes**), 0046 (**20,261 bytes**), 0047 (**29,564 bytes**), 0048 (**33,073 bytes**), 0049 (**18,437 bytes**) and 0050 (**12,130 bytes**). The two remaining proposal sources (0038–0039) total **14,280 bytes**. Migration 0040 is **1,243 bytes**; migration 0051 is **25,124 bytes / 0.025 MB**; migration 0052 is **12,964 bytes / 0.013 MB**. The current working SQL set is therefore **250,034 bytes / 0.250 MB** (migrations 0040–0052 plus the three remaining proposal sources). The accepted compressed BP03 source package remains **511,826 bytes / 0.512 MB**; combined SQL and data source package is **761,860 bytes / 0.762 MB**. These are source sizes, not estimated database growth. Migrations 0047–0052 do not create a database backup/export; 0047 records consistency metadata, 0048 creates the initial shared naming registry foundation, 0049 adds the BP03 qualification/canonical-person service, 0050 adds residence history, and 0051 adds evidence-backed address crosswalk and household-membership structures; 0052 adds person simulation tiers and permanent relevance promotion. 0048 has geography/person adapters only; further SW-UNS adapters remain required. 0049's empty-person precondition is deliberate: if any person records exist before it is applied, the migration aborts instead of inferring population qualifications. 0049's PL/pgSQL dollar-quote delimiters were corrected during the 0050 dependency review; the source-level scan now reports balanced function tags across migrations 0040–0050. The remaining proposal sources are not production migrations yet: conversion and review may change their size.

The opening cohort is 9,000 civilian usual-resident candidates plus 500 police-person candidates, under a shared 10,000-person cap. The 500 police identities belong in the canonical BP03 person population; police appointments, service records, ranks and positions remain BP06 concerns. The dwelling allocation file is a candidate match only; it does not itself prove household membership or actual occupancy.

Neon storage growth cannot responsibly be estimated from compressed source bytes. PostgreSQL row, index, TOAST and WAL overhead must be measured from a representative import on a disposable/staging database before a production storage estimate is stated. At deployment approval time, report the current DB size, source payload MB, migration SQL MB, measured projected storage increase MB and projected post-upload DB size. After deployment, report actual DB size and delta.

## Required deployment order

1. Review authored migrations 0040–0053 and complete the production conversion of remaining proposal sources into migrations 0054–0055 on `main`; do not alter migrations 0001–0039.
2. Measure the exact converted SQL package and run the migration runner's read-only verification against the exact production branch. Confirm checksums, pending list, extension availability, role prerequisites and schema-fingerprint behaviour.
3. Obtain explicit approval for the exact migration IDs, checksums and expected storage impact before applying any migration to production Neon.
4. Apply the reviewed schema sequence in version order.
5. Import the BP04 property/business archive and reconcile canonical BP02 address links before provisioning BP03 household/dwelling links.
6. Import BP03 canonical people, qualification/population states and SW-UNS reservations from the accepted manifests. Do not infer unsupported demographic facts.
7. Resolve the 9,000 candidate dwelling matches against imported BP04/BP02 canonical identities. Create only residence/household facts supported by the approved source semantics; do not treat candidate allocation as evidence of occupancy or household composition.
8. Reconcile person counts, uniqueness, provenance, population cap, migration checksums, row counts, database bytes and actual storage delta.

## Production-write boundary

This preparation record authorizes no production Neon write. No schema migration, extension installation, role creation, seed import or BP04 archive import may be applied until the exact production operation and its MB impact have been presented and explicitly approved.


## BP03 production deployment preparation — household membership migration 0051 authored (2026-11-28)

Migration `0051_bp03_household_membership.sql` is on `main`. It adapts proposal 0035 but corrects its unsupported assumptions: the BP04 phase-one `property_site` and `street_address` schema does not contain the proposal's referenced `source_record` columns. The new crosswalk therefore records an explicitly evidence-adjudicated BP04 address to active BP02 address/parcel mapping, with source, evidence and actor references; it does not claim automatic parcel matching or use fuzzy address text. Household creation requires an active BP04 dwelling unit/property and a recorded crosswalk. Membership requires a living usual resident whose current BP03 residence matches both sides of that crosswalk. Unique indexes prevent multiple current households per dwelling, multiple current memberships per person and multiple current household contacts. Household and crosswalk records are read-only to game roles; controlled SECURITY DEFINER writers are command-role-only, with immutable history.

The 9,000 BP03 dwelling allocations remain candidates only. No household, occupancy or crosswalk rows are generated from those allocations. Static source review only; no PostgreSQL execution and no Neon write occurred. Migration 0051 requires the earlier BP04 core schema migration(s) to be applied before it can be applied; it is not deployable against the current live snapshot where BP04 property relations are absent.

- Migration 0051 source: **25,124 bytes / 0.025 MB**.
- Working SQL package: **248,300 bytes / 0.248 MB**.
- Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**.
- Combined source package: **760,126 bytes / 0.760 MB**.
- Projected Neon storage growth: **not measured**; production upload remains **0 MB**.


## BP03 production deployment preparation — individual simulation migration 0052 authored (2026-11-28)

Migration `0052_bp03_individual_simulation_promotion.sql` is committed on `main`. It adapts proposal 0036 with an immutable simulation-tier history, automatic tier-0 initialization for each newly created canonical person, controlled tier changes (0–3), and permanent police-relevance promotion to tier 3. Initialization uses the canonical person's already-recorded creation event, so it does not invent a second person-creation event. Tier changes and promotion carry actor, trigger, reason, source and effective-tick provenance. Tier 3 cannot be downgraded. Trigger and writer functions use fixed search paths and SECURITY DEFINER; internal tables are inaccessible to command/read-only roles directly, the command role receives only named writer functions, and the read-only role receives reporting SELECT. Migration preflight requires an empty canonical person table, ensuring tier state is installed before population imports or recruit creation; it fails closed rather than leaving existing people without simulation state.

Static source review only; no PostgreSQL execution and no production Neon write. At the 0052 checkpoint, migrations 0040–0052 plus the three remaining proposal sources totalled **250,034 bytes / 0.250 MB**. Accepted BP03 compressed data remained **511,826 bytes / 0.512 MB**. Combined source package was **761,860 bytes / 0.762 MB**. Actual Neon storage growth remained unmeasured; production upload remained **0 MB**.


## BP03 person routines and movement migration 0053 (2026-11-28)

Migration `0053_bp03_person_routines_and_movement.sql` is committed on `main` (15,435 bytes / 0.015 MB). It adds versioned person routine schedules with explicit validity ticks and successor links, plus append-only sourced movement observations. Routine and movement writers record simulation events with actor, source and reason provenance, use deterministic idempotency keys, lock the person for serialised chronology, and reject conflicting source-reference replays. Routine successors cannot take effect before their predecessor and the current-routine view keeps the predecessor visible until the successor's effective tick. Movement cannot be recorded in a future tick or inserted behind a later recorded movement. Verified movement requires confidence 1. Fixed-search-path SECURITY DEFINER writers and immutable triggers are restricted; command role receives only named write functions and read-only role receives SELECT views/tables. Location references are retained as opaque canonical references: this migration does not yet enforce a typed BP02 location crosswalk, so gameplay integration must resolve and validate those references before invoking the writer.

Static source review only; no PostgreSQL execution and no production Neon write. Migrations 0040–0053 total **239,066 bytes / 0.239 MB**. The two remaining proposal sources (0038–0039) total **14,280 bytes / 0.014 MB**. The current working SQL package is **253,346 bytes / 0.253 MB**. Accepted BP03 compressed data remains **511,826 bytes / 0.512 MB**. Combined source package is **765,172 bytes / 0.765 MB**. Actual Neon storage growth remains unmeasured; production upload remains **0 MB**.


## BP03 person knowledge boundaries migration 0054 (2026-11-28)

Migration `0054_bp03_person_knowledge_boundaries.sql` is committed on `main` (**8,838 bytes / 0.009 MB**). It records what each person knows using opaque information references rather than copying protected information payloads into the knowledge ledger. Knowledge types are observed, received or inferred; every item retains its source simulation event, optional source person, acquisition tick, confidence, source reference, actor, reason and recording event. The writer requires a living canonical recipient, an existing source event, source-event time no later than acquisition, and acquisition no later than the current world tick. It serializes writes by recipient/source, rejects conflicting source-reference replays, and returns the existing record for exact replay. Knowledge records are append-only. Fixed-search-path SECURITY DEFINER writer/trigger; command role receives only the named writer function, read-only role receives SELECT. The caller/runtime must still enforce the authenticated actor's authority and resolve the opaque information reference under the NPC/player knowledge firewall; this table alone does not grant NPCs access to source content.

Static source review only; no PostgreSQL execution and no production Neon write. Migrations 0040–0054 total **247,904 bytes / 0.248 MB**. The remaining proposal source (0039) is **7,694 bytes / 0.008 MB**. Current working SQL package: **255,598 bytes / 0.256 MB**. Accepted BP03 compressed data: **511,826 bytes / 0.512 MB**. Combined source package: **767,424 bytes / 0.767 MB**. Actual Neon storage growth remains unmeasured; production upload remains **0 MB**. One proposal conversion remains: 0039, planned migration 0055.


## BP03 person attribute claims migration 0055 — source sequence complete (2026-11-28)

Migration 0055 (db/migrations/0055_bp03_person_attribute_claims.sql) is committed on main (10,539 bytes / 0.011 MB). It introduces sourced, effective-dated claims for preferred name, language, nationality descriptor, birth date/place, age range, occupation, education, skills, routine preference and residency descriptor. Each claim is explicitly classified as confirmed, estimated, reported or disputed, with confidence, source event, effective/recorded ticks, actor, reason and immutable event provenance. Claims are append-only; corrections are new claims, optionally linked to the claim they supersede. The writer serializes source references, rejects conflicting replays, requires the source event to exist no later than the claim's effective tick, rejects future-effective claims, and enforces same-person/same-attribute supersession with non-decreasing effective time and only one successor. The current-claims view retains the prior claim until a successor becomes effective; multiple unsuperseded claims remain visible so conflicting or disputed assertions are not silently collapsed. Fixed-search-path SECURITY DEFINER writer/trigger; command role receives only the named writer, read-only role receives SELECT.

This completes authoring of the planned BP03 production migration sequence 0040–0055 on main. It does not mean BP03 has been deployed to production Neon or that all runtime integrations are complete. Attribute values are claims, not automatically verified facts; source/evidence authority and actor permissions remain runtime responsibilities. Earlier identified integration work remains: typed BP02 location validation for routines/movement, complete SW-UNS typed adapters beyond geography/person, authenticated knowledge-information access enforcement, and BP37 schedule-claim recovery alongside BP39 event recovery. All 0040–0055 migrations still require a consolidated dependency/security review and disposable PostgreSQL execution before a production deployment proposal.

Static source review only; no PostgreSQL execution and no production Neon write. Migrations 0040–0055 total 258,443 bytes / 0.258 MB. There are no remaining proposal conversions in this sequence. Accepted BP03 compressed data remains 511,826 bytes / 0.512 MB. Combined SQL and data source package: 770,269 bytes / 0.770 MB. Actual/projected Neon storage growth remains unmeasured; production upload remains 0 MB.


## Consolidated deployment-readiness audit (2026-11-28)

The read-only audit is recorded in docs/implementation/BP03-deployment-readiness-audit-2026-11-28.md. Decision: **NOT READY for production deployment or population import**. Live neondb measures 16,752,640 bytes / 16.753 MB; user relations total 9,682,944 bytes / 9.683 MB. General migration ledger has versions 1–2 only; BP02 independent ledger has versions 1–2 only. BP02's 16 operational geography tables are present. Core event_type and simulation_event are empty, so migration 0041's empty-event precondition currently passes. BP03 runtime/person and BP04 property relations are absent.

Current source package: migrations 0040–0055 = 258,443 bytes / 0.258 MB; BP03 compressed data = 511,826 bytes / 0.512 MB; combined = 770,269 bytes / 0.770 MB. Production upload remains 0 MB and actual Neon growth is unmeasured.

Blocking findings: the BP04-labelled production workflow runs the all-pending migration runner and would attempt 0003–0055, not a BP04-only range; migration 0041 creates a separate geography identity tree without a typed bridge to operational BP02 geography; migration 0048 records generic domain-trigger actor attribution for person naming; BP03 population import and evidence-based household materialisation are not yet implemented; BP37 schedule-claim recovery and authenticated NPC knowledge-access enforcement remain incomplete. The 16 migration sources have not yet been executed together against disposable PostgreSQL 18. Do not dispatch the existing production workflow or apply migrations pending remediation and explicit approval.


## Follow-on source remediation — BP02 identity bridge and SW-UNS provenance (2026-11-28)

Migration **0056** has now been authored on main: `db/migrations/0056_bp02_runtime_geography_and_person_name_provenance.sql` (15,998 bytes / 0.016 MB; Git blob SHA `2ca92c024916b1efecec8cd0ba93e6da4caefe03`). It creates a typed `sw_runtime.bp02_identity_map` for eight BP02 source tables, links the live BP02 hierarchy into runtime geography, adds a BP02 location resolver and routine/movement location guards, removes generic person-insert name attribution, and records recruit-name reservations against the actual authorising principal. The bridge is designed from 4,914 existing BP02 rows. Read-only parent-reference checks returned zero unresolved links for neighbourhood→district, parcel→neighbourhood, segment→road and address→parcel. District/neighbourhood/road canonical names had no duplicate lower-case values in the inspected snapshot.

Static source checks: one outer BEGIN/COMMIT pair, ten balanced dollar-quote blocks, explicit runtime/parent preconditions, typed location validation and recruitment principal attribution. This is **static review only**; no PostgreSQL execution, disposable-database validation or production write has occurred. Migration 0056 must not be treated as deployed.

Updated migration source size 0040–0056: **274,441 bytes / 0.274 MB**. Accepted BP03 data remains **511,826 bytes / 0.512 MB**. Combined source package: **786,267 bytes / 0.786 MB**. Actual Neon growth remains unmeasured; production upload remains **0 MB**.

Remaining blockers: the all-pending migration workflow still risks applying 0003–0056 as one release; BP03 relational population/residence/household importer is incomplete; BP37 schedule-claim recovery is incomplete; authenticated NPC knowledge-access enforcement is incomplete; and migration 0056 has not been executed against disposable PostgreSQL 18. BP03 remains **NOT READY** for production deployment or population import. Details: `docs/implementation/BP02-runtime-geography-bridge-and-BP03-name-provenance-2026-11-28.md`.


## Bounded migration release and prerequisite correction — 2026-11-28

### BP04 release scope control

The migration runner now supports `--through-version N`, selecting only a contiguous, exact, known migration prefix. It refuses an unknown upper bound, refuses use without `--apply`, and refuses a target lower than the database's already-applied version. With a bounded run, final verification still checks all recorded checksums and the live schema fingerprint while explicitly allowing later migrations to remain pending.

The manual BP04 production workflow now applies **through migration 0039 only** and verifies the ledger's latest version is exactly 39 with zero later versions. Its confirmation input remains `APPLY_BP04_TO_NEON`, and its restore-point reference remains mandatory. It is still a production workflow and has not been dispatched.

### Disposable validation sequence

The PostgreSQL 18 validation workflow is now staged to:
1. Apply the main migration sequence through 0049.
2. Apply the independent BP02 domain schema, build the approved operational geography package and import it into disposable PostgreSQL.
3. Apply main migrations 0050–0056 against the now-present BP02 geography and BP04 property schemas.
4. Verify the independent BP02 ledger and main migration runner idempotency.

This ordering is necessary because migration 0050 requires BP02 addresses, and migration 0056 requires the accepted BP02 operational seed.

### Defect found and corrected

The first disposable PostgreSQL attempt failed at migration 0049. Its preflight used `to_regclass('sw_names.reserve_name')`, which cannot resolve a function. The preflight now uses the exact function signature through `to_regprocedure('sw_names.reserve_name(text,bigint,text,text,text,text,text,bigint,bigint)')`. Static source inspection found no other function names incorrectly passed to `to_regclass` in migrations 0040–0056.

Migration 0056 now also requires the accepted BP02 operational release record, its production-seed approval, and exact accepted row counts before building the identity bridge. Address-to-parcel mapping uses the typed `parcel_source_id` column; address display names use the supplied address label when present. A read-only cross-domain name-collision query across all 4,914 proposed identities returned zero duplicates.

### Current source measurements

All values are decimal MB.

| Package | Bytes | MB |
|---|---:|---:|
| Migrations 0040–0056, including corrected 0049 | 275,796 | 0.275796 |
| BP03 compressed source data | 511,826 | 0.511826 |
| Combined source package | 787,622 | 0.787622 |

Migration 0056 is 17,297 bytes / 0.017297 MB; current Git blob SHA is `3b0b8c2bde76ed178c1af02347ff1be14695c964`. These are source sizes, not projected database growth. Actual Neon growth remains unmeasured. Production upload remains **0 MB**.

### Validation status

The corrected disposable PostgreSQL 18 workflow has been queued from main. Until it completes successfully, migration execution remains unverified. No production migration or data import has been run. The BP04 workflow's bounded source change is authored but not production-dispatched. BP03 remains **NOT READY** for production deployment or population import.


## Further PostgreSQL validation corrections — 2026-11-28

### Migration 0049 and SW-UNS provenance

The 0049 preflight now resolves `sw_names.reserve_name` with `to_regprocedure`, not `to_regclass`. The controlled `create_person` function now reads the transaction-local `sw_names.generation_batch_id` and passes it into the canonical name reservation, so opening cohort names remain linked to their exact preflighted SW-UNS generation manifest.

### Migration 0052 SQL correction

The first staged PostgreSQL 18 run passed migrations 0001–0051, then stopped at 0052 because the event description `A person's simulation detail tier changed` contained an unescaped SQL apostrophe. The literal is now correctly escaped as `A person''s simulation detail tier changed`. This was a source defect, not a database or BP02 issue.

### Production versus disposable BP02 seed authority

The live Neon BP02 operational release record is approved and pins package SHA-256 `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10`. The current repository's disposable package build reports `production_seed_approved=false` and a different package digest (`941fbecf5f06d0f5b321dde91d39d5fcfd38c2bacdf947f7185fda9d8daf8839`). The current source package must therefore not be used to refresh production BP02 data. Migration 0056 now requires the exact approved package hash and approval flag when connected to database `neondb`; disposable databases may use the accepted gameplay seed with production approval false. Exact row counts remain enforced in both contexts.

### Current source sizes

All values are decimal MB.

| Package | Bytes | MB |
|---|---:|---:|
| Migrations 0040–0056, including the 0049/0052/0056 corrections | 276,020 | 0.276020 |
| BP03 compressed source data | 511,826 | 0.511826 |
| Combined source package | 787,846 | 0.787846 |

These are source bytes, not projected Neon growth. Actual production growth remains unmeasured. Production upload remains **0 MB**.

### Latest validation run

The latest corrected disposable PostgreSQL 18 run is [46195146627](https://github.com/Joshuaogri/saltwater/actions/runs/46195146627). Its main migration stage through 0049 has passed. The independent BP02 schema/package/import stage is still running; migration 0056 and the remaining validation steps have not yet completed. The prior run 46194487589 failed at the now-corrected 0052 apostrophe. No production write has occurred.


## Opening population importer feasibility — 2026-11-28

The BP03 import feasibility audit is recorded in `docs/implementation/BP03-opening-population-import-feasibility-2026-11-28.md`.

The existing `runtime/sw_db_001_resident_residence_materializer.py` is explicitly disposable-only: it refuses databases other than `saltwater_test` and relies on `sw_test` fixture tables. It must not be used in production. The controlled `sw_people.create_person` and `sw_people.set_person_residence` functions can support a 9,000-person civilian resident import; migration 0049 now forwards the transaction-local SW-UNS generation batch ID into canonical reservations. The future importer must be fail-closed, atomic, exact-count reconciled and idempotent.

The 500 police-person candidates still have no personnel category; the 400/75/25 allocation in BP06 acceptance is fixture data, not an authoritative production manifest. Defer their active-service/personnel provisioning until BP06 provides an approved category and NPC appointment manifest. The dwelling allocation candidates do not establish household composition. Household materialisation remains deferred because it requires active typed BP04 residential records and an evidence-backed BP04/BP02 address crosswalk; the current BP04 release is archive-only. No household rows should be inferred.

All BP03 seed packages still declare production import authority false. No production import or upload is authorised or performed.


## Geography naming-boundary correction — 2026-11-28

The prior disposable PostgreSQL run successfully applied migrations 0050–0055, then migration 0056 failed because SW-UNS rejected a near-duplicate geography label. The bridge was incorrectly treating structured address labels and technical parcel/node/segment/access-point identifiers as globally reserved proper names.

Migration 0056 now keeps all eight BP02 source types in the runtime identity map and version graph, but reserves SW-UNS canonical names only for named districts, neighbourhoods and roads. Structured address labels and technical IDs remain display/reference data, not proper names. For any genuine named-geography near-duplicate, the migration now reports both the candidate and conflicting registered name, rather than a generic error.

Current migration 0056 source: **18,502 bytes / 0.019 MB**, Git blob SHA `3b0b8c2bde76ed178c1af02347ff1be14695c964`. Migrations 0040–0056 total **277,072 bytes / 0.277072 MB**; BP03 compressed data remains **511,826 bytes / 0.511826 MB**; combined source package **788,898 bytes / 0.788898 MB**. Actual Neon growth remains unmeasured; production upload remains **0 MB**.

The latest disposable PostgreSQL 18 validation run is [46195729489](https://github.com/Joshuaogri/saltwater/actions/runs/46195729489), currently in progress. The preceding run passed migrations 0001–0055 and BP02 operational import, then exposed the 0056 near-duplicate issue now corrected. No production write has occurred.
