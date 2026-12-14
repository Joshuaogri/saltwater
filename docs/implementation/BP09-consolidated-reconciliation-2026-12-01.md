> **HISTORICAL CONSOLIDATED RECONCILIATION — superseded as BP ownership authority on 2026-12-01 by [SW-CANON-003](../blueprint/decisions/SW-CANON-003-restore-44-blueprint-framework.md).** This crime occurrence evidence is retained and must be mapped to original BP13 Crime Architecture, BP14 Crime Generation and related owners. The former BP09 label is not the active 44-blueprint BP09 Police Resources owner.

# BP09 — Crime Model and Crime Generation: initial reconciliation

**Status:** NOT YET VERIFIED against the three approved gameplay acceptance tests  
**Date:** 1 December 2026  
**Repository:** `Joshuaogri/saltwater`, branch `main`

## 1. Scope

BP09 owns the offence/scenario model and the generation of a coherent crime event. It must establish the crime's hidden truth before investigation, link the occurrence to canonical world actors and location, and ensure each NPC knows only information they could have observed or obtained.

This is the crime-generation foundation only. Investigation actions and case ownership belong to BP10; arrest/custody and later legal outcomes belong to BP12–BP13. Do not create parallel incident, person, property or geography stores.

## 2. Existing implementation found

### 2.1 Scenario archetype catalogue

The repository already contains:
- `data/crime/scenario_catalogue_families_v1.json`
- `data/crime/scenario_catalogue_v1.csv`
- `runtime/crime_scenario_catalogue.py`
- `tests/pkg001/test_crime_scenario_catalogue.py`

The catalogue contains 1,600 distinct scenario archetypes: 16 offence families, each with ten method patterns and ten context patterns. The cross-product produces 100 templates per family. The catalogue describes offence/method/context, motive options and evidence channels; it deliberately does not contain a culprit, perpetrator identity or solution payload.

The catalogue metadata declares three independent evidence paths, an exculpatory or alternative lead, source-bounded NPC knowledge and a solution fixed before investigation. The existing unit tests check catalogue size/uniqueness, deterministic generation from the source JSON, family/method/context coverage and these template-level fairness flags.

### 2.2 Existing world and incident interfaces

- BP03 provides canonical people; BP02 provides canonical spatial identities.
- BP08/BP12 provides persistent incident, incident-party, incident-location, source-link and event-history records.
- The current BP12 incident service handles officer-authorised operational incident intake and read/transition operations.
- BP10 provides field activity and observations, but it is not a crime-occurrence or hidden-solution engine.

## 3. Gaps against the approved acceptance tests

| Test | Existing evidence | Remaining gap | Status |
|---|---|---|---|
| BP09-AT-01 Crime occurrence gameplay | 1,600 scenario archetypes, deterministic occurrence generator, canonical identity adapter and atomic BP12/BP02 persistence writer | End-to-end gameplay acceptance must verify generated occurrence creation and canonical incident/location/party persistence | Not run |
| BP09-AT-02 Case-world integration | Persistent occurrence facts, NPC-specific knowledge, event-backed BP12 parties/location and bounded player fact reader implemented | End-to-end acceptance must verify source-bounded NPC knowledge and cross-domain persistence in disposable PostgreSQL | Not run |
| BP09-AT-03 Fair hidden-truth integrity | Generator fixes truth before play; hidden truth is stored separately; player projections omit culprit/motive/chronology; exact `bingo` reveal is enforced in Python | End-to-end acceptance must verify SQL storage, replay, rollback and no concealed-truth leakage across player/incident reads | Not run |

## 4. Minimum implementation direction

1. Keep the 1,600-entry catalogue as the reusable archetype source; do not expand it into a huge legal taxonomy.
2. Generate one complete hidden case solution before exposing any player-facing brief. Store the hidden solution separately from public incident/case projections.
3. Use canonical person and spatial references supplied by the world; do not invent substitute people or locations.
4. Model each fact with its origin, occurrence/discovery time, source and the NPCs entitled to know it. A witness must not know facts they did not perceive or receive.
5. Require at least three genuinely independent evidence paths and at least one credible alternative or exculpatory lead. Avoid making every clue point directly at the culprit.
6. Link the generated crime to the existing BP08 incident record and preserve source/event lineage. Do not create a parallel incident system.
7. Keep the investigator's questioning open-ended; unusual or indirect questions should be answered from the case ledger rather than a fixed menu of leads.

## 5. Acceptance and change control

The catalogue's current unit tests are useful foundation tests, not passes for BP09-AT-01/02/03. The consolidated dashboard remains Not run until end-to-end acceptance demonstrates occurrence creation, cross-domain consistency and concealed-truth integrity.

All development and acceptance fixtures remain on GitHub `main`. Database acceptance must use disposable PostgreSQL. No production Neon migration, import or write is included in this work.

## 6. First occurrence-generation implementation (2026-12-01)

A deterministic, pure-Python occurrence generator now exists in `runtime/crime_occurrence.py`. It accepts canonical person and location references from a trusted caller, selects one of the existing 1,600 catalogue archetypes, chooses distinct perpetrator/victim/witness identities, fixes motive and chronology before returning the occurrence, and generates three distinct evidence channels plus a separate alternative/exculpatory lead.

The hidden truth is held in a separate immutable value object. The player-facing projection excludes the perpetrator, motive, method truth and chronology; it exposes only occurrence identity, offence, canonical location, affected person and limited fact summaries. NPC fact access is explicitly source-bounded; only the designated witness receives the witness-observation fact. The hidden-truth helper accepts only the exact `bingo` token.

Acceptance coverage is in `tests/pkg001/test_crime_occurrence.py`: deterministic replay, concealed truth, three distinct channels, alternative lead, witness knowledge boundary, canonical references, invalid input rejection and exact reveal token. The disposable PKG-001 workflow now runs both catalogue and occurrence tests when their source/test files change.

**Important boundary:** this is a deterministic domain foundation, not yet a live autonomous city scheduler or persistent crime/case ledger. The caller must still provide canonical world identities and trusted seed/occurrence IDs. BP09-AT-01/02/03 remain Not run until the tests pass and the occurrence is integrated with persistent BP08 incident/source records and player-facing investigation reads. No production Neon changes were made.


## 7. Persistent storage boundary foundation (2026-12-01)

Proposal `0099_bp09_occurrence_storage_boundary.sql` adds a first persistent schema layer after the existing BP02/BP03/BP12 foundations:

- `sw_crime.occurrence` links one occurrence to the canonical BP12 incident, BP02 spatial entity and canonical location reference.
- `sw_crime.occurrence_fact` stores sourced public facts with separate occurrence and discovery ticks.
- `sw_crime.fact_knowledge` stores NPC-specific knowledge separately from the player fact projection.
- `sw_crime.hidden_truth` stores perpetrator, victim, motive, method pattern and chronology outside the player-facing schema.
- `sw_crime.player_occurrence` omits hidden truth and NPC knowledge. `sw_crime.player_facts()` returns only facts discovered by the requested tick and rejects reads beyond the current simulation tick.

Direct table access is revoked from both `sw_game_readonly` and `sw_game_command`; the read-only role receives only the public occurrence view and bounded fact-reader function. The schema is deliberately not yet a complete persistence writer: the trusted adapter that atomically creates the BP12 incident, canonical location/party links, public facts, NPC knowledge and hidden truth remains to be implemented and tested. No BP09 acceptance test is marked Pass on the basis of this schema alone.

The disposable PKG-001 workflow now applies proposal 0099 and runs `tests/pkg001/bp09_occurrence_storage_acceptance.sql`. This checks object presence, role grants, direct hidden-table isolation and rejection of future-tick fact reads. Production Neon remains unchanged.


## 8. Canonical persistence adapter foundation (2026-12-01)

Added `runtime/crime_occurrence_persistence.py` and `tests/pkg001/test_crime_occurrence_persistence.py`. The trusted adapter maps generated string person IDs to distinct canonical BP03 integer identities, verifies that the supplied BP02 location reference matches its spatial identity, derives the witness only from an explicitly designated witness-observation fact, and builds a complete trusted write payload containing the concealed solution and NPC knowledge. It rejects missing/invalid mappings, identity collisions, mismatched locations and invalid spatial IDs. It performs no database I/O and its output must never be returned to player-facing code.

The disposable PKG-001 workflow now runs these adapter tests when either source or test changes. This is a payload-construction foundation only: the atomic PostgreSQL writer that consumes the payload, creates the BP12 incident and event-backed location/party links, and persists facts/knowledge/hidden truth is still outstanding. BP09-AT-01/02/03 remain Not run; no production Neon changes were made.


## 9. Atomic persistence writer implementation (2026-12-01)

Added proposal `0100_bp09_atomic_occurrence_writer.sql` with the trusted SECURITY DEFINER entry point `sw_crime.create_occurrence(jsonb)`. It validates canonical BP03 person IDs and resolves the supplied BP02 reference through `sw_runtime.resolve_bp02_location`; locks by occurrence identity; creates the canonical BP12 incident and event-backed location; links only the victim and designated witness through immutable BP12 party events; then stores facts, NPC knowledge and concealed truth in the same transaction. The perpetrator is deliberately excluded from the ordinary incident party and report projections. Exact replay returns the original incident, while conflicting identity/truth data is rejected. Execution is granted to `sw_game_command` only; no player read role can invoke the writer.

Added `tests/pkg001/bp09_occurrence_writer_acceptance.sql` to exercise the positive path, canonical incident/location/party linkage, witness-only knowledge, discovery-time read boundary, concealed-truth separation, exact replay, conflicting replay rejection and invalid-person rollback. The disposable PKG-001 workflow applies proposal 0100 after 0099 and runs this end-to-end test after BP12 activates the disposable simulation. The first workflow attempt exposed a faulty Python test fixture that duplicated a mapping for a person not necessarily involved in the generated case; the fixture has been corrected to target two actual occurrence participants. A fresh CI result is pending. No BP09 acceptance pass is claimed until the SQL and integrated tests complete. BP09-AT-01/02/03 remain Not run. No production Neon changes were made.


## 10. Trusted PostgreSQL runtime service (2026-12-01)

Added `runtime/bp09_crime_occurrence_service.py`, a trusted persistence boundary that accepts a generated `CrimeOccurrence`, maps its identities through the canonical payload adapter, invokes `sw_crime.create_occurrence(jsonb)` on the supplied trusted PostgreSQL connection, and returns only the safe player brief at the requested simulation tick. The hidden solution remains local to the trusted call and is not attached to the result or logged. The service rejects invalid canonical mappings before opening a database connection, rejects an invalid writer result, and relies on the SQL function's atomic transaction for persistence. Six tests in `tests/pkg001/test_bp09_crime_occurrence_service.py` cover safe projection, discovery-time filtering, invalid writer results, invalid identity mappings, pre-occurrence projection rejection and future-tick projection denial. The service requires an injected trusted simulation-clock provider; it defaults the player projection to the current tick and rejects any requested tick beyond it, preventing the in-memory generated occurrence from bypassing the SQL reader's future-tick boundary. The test's module import was corrected to the actual `runtime.bp09_crime_occurrence_service` module and is included in PKG-001. Current disposable workflow [46660066419](https://github.com/Joshuaogri/saltwater/actions/runs/46660066419) is queued after an earlier BP02 package-build job remained in progress; no SQL acceptance result is claimed yet. BP09-AT-01/02/03 remain Not run until integrated database validation passes. No production Neon changes were made.


## 11. Disposable database foundation ordering correction (2026-12-01)

The first full disposable run after the BP09 service integration completed the BP02 operational package build successfully, then stopped during foundation application because BP03 migration `0053` requires the individual-simulation state introduced by migration `0052`. The workflow had applied the earlier BP03 population/residence foundations but omitted `0052`. The PKG-001 workflow now applies `0052_bp03_individual_simulation_promotion.sql` before `0053_bp03_person_routines_and_movement.sql`, while retaining the required order that installs `0056` only after the routine/movement relations exist and before any routine/movement records are created. This is a disposable-workflow ordering fix; no production database was touched. The corrected run must still pass before BP09 acceptance statuses change.


## 12. Migration-order failure diagnosis and current-main verification (2026-12-01)

The failed disposable run [46660066419](https://github.com/Joshuaogri/saltwater/actions/runs/46660066419) stopped before any BP09 acceptance step. Its job log shows migration 0053 failed its prerequisite check because `sw_people.person_simulation_state` was absent. Inspection of the workflow revision used by that run showed that it invoked 0053 without first invoking migration 0052. The current `main` workflow now explicitly applies `0052_bp03_individual_simulation_promotion.sql` immediately before `0053_bp03_person_routines_and_movement.sql`; a dependency comment was committed to the workflow to trigger a fresh disposable run. This is a workflow-order repair, not a BP09 feature change. The fresh run must complete before BP09-AT-01/02/03 can be marked Pass. Production Neon remains unchanged.


## 13. Canonical geography root assertion correction (2026-12-01)

The PKG-001 run [46712934006](https://github.com/Joshuaogri/saltwater/actions/runs/46712934006) reached the general database acceptance check and stopped before any BP09 test. The historical workflow revision incorrectly counted every geographic entity of kinds 1 and 2 as a root; the operational geography package legitimately contains 4,914 child identities in addition to the two canonical sovereign/city roots. The test now asserts the two roots by their stable canonical entity codes and independently verifies their parentless version-one records; it no longer treats all entities of those kinds as roots. The test file is now included in the PKG-001 push trigger so this correction receives a fresh disposable run. The later run on the corrected test must complete before BP09-AT-01/02/03 are marked Pass. Production Neon remains unchanged.


## 14. Canonical geography hierarchy assertion correction (2026-12-01)

The follow-up disposable run [46714606504](https://github.com/Joshuaogri/saltwater/actions/runs/46714606504) passed the BP02 operational package build and foundation/migration application, then failed the general PKG-001 database acceptance test. Inspection of proposal 0002 established the intended canonical hierarchy: `saltwater-state` is parentless and `saltwater-city` is a child of the state. The earlier assertion incorrectly required both entities to have null parents. Corrected `tests/pkg001/database_acceptance.sql` to verify the sovereign root and explicit city-to-state parent relationship. This is a test-only correction; the canonical seed and production data are unchanged. BP09 tests were not reached and BP09-AT-01/02/03 remain Not run until a fresh integrated disposable run passes. Production Neon remains unchanged.


## 15. Geography identity-map fixture collision and correction (2026-12-01)

PKG-001 run [46753677526](https://github.com/Joshuaogri/saltwater/actions/runs/46753677526) passed the operational BP02 package build, foundation and PKG-001 migrations, BP42 permission-reader check, and general `database_acceptance.sql`. It failed at `tests/pkg001/geography_identity_map_acceptance.sql` while inserting the first version because the canonical display name `Westgate` was already permanently reserved by the operational geography package. This is a disposable fixture namespace collision, not a BP09 occurrence failure. The fixture now prefixes all 100 synthetic identity-map display names with `PKG001 ` after loading its expected rows, preventing collisions with source-backed canonical names while preserving parent links and the independent `Saltwater` root ambiguity check. A fresh run must verify the correction; BP09 acceptance steps were skipped in run 46753677526 and BP09-AT-01/02/03 remain Not run. No production Neon changes were made.


## 16. Geography identity-map fixture anonymous-block delimiter correction (2026-12-01)

PKG-001 run [46754609819](https://github.com/Joshuaogri/saltwater/actions/runs/46754609819) completed BP02 package construction, foundation and PKG-001 migrations, BP42 permission-reader verification, and general database acceptance successfully. It then failed before identity-map materialisation because the first anonymous PL/pgSQL block in `tests/pkg001/geography_identity_map_acceptance.sql` terminated with `END $;`, producing PostgreSQL syntax error near the following `BEGIN`/block boundary. Corrected the delimiter to `END $$;` in commit `3aaee314af5c4ccfd153bba334d5b4311d766100`. No geography source data or production database was changed. BP09 storage, catalogue, persistence and atomic-writer checks were skipped in that run and remain unverified until the next integrated disposable run passes.


## 17. PKG-001 progress and recruit-entry fixture provenance correction (2026-12-01)

Integrated PKG-001 run [46755871943](https://github.com/Joshuaogri/saltwater/actions/runs/46755871943) completed the BP02 operational geography package build, applied foundation and PKG-001 migrations to disposable PostgreSQL, passed BP42 permission-reader verification and general database acceptance, materialised the SW-GEO-V1 identity map, and passed `bp09_occurrence_storage_acceptance.sql`. The latter confirms the occurrence-storage/player-hidden-truth boundary at the database acceptance layer.

The run then failed at `tests/pkg001/recruit_entry_acceptance.sql`: its manually seeded supervisor `PERSONNEL_APPOINTED` event lacked the `authorised_by_principal_id` attribute required by the production provenance trigger `sync_recruit_person_name()`. Corrected only the disposable fixture in commit `503f10121d6d0e56903337b5fa790670727d77fb` by adding the already-created fixture approver principal to the event attributes. The trigger was not weakened, and no production data was changed.

Because the recruit-entry step failed, later BP06/BP07/BP08 and BP09 acceptance steps were skipped. In particular, BP09 catalogue, occurrence-generation, canonical-payload mapping, trusted persistence-service and atomic-writer/BP12 integration checks remain unverified in this integrated run. The BP09 storage boundary has passed, but BP09 as a whole is not yet complete. Re-run the integrated disposable workflow from the corrected `main` commit before claiming broader acceptance. Production Neon remains unchanged.
