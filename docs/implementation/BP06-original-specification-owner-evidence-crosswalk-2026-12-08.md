# BP06 original specification → owner-system evidence crosswalk

Date: 2026-12-08  
Branch: `main`  
Purpose: close BP06 against the original 52→44 source requirements without rebuilding BP06 or claiming that the 30 PERS scenarios alone satisfy the whole specification.

## Authoritative ownership

| Source requirement | BP06 responsibility | Other owner responsibility | Existing evidence / disposition |
|---|---|---|---|
| S03.R01, S03.R05, S03.T03 — population and police subset | Maintain police-personnel subset references and reconcile personnel counts to canonical people | BP03 owns unique-person population ledger and atomic 10,000 cap; BP01 owns baseline | `opening_personnel_cohort_acceptance.sql`, PERS-021/PERS-028, BP03 population-cap and BP39 recovery tests. Personnel provisioning explicitly does not create BP07 career appointments or BP08 memberships. **Covered by owner tests; no second population ledger.** |
| S08.R01, S08.R03 — police employment lifecycle | Police-specific appointment, service category, status, service history and separation references | BP33 owns general employment, leave and attendance; BP07 owns police career progression; BP04 owns business employment | `0024_bp06_personnel_service_records.sql`, `opening_personnel_cohort_acceptance.sql`, BP33 minimum HR/leave acceptance and PERS-001–030. **Core lifecycle covered; exact category × appointment × state × authority table still needs explicit final assertion.** |
| S23.R01–R04, S23.T01 — police service governance | Individual personnel identity linkage, reporting/supervision, service standing and authority-bearing personnel state | BP05 owns organisation, posts, ranks, command and delegation; BP07 owns career rules; BP30 governance; BP31 conduct; BP32 qualification; BP33 HR; BP42 access | BP05 49/49 completion; BP06 service-record schema, controlled supervision writers, BP42 restricted file reader, PERS-001–030. **Ownership split is implemented; residual negative tests must be mapped, not duplicated.** |
| S24.R01–R03, S24.T01 — police personnel and career simulation | Personnel dossier and service record; supply eligibility inputs | BP07 owns rank/career progression and retirement; BP08 duty assignment; BP09 equipment; BP32 training and qualification; BP33 leave/employment | NPC recruit progression acceptance, qualification eligibility acceptance, PERS-008 end-to-end award expiry and appointment gate, BP08 roster eligibility tests. **Core integration evidence exists; verify all applicable negative eligibility cases in owner test crosswalk.** |
| S25.R01–R03, S25.T01 — roster and deployment | Provide authoritative personnel identity/service status and eligibility references only | BP08 owns roster and deployment; BP09 assets; BP10 patrol activity; BP11 field execution; BP33 actual leave/attendance; BP37 canonical clock | BP08 roster/availability acceptance and BP06/BP33 temporal status readers. **No BP06 roster or deployment subsystem required.** |
| S44.R02 — player workflow | Expose personnel operations through the authorised text command interface | BP40 owns laptop/text interface; BP01 owns runtime orchestration; BP43 test governance | BP40 workflow/interface acceptance is the owner proof. **No BP06 UI duplication.** |

## BP06-owned implementation inventory

- `db/proposals/0024_bp06_personnel_service_records.sql`: category-constrained engagements, service states, effective-dated service events, personnel service current reader, reporting/supervision records and controlled transition functions.
- `db/proposals/0213_bp06_bp42_restricted_personnel_file_reader.sql`: restricted personnel-file reader behind BP42.
- `db/proposals/0214_bp06_purpose_filtered_directory_export.sql`: purpose-filtered directory projection.
- `db/proposals/0215_bp06_upstream_status_conflict_reader.sql`: cross-owner status disagreement detection.
- `db/proposals/0216_bp06_personnel_completeness_reader.sql`: missing/inconsistent identity, appointment, provenance, effective-date and service-number diagnostics.
- `db/proposals/0233_bp06_personnel_file_reference_index.sql`: metadata-only logical personnel-file reference index; owner documents/payloads remain in source domains.
- `tests/pkg001/opening_personnel_cohort_acceptance.sql`, `bp06_npc_recruit_progression_acceptance.sql`, `bp06_qualification_eligibility_acceptance.sql`, `bp06_restricted_personnel_file_acceptance.sql`, `bp06_personnel_file_index_acceptance.sql` and the PERS-001–030 catalogue.

## Material boundary decisions

1. BP06 stores no diagnosis, medical record, investigation evidence, training source document, payroll payload or duplicate owner-domain content. Fitness/medical data is not an activated game requirement. If a future approved feature needs fitness-for-duty, only a minimal outcome/reference should cross the owner boundary.
2. BP33 remains authoritative for ordinary leave and attendance; BP08 consumes availability for roster eligibility. BP06 reflects service state, not a second HR ledger.
3. Mentor and assessor are optional typed supervision relationships in the current schema. Line, acting and recruit supervision are core and have acceptance coverage. Do not treat unused optional relationships as a new subsystem requirement.
4. Contractor is an allowed service-engagement category in the schema but is not silently treated as sworn police authority. Sworn supervisory authority is explicitly constrained to active established sworn officers. The final category/appointment/state/authority matrix must assert the permitted and prohibited combinations.
5. Personnel file references are metadata-only pointers with BP42 access, BP38 retention references, provenance, version and append-only history. They do not copy source documents.

## Remaining closure gates

| Gate | Required evidence | Status |
|---|---|---|
| PERS scenario catalogue | All PERS-001–030 individually verified | **PASS — 30/30**; PERS-008 end-to-end evidence is PKG-001 run [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846). |
| Personnel-file index | Disposable PostgreSQL test for authorised write/read, explicit deny, exact idempotency, append-only history, provenance and no payload columns | **PASS** — metadata-only file-index acceptance passed as step 31 in successful full PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). Checks include authorised write/read, explicit deny, exact idempotency, append-only history, event provenance, ACL boundaries and absence of payload columns. |
| Category/appointment/authority matrix | Assert every supported category and appointment type, service-state boundaries, sworn-only supervisory/operational authority and contractor/civilian exclusion from sworn authority | **PASS at the approved opening-cohort boundary** — category/appointment/state vocabulary, primary-appointment overlap, recruit-entry classification and sworn-only line/acting supervision passed step 32 of full PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). Opening-cohort mapping is `sworn_officer` → `direct_entry` and `civilian_employee` → `civilian_appointment`. Future schema-supported categories remain inactive unless separately approved. |
| Residual edge-case mapping | Map overlapping appointment, leave/suspension roster staleness, revoked source qualification and restore-position mismatch to the existing BP07/BP08/BP32/BP33/BP39/BP42 owner acceptance; add only uncovered assertions | **PASS — owner-boundary evidence reconciled** — leave/roster availability, attendance reconciliation, BP32 source revocation/expiry, BP39 mismatched restored tick, BP42 access revocation, acting-supervisor overlap/expiry and BP06 recovery continuity are covered by their owning acceptance tests, all included in successful PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). No duplicate owner subsystem is required. |
| Formal BP06 closure | All original requirements mapped to passing BP06 or owner acceptance; stale summaries reconciled | **CLOSED — 2026-12-08**. All listed closure gates passed in full PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161); the original PERS catalogue, full-spec owner crosswalk, new file-index acceptance and category/authority acceptance are reconciled. |

No production Neon migration, import, seed or write is authorised by this crosswalk.

## Refined residual-edge evidence mapping

The following owner acceptance files were inspected on `main` and are the correct evidence sources; BP06 should not duplicate their owner logic:

| Edge case | Existing owner evidence | What it establishes | Residual BP06 action |
|---|---|---|---|
| Leave and availability must block new operational assignment | `bp06_qualification_eligibility_acceptance.sql`; `bp08_bp33_roster_availability_acceptance.sql`; `bp08_full_shift_leave_coverage_acceptance.sql` | BP06 qualification/appointment gate rejects an appointment while on leave; BP08 roster candidate reader consumes BP33 employment availability and approved-leave state. | Confirmed in successful PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161); no BP06 leave ledger is needed. |
| Actual attendance versus planned assignment | `bp08_assignment_attendance_reconciliation_acceptance.sql`; `bp08_bp33_roster_attendance_evidence_acceptance.sql` | BP08 matches actual attendance by employment reference and knowledge-time; does not mutate BP33 attendance. | No BP06 feature gap. |
| Qualification award authority / unverified source | `bp06_qualification_eligibility_acceptance.sql`; `bp32_qualification_award_authority_acceptance.sql` | BP06 rejects missing, unverified, unbacked and expired qualification for specialist appointment; BP32 owns controlled award authority and the verified-award guard. | Later BP32 `revoked` outcome supersedes the valid award, invalidates the qualification and blocks a new specialist appointment; passed in PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). |
| Personnel state across restore and recovery | `bp06_bp39_personnel_restore_acceptance.sql`; `bp39_recovery_acceptance.sql` | BP06 leave/return history and active engagement survive recovery without duplicate identity, service engagement or transition events; BP39 rejects mismatched restored tick/calendar and quarantines indeterminate work. | No duplicate recovery subsystem; BP06 continuity and BP39 mismatched restored-position checks passed in PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). |
| Revoked access/session | `bp42_decision_scoped_permission_reader_acceptance.sql`; `bp06_restricted_personnel_file_acceptance.sql`; new `bp06_personnel_file_index_acceptance.sql` | BP42 removes revoked role/session grants from matching results; BP06 restricted readers require scoped permission and explicit deny overrides allow. | Metadata-only file-index test passed in step 31 of PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). |
| Overlapping acting / temporary appointments | `bp06_npc_recruit_progression_acceptance.sql` | Existing test rejects overlapping acting-supervisor appointments and verifies expiry/replay. | No additional overlap subsystem; Verified by successful PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161). |

The source files above establish substantial coverage for the previously listed residual cases. They do **not** yet prove the complete category × appointment-type × service-state × authority matrix, nor do they independently prove that every possible later qualification-source revocation invalidates an already-issued reference. Those are kept as explicit, bounded closure questions rather than assumed passes.

## 2026-12-08 follow-up: category boundary, source revocation and file-index correction

- `tests/pkg001/bp06_personnel_category_authority_acceptance.sql` is wired into PKG-001. It checks the supported vocabulary, primary-appointment overlap rule, recruit-entry sworn classification and active-established-sworn-only line/acting supervision. The opening-cohort acceptance separately checks the approved opening mapping: sworn officers use `direct_entry`; civilian employees use `civilian_appointment`. Other schema-supported future categories are not part of the opening cohort and are not represented as current opening appointments.
- `tests/pkg001/bp06_qualification_eligibility_acceptance.sql` already includes the BP32 source-revocation path: after a valid award, it appends a later `revoked` outcome, verifies the latest status invalidates the qualification and verifies a new investigator appointment is blocked. This closes the previously misstated source-revocation evidence gap when the updated test passes.
- `bp06_bp39_personnel_restore_acceptance.sql` checks that personnel identity, service engagement and event history survive restore without duplication; `bp39_recovery_acceptance.sql` rejects a restored runtime whose tick does not match the saved recovery position.
- `bp08_bp33_roster_availability_acceptance.sql` confirms the roster candidate reader consumes BP33 employment availability and approved-leave state; `bp06_qualification_eligibility_acceptance.sql` separately rejects a new operational appointment while the person is on leave.
- Fixed `0233_bp06_personnel_file_reference_index.sql` so the simulation-event `subject_id` uses the integer BP03 person identifier expected by the core event schema.
- These source changes are committed on `main`. PKG-001 run [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161) is queued/in progress; no new assertion is marked PASS until the relevant steps and full workflow pass.


## Formal BP06 closeout — 2026-12-08

**Disposition: COMPLETE / VERIFIED at the approved original-specification and owner-boundary scope.** The complete PKG-001 disposable PostgreSQL workflow [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161) completed with conclusion `success` at head `7b4bb87ecf4d77b1520f34167883da344e2bf5c7`. All 195 reported job steps completed or were explicitly skipped by workflow conditions; the BP06 personnel-file index (step 31) and category/authority boundary (step 32) both completed successfully. The PERS-001–030 catalogue remains 30/30 verified. The original-specification crosswalk now maps the active personnel requirements to BP06 implementations or their authoritative BP03/BP07/BP08/BP32/BP33/BP38/BP39/BP42 owner interfaces. Optional future categories and unactivated fitness/medical features are not silently enabled or treated as gaps. No production Neon migration, import, seed or write was performed.
