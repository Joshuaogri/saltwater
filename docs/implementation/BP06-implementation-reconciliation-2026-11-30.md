# BP06 implementation reconciliation — 2026-11-30

**Branch:** `main`  
**Status:** PARTIAL — core personnel substrate and opening cohort are implemented and tested; lifecycle depth and acceptance traceability remain.  
**Production Neon:** unchanged; no production writes or imports.

## 1. Scope and authority

BP06 owns the police personnel dossier, canonical BP03 person linkage, personnel category, service engagements, service-number history, personnel service events, personnel-side supervision history, personnel headcount projections, and personnel-facing interfaces.

The following boundaries are binding:

- BP03 owns canonical person identity, life status and population accounting. BP06 never creates a second person.
- BP05 owns organisation, positions, posts and structural reporting definitions.
- BP07 owns rank/career episodes, substantive career decisions, retirement rules and post occupancy.
- BP08 owns unit membership, roster, deployment and operational availability.
- BP09 owns issued assets.
- BP31 owns investigations and professional-standards case files; BP06 consumes only authorised final personnel outcomes.
- BP32 owns academy, training and qualification policy/records; BP06 consumes verified references.
- BP33 owns recruitment workflow, contracts, leave, payroll, benefits and general HR transactions; BP06 records resulting service facts.
- BP34 owns finance and funded-post authority.
- BP42 owns permission evaluation and enforcement.
- BP38/BP39 own database/persistence and recovery mechanisms.

No BP06 implementation should duplicate these systems to satisfy a personnel-facing projection.

## 2. Implemented and evidenced

| Capability | Current evidence | Assessment |
|---|---|---|
| Canonical BP03 person linkage | Proposal 0033 rejects missing, duplicate, player-bound, already-dossiered and out-of-scope identities | Implemented |
| Personnel dossier and primary service engagement | Proposal 0024; one initial engagement per dossier in disposable acceptance | Implemented baseline |
| Personnel category and appointment type | Proposal 0033; opening manifest enforces supported category values | Implemented for opening cohort |
| Service-number issue/history | Proposal 0024 and opening cohort acceptance; unique historical values | Implemented baseline |
| Append-only service event history | Proposal 0024 immutability triggers | Implemented baseline |
| Service state transition writer | `transition_personnel_service_engagement(...)` in proposal 0024 | Implemented, transition matrix acceptance not yet evidenced |
| Population qualification sync | BP06 service-event trigger updates BP03 qualification without adding population headcount | Initial appointment integration tested; full state-transition matrix outstanding |
| Personnel supervision links | Typed, effective-dated link table; recruit supervisor path | Implemented baseline; lifecycle/change acceptance outstanding |
| Temporal organisational reporting reader | Proposal/migration 0071 and acceptance script | Implemented; BP05 focused workflow 46483169407 passed reader acceptance |
| Officer session/personnel binding | `PostgresOfficerSessionVerifier`, `PostgresPersonnelReferenceVerifier`; Python regression and disposable integration evidence | Implemented security integration |
| 500-person opening personnel cohort | Workflow 46496067117 passed canonical BP03 identity import, SW-UNS checks and 500 BP06 dossiers/service engagements | Passed disposable acceptance |
| 418/82 opening category allocation | Approved deterministic manifest; opening cohort workflow validates categories | Passed disposable acceptance |
| BP07 opening NPC career episodes | Workflow 46496588055 passed 500 career episodes and career-opening events | BP07 evidence; not a BP06-owned implementation |

The two opening-cohort workflows use disposable PostgreSQL. They do not represent production Neon import or production state.

## 3. Opening cohort boundary

The opening cohort is exactly 500 existing BP03 people: 418 sworn and 82 civilian. The BP06 dossier/service-engagement layer does not create people, fill authorised posts, assign substantive ranks, or create BP08 unit memberships. The BP07 career episode acceptance is a separate domain operation. The 500 posts remain vacant until valid BP07 appointments are made; no post occupancy is inferred from a personnel dossier.

## 4. BP06-owned acceptance still required

These are the genuine BP06 gaps identified against the blueprint, not requests to implement another division's subsystem.

1. **Service lifecycle transition matrix:** exercise allowed and rejected transitions across pending start, probationary, active, leave, suspended, secondment, notice and terminal states. Confirm terminal engagements cannot be reactivated and rehire creates a distinct engagement on the same person/dossier.
2. **Idempotency and provenance:** test exact replay, conflicting source-reference reuse, duplicate events, missing authority/provenance and transactional rollback for service transitions.
3. **Effective-time history:** verify historical service state at earlier ticks, backdated/corrective event semantics, and recorded-time versus effective-time treatment. Do not silently rewrite history.
4. **Service-number correction:** prove a replaced number remains reserved, a new number is unique, and issue/change/retirement history is immutable.
5. **Supervision lifecycle:** verify supervisor changes, acting/temporary relationships, relationship closure, overlapping-link rejection and historical reconstruction. BP05 structural reporting remains authoritative for formal post reporting.
6. **Population reconciliation:** test leave, suspension, secondment-in/out, separation, retirement, death and rescission against BP03 life/scope state and population qualification without double counting.
7. **Personnel count projections:** verify category/state counts, distinct-person semantics, former personnel and multiple historical engagements. Vacant posts and roster slots must never count as people.
8. **Personnel dossier completeness/read contract:** provide a bounded personnel-facing read/projection for the fields BP06 owns, explicitly showing unknown/stale/missing upstream references rather than fabricating them.
9. **Cross-domain reconciliation contract:** verify BP06 consumes BP07 career/post references, BP08 assignment references, BP31 final outcomes, BP32 qualifications and BP33 HR events without becoming their source of truth.
10. **Acceptance traceability:** map every BP06 acceptance criterion to a test, evidence record or explicitly named external owner. A green broad regression is not proof of every blueprint criterion.

## 5. Criteria assigned to other blueprint owners

The following specification scenarios are not BP06 implementation gaps. BP06 must provide stable references/projections and verify integration where the owning domain is available.

- Applicant/prospect workflow and recruitment retention: BP33.
- Rank, promotion, retirement eligibility and career progression: BP07.
- Post establishment, funded-post status and structural reporting: BP05/BP34.
- Unit attachment, rosters, deployment, attendance and availability: BP08/BP33/BP37.
- Training, certification, qualification expiry/revocation and academy age/eligibility: BP32.
- Complaint investigation, findings, appeal and case evidence: BP31.
- Access decisions, field-level redaction, restricted reads, exports and emergency access: BP42.
- Population admission, life/death status and total living-person cap: BP03.
- Backup, recovery and cross-domain event replay: BP39.
- Migration governance and database operational controls: BP38/BP44.

BP06 must not claim these as complete merely because a reference column or consumer interface exists.

## 6. Explicit non-claims

- No production Neon schema migration, personnel import or cohort seed has been made.
- The 500-person acceptance is disposable PostgreSQL evidence, not production population.
- No substantive rank, authorised post appointment or BP08 unit membership is created by BP06 cohort provisioning.
- No applicant system, general HR system, academy, discipline case-management system, finance ledger or permission engine is implemented by BP06.
- The BP06 blueprint is approved; the implementation is not complete.

## 7. Next implementation sequence

1. Add focused disposable PostgreSQL lifecycle acceptance for the existing service transition writer; correct only defects demonstrated by those tests.
2. Add effective-time and population reconciliation coverage for the same writer.
3. Complete service-number and supervision-history acceptance.
4. Add the minimal BP06-owned dossier/count projections and consumer contract tests.
5. Produce the final PERS-001–PERS-030 criterion-to-test/owner matrix, then close BP06 only when BP06-owned criteria pass and external dependencies are explicitly evidenced or correctly assigned.

