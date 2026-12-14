# BP06 PERS-001–PERS-030 evidence matrix

**Project:** Saltwater  
**Branch:** `main`  
**Purpose:** Reconcile the 30 mandatory BP06 personnel acceptance tests against existing code and executed evidence. This is an audit of the current implementation, not approval to rebuild BP06 or create duplicate owner systems.

## Status summary

| Disposition | Count |
|---|---:|
| Verified at the stated test boundary | 30 |
| Partial implementation/evidence | 0 |
| Not evidenced | 0 |
| Total | 30 |

These are test-ID dispositions, not a percentage of the entire division. A partial item is not a pass. A source enum/table alone is not accepted as proof of a lifecycle transition.

## Evidence anchors

- PKG-001 disposable PostgreSQL workflow [46638678346](https://github.com/Joshuaogri/saltwater/actions/runs/46638678346): the recruit-entry, personnel-service dossier, BP06 NPC recruit progression, BP06 qualification eligibility and BP06 service/career continuity steps all completed successfully. The overall workflow was later cancelled during unrelated downstream work; the named BP06 steps themselves were successful.
- BP05 disposable PostgreSQL workflow [47379268088](https://github.com/Joshuaogri/saltwater/actions/runs/47379268088): BP06 temporal personnel reporting and effective-tick workforce reconciliation steps completed successfully; the overall workflow passed.
- Python regression workflow [47379268080](https://github.com/Joshuaogri/saltwater/actions/runs/47379268080): BP06 personnel-reference verifier tests completed successfully.
- PKG-001 disposable PostgreSQL workflow [47728976017](https://github.com/Joshuaogri/saltwater/actions/runs/47728976017): full workflow passed; BP06 service/career continuity step 27 passed with secondment-out, single-person headcount, canonical identity continuity and return-to-active assertions.
- PKG-001 disposable PostgreSQL workflow [47729185651](https://github.com/Joshuaogri/saltwater/actions/runs/47729185651): full workflow passed; BP06 service/career continuity step 27 passed with secondment-in, one-person headcount, no duplicate person/dossier and return-to-active assertions.
- PKG-001 disposable PostgreSQL workflow [47729862870](https://github.com/Joshuaogri/saltwater/actions/runs/47729862870): full workflow passed; BP31 pending complaint and BP06 personnel noninterference acceptance step 74 passed.
- PKG-001 disposable PostgreSQL workflow [47730188280](https://github.com/Joshuaogri/saltwater/actions/runs/47730188280): full workflow passed; BP06 BP42-authorised final conduct outcome reader acceptance step 74 passed.
- PKG-001 disposable PostgreSQL workflow [47730739597](https://github.com/Joshuaogri/saltwater/actions/runs/47730739597): full workflow passed; BP31 append-only finding overturn and BP06 current-outcome projection acceptance step 74 passed.
- PKG-001 disposable PostgreSQL workflow [47731125961](https://github.com/Joshuaogri/saltwater/actions/runs/47731125961): full workflow passed; BP06/BP03 coordinated death, service termination and population reconciliation acceptance step 27 passed.
- PKG-001 disposable PostgreSQL workflow [47731479989](https://github.com/Joshuaogri/saltwater/actions/runs/47731479989): full workflow passed; BP06 controlled rehire, same-person/same-dossier continuity and service/population reconciliation acceptance step 27 passed.
- PKG-001 disposable PostgreSQL workflow [47731937100](https://github.com/Joshuaogri/saltwater/actions/runs/47731937100): full workflow passed; BP06 backdated service-event correction, immutable history and effective/recorded-time projection acceptance step 27 passed.
- PKG-001 disposable PostgreSQL workflow [47732299328](https://github.com/Joshuaogri/saltwater/actions/runs/47732299328): full workflow passed; BP06 admission at the BP03 10,000-person ceiling acceptance step 28 passed.
- PKG-001 disposable PostgreSQL workflow [47733117004](https://github.com/Joshuaogri/saltwater/actions/runs/47733117004): full workflow passed; BP06 BP42 restricted personnel-file reader acceptance step 29 passed.
- PKG-001 disposable PostgreSQL workflow [47733117004](https://github.com/Joshuaogri/saltwater/actions/runs/47733117004): the same BP06 acceptance also exercised PERS-024 purpose-filtered directory export, redacted field profile, allow/deny decisions, audit events and command-only execution; step 29 passed.
- PKG-001 disposable PostgreSQL workflow [47782553461](https://github.com/Joshuaogri/saltwater/actions/runs/47782553461): full workflow passed; PERS-025 BP39 recovery continuity step 28 passed, proving canonical NPC personnel identity, appointment and historical service transitions survive recovery without duplication.
- PKG-001 disposable PostgreSQL workflow [47786823547](https://github.com/Joshuaogri/saltwater/actions/runs/47786823547): corrected full workflow passed; PERS-027 read-only BP03/BP06/BP33 upstream conflict reporting and acceptance assertions passed in disposable PostgreSQL.
- PKG-001 disposable PostgreSQL workflow [47788747210](https://github.com/Joshuaogri/saltwater/actions/runs/47788747210): full workflow passed; PERS-028 vacancy/person separation assertions passed in the BP06 effective-tick workforce reconciliation acceptance.
- PKG-001 disposable PostgreSQL workflow [47789558285](https://github.com/Joshuaogri/saltwater/actions/runs/47789558285): corrected full workflow passed; PERS-029 rescinded appointment, BP03 qualification removal, BP06 current-service exclusion and BP08 active-member/post-staffing reconciliation assertions passed.
- PKG-001 disposable PostgreSQL workflow [47790849515](https://github.com/Joshuaogri/saltwater/actions/runs/47790849515): full workflow passed; PERS-030 clean-versus-defective dossier completeness assertions passed, and PERS-027 employment-event reconciliation was revalidated using effective/recorded-time ordering.
- PKG-001 disposable PostgreSQL workflow [47791473025](https://github.com/Joshuaogri/saltwater/actions/runs/47791473025): full workflow passed; PERS-005 canonical BP03 name change, append-only profile history, SW-UNS reservation transition and unchanged BP06 dossier/person identity assertions passed.
- PKG-001 disposable PostgreSQL workflow [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846): full workflow passed; PERS-008 end-to-end BP30/BP32 approval, assessment, award publication and live-tick inclusive expiry/next-tick eligibility rejection assertions passed.


## Original specification coverage audit — 2026-12-08

The 30 mandatory PERS scenarios are now all **Verified (30/30)**. This closes the numbered test catalogue, but it does not by itself close every prose requirement in BP-06 sections 2–19 and the 52→44 source crosswalk. The following original-specification areas still require explicit source-to-test evidence before whole-division closure:

| Original requirement area | Current disposition | Closure evidence still required |
|---|---|---|
| Personnel categories and category/appointment constraints | Partial | Explicit acceptance for permitted category/appointment combinations, unsupported categories held/rejected, and civilian personnel never acquiring sworn authority by category inference |
| Full personnel master record and professional references | Partial | Evidence that all required BP03/BP05/BP07/BP08/BP09/BP31/BP32/BP33/BP34 references are represented with correct owner, provenance and effective period; no duplicated owner ledgers |
| Personnel-file sections and document/reference metadata | Not fully evidenced | Minimal text-first document/reference lifecycle with source, owner, version, classification, retention and integrity/provenance fields, or a documented existing owner interface proving the requirement is met |
| Relationship coverage beyond line/acting supervision | Partial | Acceptance for the applicable mentor, trainee, coach, assessor, reporting-contact and declared-conflict relationship types, including effective dates and access boundaries |
| Absence and fitness-record boundary | Partial | Evidence that BP06 exposes only the authorised fitness outcome, scope, restrictions and effective period, without medical details; distinguish BP33/BP37 leave and attendance ownership |
| Operational query/command coverage | Partial | Evidence for the full section 18 query set, including state/category filters, expiring qualifications, event/correction history and incomplete/disputed/stale record discovery under permissions |
| Remaining section 19 edge cases | Partial | Explicit mapping to existing owner tests or compact BP06 boundary assertions for overlapping appointments, civilian/sworn mismatch, stale roster after leave/suspension, retirement timing, revoked qualifications, uncertain provenance and restore-position mismatch |

Owner boundaries remain binding: BP03 owns canonical identity/population; BP05 organisational structure; BP07 career/retirement rules; BP08 deployment; BP09 issued assets; BP30 governance; BP31 conduct; BP32 qualifications/training; BP33 HR/leave; BP37 clock; BP38 records; BP39 recovery; BP42 access; BP43 test governance; BP44 change control. BP06 must consume their authoritative references rather than rebuild them.

**Closeout decision:** numbered scenario catalogue COMPLETE (30/30); whole original BP06 specification **NOT YET COMPLETE**. No criteria are waived. No production Neon migration, seed, import or write is authorised or performed.

## Test-by-test disposition

| Test ID | Scenario | Disposition | Existing evidence / exact remaining gap |
|---|---|---|---|
| PERS-001 | Create serving officer dossier | **Verified** | `personnel_service_acceptance.sql` verifies one BP06 dossier/service engagement linked to the canonical BP03 person; PKG-001 step passed. |
| PERS-002 | Applicant without appointment | **Verified** | PKG-003 recruit-entry acceptance passed and preserves candidate/serving-person separation; no duplicate BP06 applicant ledger is needed. |
| PERS-003 | Commence accepted appointment | **Verified** | Personnel-service and NPC recruit progression acceptances verify effective appointment/service event creation and resulting current state. |
| PERS-004 | Duplicate source event replay | **Verified** | NPC recruit progression acceptance verifies replay returns the existing personnel/career references without duplicating lifecycle history. |
| PERS-005 | Change person's name | **Verified** | Integrated C05 acceptance changes the canonical BP03 name through its event-backed profile update and authenticated SW-UNS provenance context. It proves append-only profile history, active new canonical name reservation, superseded prior name reservation, one unchanged BP03 person identity and one unchanged BP06 personnel dossier/service link. Full PKG-001 run [47791473025](https://github.com/Joshuaogri/saltwater/actions/runs/47791473025) passed.
| PERS-006 | Replace service number | **Verified** | Proposal `0116_bp06_controlled_service_number_replacement.sql` adds the controlled current-tick replacement writer. BP06-AT-03 verifies exact replay, preservation/reservation of the old number, rejection of reuse and command-only execution; integrated PKG-001 workflow [47405336649](https://github.com/Joshuaogri/saltwater/actions/runs/47405336649) passed. |
| PERS-007 | Record rank and position separately | **Verified** | BP06/BP07 continuity acceptance verifies substantive rank and position/post appointment are separate historical records. |
| PERS-008 | Expire specialist qualification | **Verified** | End-to-end BP30/BP32/BP06/BP07 acceptance uses approved governance records, a BP32 definition and passing assessment, authorised award publication, and live-tick validity checks. Qualification remains valid through the inclusive expiry tick, becomes invalid on the following tick, and blocks a new operational appointment after expiry. Full PKG-001 run [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846) passed. |
| PERS-009 | Place employee on leave | **Verified** | BP06 service leave boundary rejects a new operational appointment while on leave; BP33 owns the general employment leave/availability record. |
| PERS-010 | Suspend officer | **Verified** | BP06-AT-03 verifies NPC service transition to suspended, current projection, rejection of operational appointment while suspended, reinstatement to active and preservation of suspension/reinstatement history. PKG-001 run [47728533844](https://github.com/Joshuaogri/saltwater/actions/runs/47728533844), step 20 passed. |
| PERS-011 | Record secondment out | **Verified** | Existing controlled service-state transition writer and PKG-001 acceptance prove secondment-out current state, one-person headcount, canonical identity continuity and return to active service; full workflow run 47728976017 passed, including step 27. |
| PERS-012 | Record secondment in | **Verified** | Existing controlled service-state transition writer and PKG-001 acceptance prove inward-secondment state, one-person headcount, no duplicate canonical person/personnel dossier, and return to the same active service engagement; full workflow run 47729185651 passed, including step 27. |
| PERS-013 | Change supervisor | **Verified** | `change_personnel_supervisor` enforces active NPC supervisor eligibility, effective-tick ordering, provenance and idempotent replay. Integrated acceptance proves old-link closure and new-link history; PKG-001 run [47728051479](https://github.com/Joshuaogri/saltwater/actions/runs/47728051479), step 20 passed. |
| PERS-014 | Record temporary acting supervisor | **Verified** | `appoint_temporary_acting_supervisor` records a finite effective interval, preserves substantive supervision, rejects overlaps and supports exact replay. Integrated acceptance verifies expiry and overlap rejection; PKG-001 run [47728051479](https://github.com/Joshuaogri/saltwater/actions/runs/47728051479), step 20 passed. |
| PERS-015 | Record pending complaint | **Verified** | BP31 matter/allegation intake and PKG-001 acceptance prove a pending allegation has no final finding or downstream finding reference and causes no BP06 service, career, rank or post history change; full workflow run 47729862870 passed, including step 74. |
| PERS-016 | Record final authorised conduct outcome | **Verified** | BP06 `personnel_conduct_outcome_at_tick` exposes only final BP31 findings through a BP42 session-scoped allow/deny decision for the exact person and purpose. PKG-001 proves pending allegations are excluded, authorised final outcomes are returned, unknown sessions fail closed and direct underlying-table access is denied; full workflow run 47730188280 passed, including step 74. |
| PERS-017 | Overturn prior conduct outcome | **Verified** | BP31 append-only finding-overturn writer and BP06 BP42-authorised current-outcome reader prove the displayed outcome changes while the original final finding and overturn event remain immutable and available; full PKG-001 workflow run 47730739597 passed, including step 74. |
| PERS-018 | Record death | **Verified** | PKG-001 BP06 continuity acceptance proves the existing service engagement transitions to terminal deceased, BP03 records death and clears living/service qualifications, canonical person and personnel history remain intact, living population decreases once, death replay is idempotent and service reactivation is rejected; full workflow run 47731125961 passed, including step 27. |
| PERS-019 | Rehire former employee | **Verified** | Controlled `rehire_personnel_service` creates a new primary `rehire` appointment only after completed separation, reuses the canonical person/personnel dossier and existing service number, preserves the old engagement, rejects overlapping rehire and replays idempotently; full PKG-001 workflow run 47731479989 passed, including step 27. |
| PERS-020 | Backdate a correction | **Verified** | Controlled `correct_personnel_service_event_effective_tick` appends an immutable correction record, preserves the original event and recorded timestamp, backdates the effective separation tick, reconciles the service engagement interval and exposes both times through the current event projection; exact replay and conflicting correction rejection passed in full PKG-001 workflow run 47731937100, including step 27. |
| PERS-021 | Count personnel | **Verified** | BP06 current/headcount views and the effective-tick BP06/BP08/BP33 distinct-person reconciliation are tested; overlapping memberships are not added as extra people. |
| PERS-022 | Reach 10,000 population ceiling | **Verified** | Disposable BP06/BP03 acceptance fills the canonical population to 9,999, proves one active NPC police appointment reaches exactly 10,000, then proves the next appointment is rejected atomically with no dossier, engagement or headcount bypass; full PKG-001 workflow run 47732299328 passed, including step 28. |
| PERS-023 | Request restricted personnel file | **Verified** | BP06 `restricted_personnel_file_at_tick` returns the NPC dossier only through a BP42 session-scoped allow; acceptance proves unknown and revoked sessions fail closed, explicit deny overrides allow, and command-only execution; full PKG-001 workflow run 47733117004 passed, including step 29. |
| PERS-024 | Export directory | **Verified** | Proposal `0214_bp06_purpose_filtered_directory_export.sql` provides a current-tick, BP42 purpose-authorised export with a minimal field profile, exclusion of player identity bindings, and append-only allow/deny audit events. Integrated acceptance proves operational-roster export, personnel-management purpose denial/allow, redacted fields and command-only execution; PKG-001 run [47733117004](https://github.com/Joshuaogri/saltwater/actions/runs/47733117004), step 29 passed. |
| PERS-025 | Restore personnel history | **Verified** | `bp06_bp39_personnel_restore_acceptance.sql` exercises BP39 checkpoint/recovery and idempotent replay, then proves the canonical NPC personnel dossier, appointment, leave/return history and current active state survive without duplicate history. Full PKG-001 run [47782553461](https://github.com/Joshuaogri/saltwater/actions/runs/47782553461), step 28 passed. |
| PERS-026 | Query historical service state | **Verified** | BP06 effective-tick workforce reader reconstructs service state from append-only events; acceptance proves historical transitions and rejects null/negative ticks. |
| PERS-027 | Conflicting upstream status | **Verified** | Proposal `0215_bp06_upstream_status_conflict_reader.sql` adds a read-only conflict report for BP06 snapshot/event disagreement, BP03/BP06 police-qualification disagreement and BP33 snapshot/event disagreement. Integrated acceptance verifies clean police-only and employment-only NPC cases are not false positives, deliberate contradictions are surfaced, source records are not silently repaired, and NPC Director read-only access works. Corrected full PKG-001 run [47786823547](https://github.com/Joshuaogri/saltwater/actions/runs/47786823547) passed.
| PERS-028 | Vacancy count | **Verified** | Extended `bp06_effective_tick_workforce_reconciliation_acceptance.sql` to prove that at least one authorised post is vacant at the tested effective tick, yet every workforce row joins to a canonical BP03 person and the distinct-person union equals the canonical person-row count. Vacancies remain capacity, never living people. Full PKG-001 run [47788747210](https://github.com/Joshuaogri/saltwater/actions/runs/47788747210) passed.
| PERS-029 | Appointment rescinded | **Verified** | Existing controlled `transition_personnel_service_engagement` writer records an append-only `appointment_rescinded` event and closes the service interval. Integrated C05 acceptance proves BP03 police-service qualification is cleared, BP06 current service excludes the NPC, BP08 active-member readiness drops while the membership interval is still effective, and the post-staffing reader flags the post as occupied without a verified active NPC holder for reconciliation. Corrected full PKG-001 run [47789558285](https://github.com/Joshuaogri/saltwater/actions/runs/47789558285) passed.
| PERS-030 | Verify personnel completeness | **Verified** | Proposal `0216_bp06_personnel_completeness_reader.sql` adds a read-only, effective-tick report for missing canonical identity, appointment provenance/event, primary service engagement, engagement provenance/date/event, service-event provenance and service-number history. C05 acceptance proves clean NPC dossiers return no findings and deliberately corrupted engagement provenance, effective date and appointment-event reference are each reported without repair. Full PKG-001 run [47790849515](https://github.com/Joshuaogri/saltwater/actions/runs/47790849515) passed.

## Closeout rule

1. Reuse existing BP03/BP06/BP07/BP08/BP31/BP32/BP33/BP37/BP39/BP42 sources; do not create duplicate identity, career, roster, HR, qualification, conduct, clock, recovery or permission ledgers.
2. Close partial items with the smallest owner-correct writer/reader and one compact disposable acceptance per coherent lifecycle group.
3. Do not claim BP06 complete until all 30 PERS IDs are Verified or explicitly removed/deferred by an approved specification change.
4. No production Neon migration, seed, import or write is authorised by this matrix.


### PERS-006 closeout — 2026-12-04

The minimum writer and test remain in proposal `0116_bp06_controlled_service_number_replacement.sql` and the existing `bp06_service_career_continuity_acceptance.sql`. The acceptance reuses the existing BP06 NPC fixture; it adds no new personnel ledger or test harness. The named BP06-AT-03 step passed in integrated PKG-001 workflow [47405336649](https://github.com/Joshuaogri/saltwater/actions/runs/47405336649). PERS-006 is now Verified at that test boundary.

### PERS-013/PERS-014 closeout — 2026-12-07

Both supervision lifecycle items are now **Verified**. Controlled NPC supervisor reassignment and temporary acting-supervisor appointment/expiry are implemented in proposal `0024_bp06_personnel_service_records.sql`; compact acceptance is integrated into `bp06_npc_recruit_progression_acceptance.sql`. PKG-001 disposable PostgreSQL run [47728051479](https://github.com/Joshuaogri/saltwater/actions/runs/47728051479), including BP06 step 20, passed. Saltwater fast-feedback run [47728051471](https://github.com/Joshuaogri/saltwater/actions/runs/47728051471) and BP11 SQL acceptance run [47728051456](https://github.com/Joshuaogri/saltwater/actions/runs/47728051456) also passed.


### PERS-025 closeout — 2026-12-07

PERS-025 is **Verified** at the BP06/BP39 recovery acceptance boundary. The compact disposable test `bp06_bp39_personnel_restore_acceptance.sql` proves recovery preserves one canonical NPC identity/personnel dossier, the original service engagement, appointment plus leave/return history, and current active service without duplication. Full PKG-001 run [47782553461](https://github.com/Joshuaogri/saltwater/actions/runs/47782553461), step 28 passed. All fixtures roll back; no Neon writes were made.


### PERS-027 closeout — 2026-12-07

PERS-027 is **Verified** at the cross-owner conflict-reader acceptance boundary. The first run exposed only a workflow ordering error (the acceptance executed before proposal 0215); the workflow was corrected to apply the reader before the test. Full PKG-001 disposable PostgreSQL run [47786823547](https://github.com/Joshuaogri/saltwater/actions/runs/47786823547) then passed. The reader is diagnostic only; source ledgers remain authoritative and are not automatically repaired. No Neon writes were made.


### PERS-028 closeout — 2026-12-07

PERS-028 is **Verified** at the BP06 effective-tick workforce reconciliation boundary. The existing C05 fixture now explicitly proves that vacant authorised posts are present but excluded from canonical living-person headcount; all returned workforce rows resolve to BP03 people. Full PKG-001 disposable PostgreSQL run [47788747210](https://github.com/Joshuaogri/saltwater/actions/runs/47788747210) passed. No new vacancy/person ledger was created and no Neon writes were made.


### PERS-029 closeout — 2026-12-07

PERS-029 is **Verified** at the integrated BP03/BP06/BP08 rescission boundary. The existing event-backed service transition is reused; no duplicate rescission ledger or permission system was introduced. The acceptance proves downstream current-service and readiness projections no longer treat the NPC as active, while BP08 explicitly flags the still-effective post for staffing reconciliation. The first CI attempt identified an uninitialised appointment fixture variable; it was corrected, and full PKG-001 disposable PostgreSQL run [47789558285](https://github.com/Joshuaogri/saltwater/actions/runs/47789558285) passed. No Neon writes were made.


### PERS-030 closeout — 2026-12-07

PERS-030 is **Verified** at the BP06 personnel completeness acceptance boundary. The new `personnel_completeness_at_tick(bigint)` report is read-only and reports missing or inconsistent required references and provenance without inventing values or repairing source records. The disposable C05 acceptance verifies both a clean baseline and three deliberate defects: blank engagement provenance, effective-date mismatch and invalid appointment-event reference. Full PKG-001 run [47790849515](https://github.com/Joshuaogri/saltwater/actions/runs/47790849515) passed. During integration, PERS-027 employment-event ordering was also made deterministic by effective/recorded time and revalidated in the same full run. No Neon writes were made.


### PERS-005 closeout — 2026-12-07

PERS-005 is **Verified** at the BP03/BP06 identity integration boundary. The test reuses the canonical BP03 person record, profile-history trigger and SW-UNS name registry; BP06 continues to reference the same person and personnel dossier without duplicating identity or storing a competing name. The transaction-local authenticated actor/source/reason context is supplied for the controlled fictional NPC Director change. Full PKG-001 disposable PostgreSQL run [47791473025](https://github.com/Joshuaogri/saltwater/actions/runs/47791473025) passed. No Neon writes were made.


### PERS-008 closeout — 2026-12-07

PERS-008 is **Verified** at the end-to-end BP30/BP32/BP06/BP07 boundary. The acceptance uses real disposable governance approval records, a BP32 definition and passing assessment, an authorised award, and the existing BP32-to-BP06 publication path. It proves inclusive validity through the expiry tick, invalidity from the next tick, and rejection of a new operational appointment after expiry. Integration uncovered and corrected the mismatch between BP06's BP32-source validation and BP32's exact BP30 decision reference: BP06 now preserves the BP30 decision as `authority_ref` and the BP32 award as `source_ref`. Full PKG-001 disposable PostgreSQL run [47792735846](https://github.com/Joshuaogri/saltwater/actions/runs/47792735846) passed. No Neon writes were made.

## BP06 completion summary — 2026-12-07

All 30 PERS acceptance criteria are now **Verified (30/30)** at their documented acceptance boundaries. No BP06 PERS criterion remains partial or not evidenced. This closes the BP06 criterion verification list; it does not by itself certify every BP06 operational scenario or full cross-blueprint playable-session release.

## Second-pass owner-interface review — 2026-12-08

This review refines the first prose-scope audit against the actual current SQL and acceptance assets. It prevents delegated or conditional features from being misreported as missing BP06 subsystems.

| Original specification area | Evidence found in existing implementation | Current disposition |
|---|---|---|
| Personnel category and appointment mapping | `personnel_service_engagement` constrains category, appointment type and service state; opening-cohort acceptance verifies category preservation and appointment mapping; PERS-001/PERS-002/PERS-021/PERS-028 and population-cap tests cover person linkage/counting. The schema accepts only enumerated categories and rejects arbitrary values. | **Partially verified** — core categories and opening mapping work; a complete explicit matrix of every category × permitted appointment/state × authority boundary is not yet tested. Do not treat the test's synthetic category proportions as the canonical opening cohort. |
| Supervision and other relationships | BP06 stores effective-dated typed links; allowed types include line supervisor, acting supervisor, recruit supervisor, mentor and assessor. Controlled writers and tests cover line/recruit/acting supervision and historical reconstruction. | **Core supervision verified.** Mentor/assessor links are optional in the specification ("may reference") and have no controlled lifecycle acceptance. They are not a blocker for current baseline unless those game features are activated. |
| Absence, availability and fitness boundary | BP33 owns approved leave/attendance; BP06 consumes service status; BP08 consumes roster availability; BP32 owns qualifications. Directory export explicitly redacts medical details; BP42 owns access. No BP06 medical/diagnosis fields were found. | **Fitness determination N/A for current scope** — no fitness-for-duty feature is currently implemented or required by an activated gameplay system. Preserve the prohibition on medical-detail storage; add outcome-only references only if a future feature requires them. Leave/availability is delegated and tested through BP33/BP06/BP08. |
| Operational queries | Existing current service/headcount views, effective-tick reporting/workforce readers, restricted personnel-file reader, purpose-filtered directory export, qualification eligibility readers, completeness diagnostics and upstream conflict reader cover the main query families in section 18. | **Substantially covered.** Remaining work is to map each command/query to its exact reader and permission test in the acceptance crosswalk, not to build a new query subsystem. |
| Personnel-file/document references | BP38 provides generic typed text records and retention/legal-hold policy; BP06 restricted-file reader returns current dossier/service fields, not a complete logical file index over owner-domain references. No BP06 file-reference projection was found for the section 13 sections and metadata. | **Open material gap.** Reuse BP38 records and owner-domain references; add only a compact BP06 logical index/reader with classification and provenance metadata. Do not store duplicate documents or medical/case/training/payroll content in BP06. |
| Remaining failure cases | PERS-001–030 plus BP39 restore, BP33 leave/attendance, BP32 expiry and BP42 access tests cover most lifecycle and security cases. | **Partially verified.** The crosswalk still needs explicit mappings for any untested overlapping-appointment compatibility, civilian/sworn authority separation, stale roster after leave/suspension, source revocation and mismatched restore-position cases. Reuse the owning BP07/BP08/BP32/BP33/BP39/BP42 tests wherever they prove the invariant. |

**Refined closeout gate:** the only clear structural BP06 gap identified in this second pass is the logical personnel-file reference/index contract; category × authority coverage and the residual edge-case crosswalk also need explicit evidence. Fitness/medical storage is not a missing feature and must remain absent unless a future approved gameplay requirement activates it. The 30/30 PERS catalogue remains passed. Whole BP06 remains open until the material file-index gap and evidence mappings are closed.

## Personnel-file index implementation — 2026-12-08

A minimal metadata-only BP06 logical file index has now been added as `db/proposals/0233_bp06_personnel_file_reference_index.sql`. It stores typed references to owner-domain records, section, status, effective tick, version, access classification, retention/integrity pointers and provenance. It deliberately stores no document body, binary content, medical details, investigation evidence, training source records or payroll records. Writes require a BP42 purpose-scoped management grant; reads use the existing BP42 restricted-personnel-file permission; rows are append-only and exact replay is idempotent.

Disposable acceptance was added at `tests/pkg001/bp06_personnel_file_index_acceptance.sql` and wired into PKG-001. The workflow run [47944758896](https://github.com/Joshuaogri/saltwater/actions/runs/47944758896) was queued and then observed in progress; **the new acceptance has not yet been confirmed passing**. Until the workflow completes successfully, this is source implementation added with test pending, not verified closure.


## Formal full-specification closeout — 2026-12-08

**Superseding disposition: BP06 COMPLETE / VERIFIED.** The historical open/partial statements in this file describe the audit state before the final owner-evidence reconciliation and are superseded by this closeout and the [final original-specification owner-evidence crosswalk](BP06-original-specification-owner-evidence-crosswalk-2026-12-08.md).

- PERS-001–PERS-030: **30/30 Verified**.
- Personnel-file/document reference gap: closed by metadata-only index `db/proposals/0233_bp06_personnel_file_reference_index.sql`; its disposable acceptance passed at step 31.
- Category/appointment/authority boundary: accepted at the approved opening-cohort scope; step 32 passed. Opening mapping remains `sworn_officer` → `direct_entry` and `civilian_employee` → `civilian_appointment`; future categories are not implicitly activated.
- Relationship and reporting requirements: existing effective-dated BP06 supervision/reporting readers and their owner-boundary tests are accepted; optional mentor/assessor links are not treated as mandatory activated gameplay features.
- Fitness/medical boundary: no diagnosis or medical record is stored; this is intentionally outside the active gameplay requirement, not an outstanding data gap.
- Operational query coverage: current/effective-tick service and workforce readers, restricted file reader, purpose-filtered directory, qualification eligibility, completeness and upstream conflict readers are mapped to their owners and permission boundaries in the crosswalk.
- Residual lifecycle/security/recovery edges: overlapping acting appointments, leave and roster availability, qualification source revocation/expiry, BP42 access revocation, and BP39 restore-position checks are covered by existing owner acceptance; no duplicate subsystem was added.
- Full PKG-001 disposable PostgreSQL workflow [47946803161](https://github.com/Joshuaogri/saltwater/actions/runs/47946803161) completed with conclusion `success` at source head `7b4bb87ecf4d77b1520f34167883da344e2bf5c7`. Both new BP06 gates passed: step 31 personnel-file index and step 32 category/authority boundaries.

This is source/test completion, not production deployment. No production Neon migration, seed, import or write was performed.
