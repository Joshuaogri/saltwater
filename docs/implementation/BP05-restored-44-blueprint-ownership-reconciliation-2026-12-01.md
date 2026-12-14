# BP05 restored-blueprint ownership reconciliation

**Date:** 2026-12-01  
**Branch:** `main`  
**Authority:** Restored original BP01–BP44 framework under SW-CANON-003.  
**Purpose:** Reassess BP05's outstanding acceptance criteria against the restored 44-division ownership model. This supersedes the *ownership and scope interpretation* in the 2026-11-30 BP05 traceability matrix where that interpretation relied on the temporary BP01–BP15 consolidation. It does not silently change any criterion's test status.

## 1. Finding

The former BP05 closeout classified several criteria as blocked because their owner divisions (BP31–BP34) were outside the temporary BP01–BP15 scope. That is no longer a valid reason to block them: BP31 Professional Standards, BP32 Training and Development, BP33 Human Resources, and BP34 Finance and Procurement are active divisions in the restored blueprint.

The original specifications confirm these ownership boundaries. However, the detailed BP31, BP32, BP33 and BP34 files each currently declare `DESIGNED_DRAFT`, `User approval: PENDING`, and `Implementation / test execution / verification: NOT_STARTED`. Their existence in the restored master framework establishes ownership, but does not by itself approve the detailed draft as an implementation contract. Until those specifications or bounded interface contracts are approved, do not create their domain schemas or claim their owner-side acceptance as verified:

- BP31 owns professional-standards matters, complaints, investigations, allegation-specific findings and disciplinary process interfaces. BP30 owns institutional oversight and governance response; BP06/BP07/BP08/BP33 execute personnel, career, deployment or employment consequences.
- BP32 owns police training, assessment, qualification awards, credential validity, renewal, suspension/revocation, equivalency and academy admission. BP06 consumes personnel-facing qualification references; BP05 defines role/post requirements; BP07 validates appointment eligibility; BP08 consumes competence/readiness.
- BP33 owns employment relationships, working patterns, actual attendance, leave, absence, HR administration and workforce reporting. BP06 remains the police personnel/service master; BP07 career; BP05 posts/authority; BP08 duty assignment/deployment; BP34 payroll/financial posting.
- BP34 owns budgets, appropriations, commitments, procurement, accounting and financial transactions. BP05 owns the organisational post and its structural status; BP30 owns financial approval authority. BP05 must consume a BP34-backed funded status/reference, not create a finance ledger.
- BP01 fixes Saltwater as one city-state, one playable city and one jurisdiction. BP05 permits off-map liaison only as a scoped external relationship. BP30 owns institutional agreements and authority; BP27 owns legal-process interfaces and does not create a second playable territory.

## 2. Corrected ownership of BP05's outstanding criteria

| Criterion | Prior closeout classification | Correct restored owner and required evidence | BP05 treatment |
|---|---|---|---|
| AC-C02 | Blocked because BP34 was outside BP01–BP15 | BP05 post identity/status + BP34 funded/appropriation/commitment reference; BP30 approval authority | BP34 is active in the restored blueprint, but its detailed specification currently says `DESIGNED_DRAFT — user review/approval pending`, and implementation/tests are `NOT_STARTED`. No BP34 proposal or BP34 acceptance file was found in the inspected proposal/test inventories. The financial source contract therefore needs an explicit approved design before implementation; no duplicate BP05 finance ledger. |
| AC-C05 | Blocked because BP33/BP08 owner interfaces were absent from the reduced scope | BP06 personnel, BP08 effective unit membership/deployment, BP33 employment/attendance and workforce reporting | Reconcile counts by canonical person and effective time; avoid double-counting multiple roles or memberships. |
| AC-C06 | Partial; rank boundary verified, qualification owner unresolved | BP32 authoritative qualification/credential; BP06 personnel-facing reference; BP07 appointment gate; BP05 position requirement | Test valid, missing, unverified, expired, suspended/revoked and authorised exception cases against BP32-owned evidence. |
| AC-E02 | Blocked because BP31 was outside BP01–BP15 | BP31 professional-standards case/finding; BP30 oversight and conflict governance; BP06/BP07/BP33 consequence interfaces | Verify BP05's structural owner references and downstream separation; do not duplicate casework or findings. |
| AC-E03 | Blocked because BP32 was outside BP01–BP15 | BP32 training, qualification and academy admission | Verify qualification and academy-age interfaces; BP05 remains the owner of position/post requirements, not training records. |
| AC-E04 | Blocked because BP33 was outside BP01–BP15 | BP33 employment, leave, attendance and workforce administration | Verify BP05 establishment/headcount projections reconcile to authoritative BP33 and BP06/BP08 sources. |
| AC-E05 | Not evidenced | BP05 interagency relationship fields; BP30 institutional agreement/authority; BP01 sovereignty and scope; BP27 legal-process boundaries where relevant | Add positive tests for purpose, authority, scope, effective interval and provenance. |
| AC-E06 | Not evidenced | BP01 single playable jurisdiction; BP05 external liaison boundary; BP30 agreement authority; BP27 legal references | Add negative tests proving liaison cannot create a local police district, second city, playable territory or additional jurisdiction. |
| AC-F06 | Partial; matrix exists but gaps remain | BP05 plus BP43/BP44 test and release governance | Complete the criterion-to-source-to-test-to-run traceability matrix and rerun every applicable acceptance assertion. |
| AC-G02 | Partial; controlled NPC appointment and rank-history primitives exist | BP05 structure/Chief rules; BP06 personnel; BP07 career progression and appointments; BP08 unit membership/readiness; BP32 qualifications | Complete the NPC progression and staffed/deployable lifecycle end-to-end, retaining player agency and qualification controls. |
| AC-G04 | Blocked because BP32 was outside BP01–BP15 | BP32 academy admission; BP05 supplies the fixed age boundary | Test admission at age 35 and rejection above 35 using simulation-date age, not approximate year subtraction. |

## 3. Important correction to the qualification contract note

`docs/implementation/BP06-specialist-qualification-eligibility-contract-2026-12-01.md` was written under the temporary consolidated scope and says BP32 is not a separate active division. That scope statement is obsolete after SW-CANON-003. The implemented BP06 qualification-reference proposal and disposable tests remain useful evidence, but the original BP32 specification is authoritative for training/qualification standards, awards, validity and exceptions. The existing BP06/BP07 minimum qualification gate must be reconciled to that restored BP32 contract; it must not be misrepresented as a complete BP32 qualification system.

Likewise, BP05's age-35 academy boundary is a requirement, not proof that the BP32 admission workflow exists or has been tested.

## 4. What is already evidenced and must not be rebuilt

The following BP05 evidence remains valid unless a specific regression is found:

- Institutional baseline, hierarchy, reporting graph, typed relationships and 500 authorised posts.
- Command succession, acting authority, historical authority resolution and organisational handover.
- Controlled reorganisation, rollback/concurrency and occupied-post continuity.
- Sequential post occupancy and overlapping/double-fill rejection.
- Substantive-rank eligibility rejection and controlled NPC appointment/replay/concurrency.
- BP05/BP12 permanent organisational versus incident command separation.
- Chief selection, renewal, retirement and succession lifecycle, including paused-clock controls.
- BP03/BP06/BP07/BP08 disposable opening-cohort and occupied-post fixtures already cited in the criterion matrix.

These are retained as evidence; they are not a reason to duplicate the same tests or create parallel systems.

## 5. Correct completion plan

1. **BP34 funded-post interface (AC-C02):** the source inspection is complete. BP34's specification is still marked `DESIGNED_DRAFT — user review/approval pending`; no BP34 migration/proposal or executable acceptance file was found in the inspected repository inventories. Obtain approval of the BP34 design or an explicitly bounded BP05/BP34 interface contract before implementing the financial source. Then define the minimum authoritative reference from budget/appropriation/commitment to BP05 post and add disposable positive/negative acceptance: funded versus unfunded, insufficient appropriation, frozen/abolished post and effective-time change. No production writes.
2. **BP32 qualification and academy boundary (AC-C06, AC-E03, AC-G04):** map the restored BP32 requirements to the current BP06 qualification-reference and BP07 appointment gate. Implement only missing owner-side evidence and tests, including age 35 inclusive and age 36 rejection. Do not invent qualifications, exemptions or awards.
3. **BP31 standards interface (AC-E02):** test independent matter/finding ownership, conflict/self-review restriction, and that BP05 personnel structure only receives authorised outcome references. Do not create BP31 casework inside BP05.
4. **BP33 workforce reconciliation (AC-C05, AC-E04):** build a read-only, effective-time reconciliation across BP06 personnel, BP07 career/post appointments, BP08 memberships and BP33 employment/attendance. Count each canonical person once for headcount and report role/membership measures separately.
5. **Interagency boundary (AC-E05/E06):** add positive authority/purpose/scope/time-validity tests and negative single-jurisdiction tests using BP01/BP05/BP27/BP30 contracts.
6. **NPC operational completion (AC-G02):** complete NPC progression policy and end-to-end unit lifecycle using existing BP06/BP07/BP08/BP32 owners; test staffing, supervisory coverage, qualification, resource readiness, availability and deployment. Do not fill all vacancies artificially.
7. **Final traceability (AC-F06):** update all 49 criterion rows with exact source, test, workflow run, result and owner; rerun the BP05 suite and record any remaining genuine blocker.

## 6. Guardrails and status

- BP01–BP04 remain closed; BP05's verified architecture remains protected.
- The restored BP01–BP44 blueprint, not the former BP01–BP15 consolidation, controls scope and ownership.
- Existing tests may be reused where they prove the exact original criterion. Consolidated test labels do not replace original acceptance IDs.
- Merge only truly duplicate assertions; preserve unique acceptance paths, security, provenance, concurrency, replay, temporal history and recovery coverage.
- Do not create duplicate finance, HR, qualification, professional-standards, legal or governance ledgers in BP05.
- Disposable PostgreSQL is the acceptance environment. Production Neon remains unchanged; no production migration, seed, import or write is authorised by this reconciliation.

**Result:** the previous external-owner classifications are superseded as scope blockers. The criteria remain open until their restored owner interfaces and required acceptance evidence actually pass. BP05 is not yet complete.
