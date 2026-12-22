# BP06 production-Neon restoration reconciliation — 20 December 2026

**Repository:** `Joshuaogri/saltwater`, `main`  
**Audited HEAD:** `25c7232a566a3d9f5cc617be23a43500fb331835`  
**Neon:** project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Disposition:** source recovered; BP06 production schema not yet installed; extraction and dependency reconciliation required.

## 1. Live Neon baseline

Read-only catalogue inspection after BP05 confirms:

- `sw_police` is owned by `sw_police_owner` and currently contains BP05 structural-core relations only (27 BP05 base tables/views plus its BP05 ledger; no BP06 dossier/service relations).
- `sw_police.personnel`, `personnel_service_engagement`, `personnel_service_event`, `service_number_history`, `personnel_supervision_link` and `personnel_file_reference` are absent.
- Related owner schemas `sw_auth`, `sw_player`, `sw_hr`, `sw_career`, `sw_professional_standards`, `sw_training` and `sw_units` are absent. Do not create empty schemas to satisfy historical proposal references.
- Database size at audit: **125,943,808 bytes**. This is the baseline to re-read immediately before any later production apply; it is not a write authorisation.
- BP03's 9,000-person population is already in production. BP06 must reference existing BP03 person IDs and must not create duplicate people.

## 2. Authoritative BP06 scope

The active source is `docs/blueprint/divisions/BP-06-POLICE-PERSONNEL.md`, not the historical BP06–BP15 consolidation.

BP06 owns the police personnel dossier, service engagement/history, service identifiers, personnel category, effective-dated supervision facts, personnel-file reference index and personnel-facing projections. BP03 remains canonical person identity/population; BP05 owns hierarchy/rank/position/establishment; BP07 owns career; BP08 owns units/deployment; BP31 conduct findings; BP32 qualification/training; BP33 HR/recruitment/leave; BP37 time; BP38 records; BP39 recovery; BP42 permissions.

The PERS-001–PERS-030 evidence matrix reports 30/30 verified at their named disposable-test boundaries. That is not whole-spec closure: the original BP06 specification and its crosswalk retain prose-scope, owner-interface and completeness questions. Preserve those distinctions.

## 3. Historical source recovery and hazards

The historical source commit `7b4bb87ecf4d77b1520f34167883da344e2bf5c7` contains these BP06-owned proposal files:

- `0024_bp06_personnel_service_records.sql`
- `0033_bp06_opening_personnel_cohort.sql`
- `0071_bp06_temporal_personnel_reporting_readers.sql`
- `0096_bp06_controlled_npc_substantive_rank_assignment.sql`
- `0097_bp06_npc_recruit_and_career_progression.sql`
- `0098_bp06_qualification_reference_and_role_gate.sql`
- `0112_bp06_effective_tick_workforce_reconciliation.sql`
- `0116_bp06_controlled_service_number_replacement.sql`
- `0209_bp06_bp31_authorised_conduct_outcome_reader.sql`
- `0211_bp06_controlled_rehire_service_appointment.sql`
- `0212_bp06_backdated_service_event_correction.sql`
- `0213_bp06_bp42_restricted_personnel_file_reader.sql`
- `0214_bp06_purpose_filtered_directory_export.sql`
- `0215_bp06_upstream_status_conflict_reader.sql`
- `0216_bp06_personnel_completeness_reader.sql`
- `0217_bp06_bp30_qualification_approval_reference_support.sql`
- `0233_bp06_personnel_file_reference_index.sql`

The historical `0004_recruit_entry.sql` contains the original `sw_police.personnel` base table, but it is not a safe BP06 migration to replay. It also creates schemas, player profile/intake, career episode/lifecycle objects and recruitment writers. Replaying it would collide with the already installed BP05-owned `sw_police` schema and mix BP06 with BP07, player identity and authentication ownership.

The historical BP06 proposals also cannot be replayed wholesale:
- `0024` references `sw_auth.principal` for supervisor authorisation and has a trigger coupling service events to BP03 population qualification updates.
- `0033` rewrites the shared runtime event guard and is an opening-cohort bootstrap change; it is not part of the durable BP06 schema baseline.
- `0096`–`0098` couple to BP07 career, BP32 qualifications and runtime/player interfaces.
- `0112` reads BP08 unit membership and BP33 employment ledgers.
- `0209`, `0213` and `0214` require BP31/BP42 permission and audit interfaces.
- `0215` requires BP33 HR records; `0071` requires BP07 career/post records.
- `0233` is a BP06-owned metadata-only file-reference index and should be retained, but only after its required BP06 and core event contracts are established.

## 4. Safe extraction sequence

1. Recover the original BP06-owned base dossier and service-record SQL from the historical commit into an independent `db/domain-migrations/bp06/` stream. Extract only BP06-owned structures from `0004`; do not replay the mixed proposal or recreate schemas.
2. Reconcile the base dossier against the current BP03 person key, BP05 structure and BP05 owner/grant model. Retain one canonical person reference; do not duplicate person identity, career episodes, recruitment intake, payroll or HR ledgers.
3. Build the minimal BP06 durable core first: personnel dossier, service engagement, append-preserving service events, service-number history and effective-dated personnel supervision links. Use bounded actor/authority/source references where the authentication owner schema is not yet installed; do not invent `sw_auth` tables or weaken BP42's future enforcement.
4. Reconcile the BP03 population-qualification writer and runtime event guard as explicit owner interfaces. Do not silently replace shared BP03/BP35/BP37 runtime functions.
5. Keep BP07/BP08/BP31/BP32/BP33/BP42 integrations in separately gated migrations until their authoritative owner contracts exist. Do not create empty schemas or stub tables to make historical SQL compile.
6. Add the metadata-only personnel-file reference index and BP06-owned read projections after the core schema is stable. Preserve all PERS tests and add acceptance for any extraction changes.
7. Validate the complete BP06 core migration stream on disposable PostgreSQL 18, including checksum/fingerprint, owner/grant boundaries, exact replay, rollback, temporal history, BP03 population non-duplication and all available BP06 acceptance fixtures.
8. Only after disposable validation, prepare a read-only production preflight and report exact SQL payload size, measured disposable DB growth, current production DB size and projected production size. Production apply is a separate explicitly authorised operation.

## 5. Explicit exclusions from the first schema apply

- No 500-person opening cohort import or any other personnel seed.
- No creation of new BP03 people, no population counter changes and no filling of BP05's 524 vacant posts.
- No BP07 career episode, rank assignment or BP08 unit membership.
- No applicant/recruitment campaign, HR, payroll, academy, conduct case-management or permission-engine subsystem.
- No changes to BP01–BP05 ledgers or historical migrations.

The opening 500-person cohort, if later approved, is a separately measured deterministic import from the canonical BP03 population and must not be inferred from vacancies.

## 6. Verification boundary

This document records source and dependency findings only. It does not claim BP06 has been installed, does not alter production Neon, and does not authorise a production migration or personnel import.
