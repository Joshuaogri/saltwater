# SW-POL-002 — Opening Police Reserve Establishment

**Project:** Saltwater  
**Policy owner:** BP-05 Police Establishment and Staffing  
**Related owners:** BP-06 Police Personnel, BP-08 Units and Assignments, BP-30 Governance, BP-44 Change Control  
**Status:** APPROVED OPENING-COHORT POLICY RECORD — user-confirmed allocation decision, 30 November 2026; formalised 21 December 2026  
**Effective scope:** Opening 500-person police personnel cohort only  
**Production effect:** None. This record documents the already-approved cohort composition; it does not authorise a database write, import, post assignment or deployment.

## Decision

The opening police personnel cohort contains exactly 500 people, composed of:

| Category | Count |
|---|---:|
| Sworn officers | 398 |
| Reserve personnel | 20 |
| Civilian employees | 82 |
| **Total** | **500** |

The 20 reserves are included within the 500-person cohort. They are not an additional cohort and are not counted as filled authorised posts. The opening establishment allocation therefore distinguishes the 480 personnel allocated to posts from the 20 reserve personnel held outside those post allocations.

## Rules and ownership boundaries

1. **Fixed opening count.** The opening cohort remains 500 personnel: 398 sworn officers, 20 reserves and 82 civilian employees. The 20 reserves are not added on top of 500.
2. **Reserve status.** Reserve personnel remain a distinct personnel category. They are not silently converted into regular sworn-post holders or civilian employees.
3. **No implicit post assignment.** The opening reserve allocation does not fill an authorised BP05 post, create a post appointment, or assign an individual to a position, rank, division, unit, shift or supervisor.
4. **No implicit deployment.** A reserve record does not itself authorise operational deployment. Eligibility, training, availability, command authority and any deployment rules remain subject to their owning systems and approved policy.
5. **BP06 personnel ownership.** BP06 records the individual's personnel dossier, service engagement and service history. It does not own the authorised establishment or post-fill decisions.
6. **BP05 establishment ownership.** BP05 remains authoritative for authorised posts, staffing establishment, position definitions and post allocation. This decision does not change the 524 authorised-post count.
7. **BP08 assignment ownership.** BP08 remains authoritative for unit assignments. This decision creates no unit assignments.
8. **No fabricated supervision.** No supervisor relationship is inferred from reserve status or cohort order. Existing supervision-link count remains zero until valid named relationships are established by the proper owner.
9. **Academy cross-reference.** The 34 Academy employees remain part of the 82 civilian employees and retain BP32-owned Academy personnel-file references. They are not additional people.
10. **Change control.** Any change to reserve strength, reserve eligibility, deployment powers or the relationship between reserve personnel and authorised posts requires a separately approved policy/establishment change. This opening allocation record cannot be used to infer those later rules.

## Canonical source and reconciliation

- Opening cohort manifest: `data/people/saltwater-opening-bp06-personnel-cohort-v1.json`.
- Category allocation source: `data/people/saltwater-opening-police-person-category-allocation-v1.json`.
- BP05 authorised-post source and establishment: BP05-owned position definitions and authorised-post records.
- BP06 personnel and service records: BP06-owned schema and opening cohort links.

The manifest's category counts are 398 sworn officers, 20 reserves and 82 civilian employees. The 34 Academy employees are included in the civilian count. The production database contains 500 personnel and 500 active engagements; no post, unit or supervisor assignment is implied by those counts.

## Acceptance checks

- [x] Cohort totals exactly 500.
- [x] Reserve count exactly 20 and included within the 500.
- [x] Civilian count exactly 82, including 34 Academy employees.
- [x] No reserve-driven BP05 post-fill mutation.
- [x] No reserve-driven BP08 unit-assignment mutation.
- [x] No supervisor identities or links invented.
- [x] Production records remain unchanged by this documentation decision.

## Approval boundary

This policy record formalises the user's previously approved opening allocation. It does not approve changes to production data, additional staffing, post appointments, unit assignments, reserve deployment, or downstream policy. Those actions remain subject to their respective explicit approval and owner workflows.
