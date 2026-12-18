# BP03 clean-schema replacement plan

Date: 2026-12-18
Repository: Joshuaogri/saltwater
Target branch: bp03-clean-schema-integration

## Decision

BP03 is to receive a genuinely new, self-owned schema. The existing BP03 implementation spread across `sw_people` is a legacy implementation, not the target design. The replacement must not be another compatibility layer over the legacy BP03 tables.

The replacement is built and validated away from production first. Existing production data is migrated into the new schema with identity and provenance preserved. Only after validation and an explicit production cutover authorization may the legacy BP03-owned tables be removed.

## Ownership boundary

The new schema is `sw_bp03`. It owns all civilian/person-domain records and BP03-specific services. Shared platform services remain shared dependencies, not duplicated:

- `sw_core.simulation_event` and `sw_core.event_type`: event journal.
- `sw_runtime.state`: world tick and runtime lifecycle.
- `sw_geo.bp02_address` and BP02 parcel/road references: authoritative geography.
- `sw_names`: canonical name reservation service.
- `sw_auth` / execution roles: authentication and authorization infrastructure.

BP03 must not create a second runtime, event journal, geography authority, or name registry.

## Clean target model

The new schema is designed around the following cohesive entities. Names are target names, not claims that these relations already exist.

| Area | Target relations | Purpose |
|---|---|---|
| Identity | `person`, `person_external_reference` | Canonical civilian/person identity, stable IDs, source identity and deduplication |
| Population | `person_lifecycle`, `person_qualification`, `population_qualification_event`, `population_summary` | Living/deceased state, usual-resident/present/police-service inclusion and auditable qualification changes |
| Household | `household`, `household_membership` | Household identity, membership, head/member role and effective dates |
| Residence | `person_residence`, `residence_event` | Current and historical permanent/temporary/institutional address assignments |
| Simulation | `person_simulation_profile`, `person_simulation_event` | Simulation detail level, promotion and sourced person-specific state changes |
| Routine and movement | `person_routine`, `person_movement` | Effective-dated schedules and chronological location transitions |
| Knowledge | `person_knowledge` | What a person knows, source event, acquisition tick and confidence |
| Attributes | `person_attribute_claim` | Sourced, effective-dated claims with confidence, dispute and supersession |
| Geography crosswalk | `address_reference` | Stable BP03 references to active BP02 address/parcel identities; BP02 remains authoritative |

## Design rules

1. Every BP03-owned table lives in `sw_bp03`; do not add new BP03 domain tables to `sw_people`.
2. Keep the existing production person IDs when migrating. The data move is an identity-preserving migration, not a new 9,000-person import.
3. Retain original source references, event IDs, effective ticks, recorded timestamps and provenance. Never fabricate missing history.
4. Use foreign keys to shared platform identities and event records; do not copy their authoritative rows into BP03.
5. Every write API validates bounded provenance, uses transaction-safe idempotency, and rejects conflicting source-reference replays.
6. History, movement, knowledge and attribute claims are append-only. Corrections are new sourced records with explicit supersession.
7. Enforce one current residence per person and valid active BP02 address references.
8. Household membership and residence are separate concepts: membership does not silently assign an address.
9. Population accounting is a derived union of the configured inclusion qualifications, not an opening-target or hard-cap rule.
10. Use least-privilege grants: command role executes approved writer functions; read-only role receives SELECT on approved views/tables; neither role gets direct table mutation.
11. No application or gameplay mechanics are added as part of this schema replacement.
12. No production schema/data is dropped or modified during design, build or disposable validation.

## Existing data to carry forward

The last read-only production audit (2026-12-18) reported:

- 9,003 canonical people in `sw_people.person`.
- 9,000 usual civilian residents.
- 9,000 current residence records and 9,000 residence-history records in legacy `sw_people` residence tables.
- Population counter: 9,003.
- 420 active BP02 addresses and 420 active parcels.
- Runtime running at tick 56 with player present and bootstrap closed.

These are the baseline figures for a new read-only preflight. They must be freshly rechecked before any production cutover; they are not permission to write production.

## Legacy-to-new mapping

| Legacy source | New owner | Migration rule |
|---|---|---|
| `sw_people.person` | `sw_bp03.person` | Preserve person_id and all canonical identity fields |
| `sw_people.population_state` | `sw_bp03.person_lifecycle` + `person_qualification` | Preserve lifecycle and all inclusion flags; reconcile population count |
| `sw_people.population_qualification_history` | `sw_bp03.population_qualification_event` | Preserve event IDs and historical values |
| `sw_people.person_residence` | `sw_bp03.person_residence` | Preserve residence IDs, person/address refs, source refs, event IDs and ticks |
| `sw_people.person_residence_history` | `sw_bp03.residence_event` | Preserve event IDs, history and provenance |
| Legacy household tables (where present) | `sw_bp03.household`, `household_membership` | Preserve IDs, relationships and validity; do not infer missing membership |
| `sw_people.person_simulation_state/history` and promotion | `sw_bp03.person_simulation_profile/event` | Preserve detail tier, promotion and event history |
| `sw_people.person_routine` | `sw_bp03.person_routine` | Preserve routine IDs, schedules, validity, source refs and event IDs |
| `sw_people.person_movement_event` | `sw_bp03.person_movement` | Preserve movement IDs, chronology, confidence and provenance |
| `sw_people.person_knowledge_item` | `sw_bp03.person_knowledge` | Preserve knowledge IDs, source events, acquisition ticks and confidence |
| `sw_people.person_attribute_claim` | `sw_bp03.person_attribute_claim` | Preserve claim IDs, supersession chain, evidence and provenance |
| BP02 geography | shared FK/reference | Do not duplicate or rewrite BP02 geography |

## Current implementation evidence\n\n- Migration `0118_bp03_clean_residence_namespace.sql` has been rewritten from a residence-only patch into a clean-install schema for 17 BP03 tables, 6 read views, append-only evidence triggers, constraints and indexes.\n- The schema was executed successfully on the isolated Neon validation branch `br-icy-resonance-bdy3nyxl` under temporary schema name `sw_bp03_v2_test`; the validation reported 17 tables, 6 views, 8 non-internal triggers, 286 constraints and 45 indexes.\n- Migration `0119_bp03_identity_preserving_transfer.sql` was then executed successfully against that isolated branch snapshot. It copied 9,003 people, 9,003 lifecycle rows, 9,003 qualification rows, 9,000 current residences, 9,000 residence-history events, 9,003 simulation profiles and all 56 movement records.\n- Exact row-by-row comparisons for person identity, lifecycle, qualification, residence and residence-history data returned zero mismatches. The population counter transferred as 9,003.\n- The transfer run initially exposed a legacy singleton-key type mismatch (smallint versus boolean); the source comparison was corrected to use the legacy key value `1`, and the rerun passed.\n- This proves clean DDL creation and this snapshot's data-copy behavior only. It does not yet prove writer-function behavior, runtime integration, caller compatibility, all optional legacy datasets, or production readiness.\n- The validation branch is not production. No production schema or records were changed.\n\n- Migration `0120_bp03_native_population_residence_writers.sql` adds BP03-native population qualification, residence assignment and residence-ending functions. It does not call the legacy `sw_people` writer functions.\n- These functions were installed on the isolated validation schema and exercised: a new residence was assigned, exact source-reference replay returned the same residence ID, ending the residence wrote history, and the population counter remained 9,003.\n- The first writer test exposed a missing default for new residence status. The clean-install migration was corrected to default new residence rows to `current`; the isolated test then passed.\n- The writer test was on a disposable branch and its temporary test data is not production data.\n\n- Migration `0121_bp03_native_household_writers.sql` adds BP03-owned evidence-backed BP04/BP02 address crosswalk storage and five native functions: link address, create household, add member, end membership and close household.\n- The migration DDL installed successfully in the isolated clean-schema namespace. Its first preflight correctly exposed that the validation snapshot does not contain BP04 property tables. The migration was adjusted so schema installation does not pretend those BP04 dependencies exist; household operations still require the real BP04 tables at call time.\n- Household function behavior is therefore **not yet validated**. A full integration test requires the BP04 property schema and test dwelling/address records; no fake BP04 records were used.\n\n- Migration `0122_bp03_native_simulation_routine_movement_writers.sql` adds native detail-tier changes, permanent relevance promotion, routine recording and movement recording. It installs successfully in the isolated clean-schema namespace.\n- Isolated functional checks passed for tier change, permanent tier-3 promotion, routine write and exact source-reference replay, and movement write and exact source-reference replay. The test produced one promotion, one routine row and one movement row; the person ended at detail tier 3. These are validation-only writes on the isolated branch.\n- The promotion test also verifies that the promotion path invokes the tier writer and records both events. Full negative-path and concurrency testing remains outstanding.\n\n- Migration `0123_bp03_native_knowledge_attribute_writers.sql` adds clean-schema native sourced-knowledge acquisition and append-only, effective-dated attribute claims. It reuses the immutable evidence triggers and current-state views already defined by 0118 rather than duplicating them.\n- Isolated functional validation passed: one knowledge record was written and exact source replay returned its original identity; an initial preferred-name claim and a sourced superseding claim were recorded; replay returned the original replacement identity; the current-claim view selected only the confirmed successor. Test writes occurred only in the isolated validation namespace.\n- Negative-path and concurrency coverage for knowledge/claims remains part of the final regression suite.\n\n## Required delivery sequence

1. Freeze the target schema contract and enumerate every legacy BP03-owned table, view, function, trigger, index, sequence and grant.
2. Implement a single clean-install migration that creates the complete `sw_bp03` domain without depending on legacy BP03 tables.
3. Implement a separate, explicit data-transfer migration that copies existing rows into the new schema, preserving primary keys and sequence positions. It must be safe to validate repeatedly in disposable databases and must fail on any mismatch.
4. Rewrite BP03 runtime/importer and all repository callers to use the new schema. Do not leave hidden reads/writes to legacy BP03 relations.
5. Run clean-install tests, full data-transfer tests, exact row-by-row comparison, replay/conflict tests, permission tests, and integration tests on a disposable copy of the production branch.
6. Produce a cutover manifest listing exactly which legacy BP03 objects will be removed and which shared objects must remain.
7. Recheck production counts, runtime state, database size and backup/recovery point. Report the exact migration payload size in MB.
8. Obtain explicit authorization for the production replacement operation. No production write or deletion before that authorization.
9. Apply the new schema and data transfer in a controlled transaction/maintenance window, switch callers, verify runtime, then drop only enumerated legacy BP03-owned objects.
10. Keep a tested rollback/recovery path until post-cutover acceptance is complete.

## Explicit non-goals

- Do not import another 9,000 residents.
- Do not delete canonical people, police personnel, event journal, runtime, BP02 geography, SW-UNS, authentication or shared platform objects.
- Do not replay migration 0056 against the running production world.
- Do not modify Neon production during this plan.
- Do not deploy or invoke Vercel or Render.

## Acceptance gate

BP03 is not production-ready until all new-schema and transfer tests pass, all repository callers use the new owner schema, every legacy BP03-owned object is accounted for, production baseline data matches exactly after transfer, and the explicit production cutover is authorized.


## Migration 0125 — shared name registry adapter

Added `db/migrations/0125_bp03_shared_name_registry_adapter.sql`. The existing `sw_names.guard_reservation()` policy is retained, including normalized-name verification, global exact/fuzzy uniqueness, generator-manifest validation, canonical-name uniqueness, and geographic root exceptions. Person identity validation now checks the clean `sw_bp03.person` namespace first and retains legacy `sw_people.person` fallback for identities not yet transferred.

Isolated Neon validation on branch `bp03-live-residence-preservation-validation-20261218` installed the migration successfully. A canonical reservation for a test person present only in `sw_bp03.person` was accepted in the global namespace. This verifies the previously failing name-registry dependency at trigger level; it is not yet a full `create_person` end-to-end test against the complete clean BP03 schema. The test was isolated from production.


## Migration 0126 — death replay provenance

Added `db/migrations/0126_bp03_person_death_replay_integrity.sql`. The prior death writer returned success for any request once a person was already marked deceased, even if the new request supplied different provenance. The replacement accepts only an exact replay of the source reference, actor, reason and recorded death event; conflicting repeat requests are rejected. First-time death processing retains the requirement to end current household membership and residence before death and updates qualification/lifecycle state through the shared event stream. This migration is authored on the feature branch; isolated functional execution remains outstanding.


## Migration 0126 — isolated functional validation

Installed migration 0126 against the isolated BP03 validation schema (schema-qualified copy of the migration on the existing live-data validation branch). The death writer successfully processed a test death for person 3, returned the unchanged living-population count of 9,003, and accepted an exact replay with the same source reference, actor and reason. A replay with different source provenance was rejected as expected. No production branch was modified. This validates the already-deceased replay branch and the first-time death update path for a person without current residence or household membership; it does not yet exercise the guard rejection for a person with an active residence or membership.


## Disposable importer workflow integration

Updated `.github/workflows/bp03-resident-materialisation.yml` so the canonical disposable importer path installs migrations 0120–0126 immediately after the clean BP03 schema migration 0118. Added those migration files to the workflow path filters. The 0119 live-data transfer is intentionally not run in this clean seed-import workflow: it is a separate identity-preserving legacy-to-clean transfer path and must not be applied to an empty seed-import target. This aligns disposable schema setup with the current native writer stack without touching production. No workflow run was observed for the workflow-file commit at the time of this note.
