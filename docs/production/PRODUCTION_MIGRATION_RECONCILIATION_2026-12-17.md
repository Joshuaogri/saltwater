# Saltwater production migration reconciliation

> **Population policy supersession — SW-CANON-003 (2026-12-17):** This dated record preserves the former 10,000-person ceiling and related test/production observations as historical evidence only. Current canon has no fixed or dynamic citywide population admission ceiling; 9,500 is the opening target, not a maximum. BP03 migration 0028 and SW_CORE migration 0029 remove legacy ceilings. These historical observations do not prove current uncapped acceptance or authorise production Neon writes.


**Assessment date:** 2026-12-17  
**Repository:** `Joshuaogri/saltwater`  
**Branch:** `main`  
**Database inspected:** Neon project `misty-breeze-20463094`, branch `br-small-frog-bdu9xqr9`, database `neondb`  
**Assessment mode:** Read-only. No production writes, migrations, imports, schema changes, or data changes were performed.

## Executive finding

Production is not reconciled with the current repository migration history. The repository contains migrations 0001–0117, while the inspected production migration ledger contained only eight entries: `foundation`, `migration_integrity`, 0040, 0041, 0042, 0043, 0044, and a historical version-0102 entry whose checksum and implementation match an older migration file.

Production contains a mixture of present, absent, and partially implemented objects. Object existence alone is not proof that a migration was applied completely or that its functions, triggers, constraints, indexes, grants, and definitions match the repository.

**Do not replay migrations blindly, backfill ledger rows by inference, rename historical migrations, or run production repair scripts until the read-only comparison and dependency review are complete.**

## Production baseline and opening-world implications

Previously verified production baseline:

- Canonical people: 3.
- Population-state records: 3.
- Current permanent residences: 0.
- Population counter: 3.
- Police personnel: 3 (two established active personnel and one active recruit).
- Usual residents: 0.
- Active police-service population-state records: 3.

The intended opening target is 9,000 residents plus 500 police (9,500 total). The current production police cohort is not the target cohort. The repository's opening police seed describes 500 positions/identities: 418 sworn and 82 civilian. Production has zero reserved/materialised identities from that opening cohort. Do not manufacture the missing 497 personnel or import the cohort without a separately reviewed and explicitly approved plan.

BP03 isolated validation has previously demonstrated 9,000 canonical residents, 9,000 active name reservations, 9,000 current permanent residences, 9,000 distinct BP02 dwelling units, and idempotent replay in a disposable database. This is not a production import.

## Findings by migration range

Status labels:
- **Present:** sampled expected object(s) exist. This is not a full migration proof.
- **Partial:** some expected objects exist but other required objects are absent or unverified.
- **Missing:** sampled expected object(s) are absent.
- **Definition conflict:** live definition differs from the current repository definition.
- **Not fully audited:** available checks did not establish every object, definition, trigger, constraint, index, and privilege.

### 0045–0056

| Migration | Area | Observed production evidence | Assessment |
|---|---|---|---|
| 0045 | Tick scheduling | `sw_runtime.schedule`, `create_schedule`, `claim_due_schedule` present | Partial range audit |
| 0046 | Event dispatch | `event_work`, attempt/prerequisite tables and submit/claim functions present | Partial range audit |
| 0047 | Checkpoint recovery | `checkpoint_manifest`, `event_claim_recovery`, recovery/capture/validation functions absent | Missing |
| 0048 | Name registry | Generation batch, candidate, event and reservation tables present | Present sampled objects |
| 0049 | Population qualification union | Qualification history present; legacy population ceiling remains | Partial / incompatible |
| 0050 | Person residence | Residence and residence-history tables present | Present sampled objects |
| 0051 | Household membership | BP04/BP02 address link and household/member/history tables and household writers absent | Missing |
| 0052 | Individual simulation promotion | Simulation state/history and relevance-promotion tables present | Present sampled objects |
| 0053 | Person routines and movement | Routine and movement tables present | Present sampled objects |
| 0054 | Person knowledge boundaries | Knowledge table and writer absent | Missing |
| 0055 | Person attribute claims | Attribute-claim table and writer absent | Missing |
| 0056 | Runtime geography and name provenance | BP02 identity map and location resolver present; several validators and recruit name-sync function absent; expected triggers not found under inspected names | Partial |

### 0057–0075

| Migration | Area | Observed production evidence | Assessment |
|---|---|---|---|
| 0057 | Temporal configuration | Sampled configuration tables/functions absent | Missing sampled objects |
| 0058 | Chief interview assessment | Sampled assessment function absent | Missing sampled object |
| 0059 | Career retirement boundaries | Sampled post-occupancy and retirement functions absent | Missing sampled objects |
| 0060 | Service-credit decisions | Sampled decision function absent | Missing sampled object |
| 0061–0062 | Chief-term lifecycle | Sampled chief-term tables/functions absent | Missing sampled objects |
| 0063 | Structure-change access controls | Privilege-level comparison not completed | Not fully audited |
| 0064 | Structure-change runtime guard | Sampled guard function absent | Missing sampled object |
| 0065 | Reorganisation ownership history | Sampled ownership-transfer tables/functions absent | Missing sampled objects |
| 0066 | Function coverage supersession | Sampled coverage readers absent | Missing sampled objects |
| 0067 | Governance authority | Authority-grant and governance-decision tables present; earlier counts showed zero rows | Partial; definitions and policy behaviour need review |
| 0068 | Coordinated reorganisation writer | Sampled writer absent | Missing sampled object |
| 0069 | Coordinated reporting graph | Sampled reorganisation/reporting tables and reader absent | Missing sampled objects |
| 0070 | Unit membership from post | Sampled writer absent | Missing sampled object |
| 0071 | Personnel supervision/reporting | Sampled readers absent | Missing sampled objects |
| 0072 | Decision-scoped permission reader | Production has a nine-column `SECURITY INVOKER` function; repository definition is ten-column `SECURITY DEFINER` | Definition conflict |
| 0073 | Historical population reader | Sampled reader absent | Missing sampled object |
| 0074 | Player chief renewal | Sampled renewal functions absent | Missing sampled objects |
| 0075 | Unit roster reader | Sampled roster reader absent | Missing sampled object |

### 0076–0098

| Migration | Area | Observed production evidence | Assessment |
|---|---|---|---|
| 0076–0079 | Unit command, post staffing and vacancy readers | Four sampled readers absent | Missing sampled objects |
| 0080 | Roster planning foundation | Three core roster tables absent | Missing sampled objects |
| 0081–0084 | NPC roster candidates and attendance | Sampled roster/attendance readers absent | Missing sampled objects |
| 0085–0088 | Work/rest policy | Sampled policy registry, event table and policy guard absent | Missing sampled objects |
| 0089–0091 | Leave coverage and consolidated eligibility | Sampled readers absent | Missing sampled objects |
| 0092–0095 | Roster assignment lifecycle | Sampled assignment/plan tables and lifecycle functions absent | Missing sampled objects |
| 0096 | Field activity handover | Sampled handover table and acceptance function absent | Missing sampled objects |
| 0097 | Operational timeline projection | Sampled `sw_incident.operational_timeline(integer)` function absent | Missing sampled object |
| 0098 | Generic event subject reference | `sw_core.simulation_event` exists, but `subject_ref` column, its check constraint, and `simulation_event_subject_ref_idx` are absent | Partial / missing alteration |

### 0099–0117

| Migration | Area | Observed production evidence | Assessment |
|---|---|---|---|
| 0099 | Canonical domain record store | Canonical record/event tables, append-only triggers and schema-validation trigger present | Present sampled objects |
| 0100 | Domain-record checkpoint manifest | Manifest table and capture/validation functions absent | Missing |
| 0101 | Schema contracts and read models | Owner/contract tables and schema validation function present | Present sampled objects; views, constraints and grants need full comparison |
| 0102 | BP20 surveillance schema contract | Current migration registers a record contract; sampled contract absent. Ledger entry matches historical player-command migration, not current filename | Historical identity conflict; contract absent |
| 0103 | NPC Director audit principal | Exact service principal present | Present |
| 0104 | Chief-term event bridge | Chief-term event table and enqueue trigger function absent | Missing |
| 0105 | BP16 overdue event | `BP16_TASK_OVERDUE` event registration absent | Missing |
| 0106 | Recruit Personnel File contract | `police_personnel/personnel.file` schema contract absent | Missing |
| 0107 | Recruit intake file link | Intake table present; link function absent | Partial |
| 0108 | Existing-person recruit appointment | `accept_recruit_intake` function present | Present sampled function; definition not yet compared |
| 0109 | Offline application event guard | `guard_event_insert()` function present; exact expected trigger attachment not verified | Partial |
| 0110 | Academy approval requirement | `accept_recruit_intake` function present | Present sampled function; definition not yet compared |
| 0111 | Player command compatibility marker | Empty compatibility migration; no independent object expected | No object expected |
| 0112 | Delegated authority lifecycle | Delegated-authority table, index and issue/revoke functions absent | Missing |
| 0113 | Case-owner assignment event | `CASE_OWNER_ASSIGNED` event registration absent | Missing |
| 0114 | Tester identity and isolated actor | All four sampled `sw_test` tables absent | Missing |
| 0115 | OAuth authorization codes | OAuth authorization-code table and index present | Present sampled objects |
| 0116 | BP03 movement API permissions | Movement table/function present; runtime role has SELECT and function EXECUTE but no direct INSERT | Present sampled access pattern |
| 0117 | Uncapped population | Old cap trigger/function and 10,000 constraints remain; replacement accounting function/trigger absent | Not applied |

## Critical blockers

### 1. Historical population-ceiling snapshot (2026-12-17; superseded)

At the time of this read-only snapshot (2026-12-17), the production database still had the following legacy state. This is a dated observation, not current policy; SW-CANON-003 removes the ceiling and migrations 0028/0029 are the source-level retirement. No production migration is implied by this document:
- `sw_core.world_config.living_population_limit` NOT NULL with the 10,000 constraint.
- `sw_people.population_counter.living_included` constrained to at most 10,000.
- `population_cap_guard` on `sw_people.population_state`.
- `sw_people.enforce_population_cap()` present.
- `sw_people.maintain_population_counter()` absent.
- The 0117 replacement accounting trigger absent.

Migration 0117 is therefore not installed in production. A 9,000-resident import must remain blocked until the population model and all prerequisites are reviewed.

### 2. Migration history is incomplete and ambiguous

The inspected ledger has eight entries only. The version-0102 production checksum matches the historical `0102_player_command_authorization_lookup.sql` file (SHA-256 `cfd3fad84c3a5def430736427be8db07b56084be0e857232c84f3bf188abb288`). The production function definition also matches that historical nine-column, invoker-security reader. Do not rewrite or delete this historical evidence.

Current repository migration 0072 defines a different ten-column, definer-security permission reader. Current migration 0102 is a BP20 schema-contract registration. These differences require explicit provenance and forward-correction design.

### 3. Migration 0117 references absent infrastructure

The production check found `sw_ops.world_provisioning_batch` absent. The 0117 script contains optional compatibility handling for that table, but the migration's other prerequisites and the exact live view/function/trigger definitions still require disposable-database replay and schema comparison.

### 4. Opening police cohort is separate from BP03 resident materialisation

The production police cohort is 3, not 500. The seed target is 418 sworn and 82 civilian. BP03 resident import does not create the missing police cohort. Resident and police imports must have separately measured payloads, validation and approvals.

## Safe recovery sequence

No production execution is authorized by this document. The following is a proposed order for review and disposable validation only.

1. **Freeze and inventory:** capture read-only schema, role/grant, trigger, constraint, index, function-definition and migration-ledger snapshots. Record exact database/branch identity and timestamp.
2. **Resolve migration provenance:** map each ledger entry to historical source/checksum and compare each live object with the historical migration that created it. Do not synthesize ledger rows from object presence.
3. **Build a disposable baseline:** reproduce the production schema snapshot in a disposable PostgreSQL instance. Preserve the historical migration-0102 definition as a distinct legacy fact.
4. **Resolve prerequisite foundations:** household, knowledge/claims, checkpoint/recovery, governance and other missing dependencies before downstream writers/readers that depend on them.
5. **Resolve police organisation and staffing:** structure, chief terms, unit command, posts, roster plans, work/rest, attendance, leave and assignment lifecycle.
6. **Resolve authorization:** compare 0072 and historical 0102 semantics; design a reviewed forward migration with tests for player, NPC Director, runtime service, and denied access cases.
7. **Resolve canonical records and BP38:** verify 0099/0101 definitions, add missing 0100/0102 contracts and 0098 subject reference through dependency-safe forward corrections.
8. **Resolve recruitment:** reconcile 0106–0110 contract, application/intake linking, CV assessment, Academy approval and existing-person appointment semantics.
9. **Validate BP03 population model:** replay 0117 against the disposable production-equivalent baseline; test counter correctness, concurrent admissions, rollback, nonnegative values, no upper cap, and compatibility views.
10. **Validate opening cohorts separately:** verify resident seed and 500-person police seed payloads, unique identities, name reservations, personnel category mapping, dwelling allocation and idempotency.
11. **Production preflight:** read-only only; verify exact target branch, schema prerequisites, payload sizes in MB, estimated database growth, rollback plan and backups.
12. **Explicit approval gate:** do not apply migrations, import residents/police, or alter production until the user separately authorizes each production operation.

## Guardrails

- Neon production writes, imports, migrations, schema changes and data mutations require explicit user authorization.
- Before any authorized production import, report exact compressed and uncompressed payload sizes in MB and distinguish those from estimated database growth.
- Preserve BP02 geography records and historical migration evidence.
- Do not create fictional police personnel to fill the production count gap without using the authoritative opening police seed and an approved import plan.
- Render is prohibited for Saltwater.
- Vercel operations remain separately authorization-gated; no builds, deploys, redeploys, upgrades or paid usage without specific authorization and a usage/limit check where possible.
- Prefer GitHub Actions and disposable PostgreSQL for validation; avoid unnecessary builds and repeated low-value tests.
- Never report a migration or blueprint as complete from a table-presence check alone.

## Audit limitations

This document consolidates the read-only checks performed in this audit sequence. It is not a complete line-by-line semantic comparison of every migration 0001–0117. In particular, 0001–0044 have not been fully re-audited in this sequence, and several later migrations have only sampled object checks rather than full definitions, trigger attachment, grants, row-level security, and data invariants. Any status labelled "present" means only the sampled objects were found.

The next technical deliverable is a machine-readable expected-object inventory plus a disposable PostgreSQL reconciliation test that compares live-equivalent objects to migration expectations. Production remains unchanged.
