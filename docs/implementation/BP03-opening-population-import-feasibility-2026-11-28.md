# BP03 opening population import feasibility — 2026-11-28

## Decision

The BP03 source candidates are suitable for a controlled importer design, but **no production population import is authorised or ready**. This is a read-only source/schema audit. No production writes or uploads occurred.

## Source cohorts and authority

| Cohort | Candidates | Compressed source |
|---|---:|---:|
| Civilian resident identities | 9,000 | 253,576 bytes / 0.254 MB |
| Police-person identities | 500 | 14,044 bytes / 0.014 MB |
| Resident dwelling allocation | 9,000 | 244,206 bytes / 0.244 MB |
| **Total** | **9,500 people + 9,000 allocation links** | **511,826 bytes / 0.512 MB** |

The candidate source builders explicitly set `production_import_authorized=false`; the dwelling allocation builder sets `production_seed_authorized=false`. Candidate acceptance is not production import authority. Keep those flags unchanged until the user explicitly authorises a production seed release.

The police-person seed has `personnel_category=null` and says category allocation is pending BP05/BP06 staffing allocation. The 400 sworn / 75 civilian / 25 technical split in the existing BP06 disposable acceptance fixture is test data, not an approved source manifest. Do not copy it into production by assumption.

## Existing materialiser is disposable-only

`runtime/sw_db_001_resident_residence_materializer.py` explicitly refuses any database other than `saltwater_test`. It depends on `sw_test.person_cohort`, `sw_ops.world_provisioning_batch` and a fixture-only assignment table. It is useful as a tested behavioural reference, but **must not be run against production or reused unchanged as the production importer**.

## Authoritative BP03 write path available after migrations

- `sw_people.create_person(...)` creates a canonical person, its committed `PERSON_CREATED` event, an initial unqualified population state and the SW-UNS canonical name reservation.
- Migration 0049 now forwards transaction-local `sw_names.generation_batch_id` into the name reservation, allowing an opening cohort's reservations to remain linked to its exact preflighted SW-UNS manifest.
- `sw_people.set_person_residence(...)` validates an active BP02 address, writes an effective-dated permanent residence and history event, then marks the person as a usual resident through `set_population_qualifications`.
- These controlled functions can support a 9,000-person civilian resident import without creating household composition.

A future resident importer should validate both candidate manifests and all 9,000 address references before writing; record and preflight one SW-UNS generation batch; create all canonical people and residence links in one transaction; and verify exact person/name/residence/population counts. It should fail closed on partial prior materialisation and support exact idempotent replay. It must assert stopped tick-zero bootstrap, empty canonical person/residence state and population counter zero before the first import.

## Household and dwelling boundary

The dwelling allocation manifest is candidate matching data. It does not establish household membership or household composition.

- Canonical BP03 residence currently links a person to a BP02 address, not a BP04 unit.
- BP03 household migration 0051 requires active BP04 `unit_space`, `property_site` and `street_address` records plus an evidence-backed BP04/BP02 address crosswalk.
- The BP04 production release currently stores its 14 compressed datasets archive-only and does not materialise typed property rows.
- The existing source allocation can validate unit/address candidate relationships, but it is not authority to create household rows or infer that a dwelling contains one or more particular people.

Therefore the initial resident import can establish BP02-address residence only. Do not create households. A later household release needs a deliberately scoped typed BP04 residential subset and evidence-adjudicated address crosswalk, or another explicit accepted integration design.

## Police cohort boundary

The 500 police-person candidates must not be silently treated as 500 active personnel without the BP06 category/appointment manifest. The current production migrations provide the player recruit path, while the richer 500-person personnel-cohort provisioning exists only as a disposable proposal/acceptance fixture. A separate governed NPC personnel provisioning path and authoritative category allocation are required before the 500 can be imported as active police-service people.

## Next implementation

1. Finish PostgreSQL 18 execution validation for migrations 0040–0056.
2. Build a production-safe, fail-closed **9,000 civilian resident importer** using the BP03 controlled person and residence functions; keep production disabled while source authority flags are false.
3. Validate it in disposable PostgreSQL with exact row counts, SW-UNS generation-batch linkage, population count 9,000, residence history and idempotent replay.
4. Keep the 500 police cohort separate until BP06 supplies an authoritative category and NPC appointment manifest.
5. Keep household materialisation deferred until typed BP04 residential records and evidence-backed address crosswalk are available.

## Safety and storage

Current accepted BP03 compressed data source remains **511,826 bytes / 0.512 MB**. This is source size, not projected Neon growth. Actual database growth must be measured on disposable PostgreSQL before any production approval. Production upload remains **0 MB**.
