# BP08, BP32 and BP33 upstream integration plan

**Date:** 2026-12-22  
**Repository:** `Joshuaogri/saltwater`  
**Target branch:** `main`  
**Purpose:** Close the owner-schema and roster-readiness dependencies that keep BP16-C09 partial, without weakening BP16's fail-closed checks or changing production Neon.

## 1. Governing constraints

- BP05/BP06/BP07/BP30/BP32/BP33/BP35/BP37/BP42/BP08 retain their own data and writer ownership.
- The player remains unbound to police personnel until accepted recruitment. No existing personnel record is to be converted into the player.
- BP08's 500-person allocation remains unchanged: 370 proposed unit-post allocations, 20 reserves and 110 progression-pool members. Migration installation must not publish rosters or create appointments.
- Source-proposal archives are immutable historical evidence, not executable migration chains.
- No production Neon migration, seed, import, role grant or data write is authorised by this repository work.

## 2. BP32 qualification/assessment chain

The seven recovered BP32 proposals must be consolidated as one contiguous BP32 owner stream, in this dependency order:

1. 0145 — award-authority base and BP06 verified-award trigger.
2. 0146 — versioned qualification definitions and controlled awards.
3. 0147 — exact award-to-definition binding refinement.
4. 0148 — controlled publication to the BP06 personnel qualification register.
5. 0149 — immutable assessment-outcome evidence and passing-assessment gate.
6. 0150 — final NPC Director assessment-authority contract; this intentionally replaces the earlier assessment function shape.
7. 0255 — one-time opening-baseline qualification evidence, after the final assessment gate.

Required owner interfaces:
- BP30 owns the governance decision and `decision_authorises` reader; BP32 must not duplicate governance decisions.
- BP06 owns `personnel_qualification_reference` and its writer; BP32 publishes an authorised award through that writer.
- BP32's assessment/award functions read the canonical simulation tick and BP06 personnel identity. Those permissions must be granted by their owning domains, not by BP32 reaching into their tables.

No qualification definitions, awards, assessments or opening evidence are seeded by installing this chain.

## 3. BP33 employment/HR chain

The historical employment base has now been recovered from commit `777ad61ff589f2f9b25702c05934d281531dba91` as source proposal `0030_bp33_npc_employment_population_integration.sql`. Its historical form mixes BP33 employment with BP04 staff-role mutations, so the BP33 owner migration must retain only BP33 employment/event ownership and move or remove the BP04 portion.

Proposed dependency order for the BP33 owner chain:

1. 0030 — canonical employment and employment-event foundation (owner-clean port; no BP04 table/function mutation).
2. 0111 — approved leave, cancellation history, actual attendance and availability readers.
3. 0132 — versioned work/rest policy registry.
4. 0134 — controlled, event-backed work/rest policy writer.
5. 0262 — opening police employment materialiser, only after BP05/BP06/BP07/BP42 readers and the BP04 police-employer record are available.
6. 0268 — opening police work/rest policy materialiser, after 0132/0134 and its command-authority dependencies.
7. 0285 — civilian assignment attributes on the canonical employment row.
8. 0286 — controlled civilian employment-start writer.
9. 0287 — one-seat civilian requisition register and controlled lifecycle.
10. 0288 — append-only candidate evidence.
11. 0289 — explicit recurring weekly employee shifts, after contracted-hours attributes exist.

BP33 owns employment, leave, attendance, work/rest and civilian employee shifts. BP03 owns people; BP04 owns employers/establishments; BP06 owns police personnel; BP07 owns career appointments; BP08 owns duty rosters. BP33 must reference those owners and must not create substitute identities, employers, personnel, careers or duty rosters.

## 4. BP08 roster dependency DAG

The 47 recovered BP08 SQL proposals are not a valid linear migration chain. The minimum C09-critical path is:

- Unit model: 0026 → 0048 → 0070, with the BP05 effective-dated post-ownership reader verified before 0070.
- Command and staffing projections: 0123/0124, then roster planning 0127.
- Candidate projection: 0128 is an intermediate shape. 0263 is the later assigned-personnel projection and replaces the earlier output contract; do not install both as independent final readers.
- BP33 integration: 0129/0130/0133/0135/0136 are successive availability, attendance, work/rest and leave refinements. 0137 is the consolidated eligibility reader. 0264 changes opening tick-zero semantics and must be reconciled with, not blindly layered over, the full-shift contract.
- Assignment: 0139 creates controlled NPC slot assignment; 0140 adds release/cancellation history; 0141 adds roster-plan lifecycle; 0142 adds attendance reconciliation.
- Publication: 0265 is the scoped-authority extension of 0151, not a second independent publisher.
- Geographic deployment: 0242 must precede 0241 because deployment orders reference its geographic responsibility and attachment structures. 0245 follows 0242 and requires BP37 temporal configuration.
- Attachment: 0154 is an earlier model; reconcile it with canonical 0242 rather than creating duplicate attachment tables.
- Handover: 0256 extends 0251 with BP15 case-support deployment ownership.
- Opening allocation: 0246/0247/0248 require the relevant BP06/BP07/BP32 owner contracts; the allocation ledger is not an instruction to materialise or appoint personnel.

The final BP08 eligibility reader must be one authoritative function, not several competing definitions of `roster_slot_eligibility_at_tick`.

## 5. Cross-owner grants and reader contracts to prove

| Consumer | Provider | Required contract |
|---|---|---|
| BP32 | BP30 | Execute-only access to the exact governance decision authorisation reader. |
| BP32 | BP06 | Personnel identity/reference read and execute-only access to the controlled qualification-reference writer. |
| BP32 | BP37/runtime owner | Read-only canonical simulation tick. |
| BP33 | BP03 | Person existence/reference validation; no person creation. |
| BP33 | BP04 | Employer and establishment existence/reference validation; no employer creation. |
| BP33 | BP05/BP06/BP07 | Narrow read access for opening police employment eligibility, service and career/post evidence. |
| BP33 | BP42 | Execute-only player-person-binding reader so opening employment excludes the player without reading BP42 internals. |
| BP33 | BP35/core and BP37/runtime | Controlled event-log append interface and canonical simulation tick. |
| BP08 | BP33 | Read-only employment, leave, attendance and work/rest projections needed by the final roster eligibility reader. |
| BP08 | BP06 | Personnel, service and qualification references needed by roster eligibility. |
| BP08 | BP07 | Career/post eligibility projections. |
| BP08 | BP37 | Execute-only active temporal-configuration reader and canonical tick. |
| BP08 | BP42 | Execute-only player-binding and protected-unit permission readers; no direct identity-binding table access. |
| BP08 | BP02 | Read-only approved geography/location references for geographic responsibility. |
| BP08 | BP35/core | Append-only simulation-event recording through owner-approved privileges/interfaces. |

Every grant must be installed by the owning provider's migration stream or a narrowly scoped provider-owned interface migration. A consumer migration must not silently grant itself privileges on another owner's tables.

## 6. Validation sequence

1. Verify all source files and their historical provenance; retain the source archives unchanged.
2. Reconcile the exact function signatures, referenced columns, event contracts, roles and grants for each owner boundary.
3. Author contiguous BP32 and BP33 owner migrations and their checksum-controlled read-only-by-default runners.
4. Author the BP08 dependency DAG as a consolidated owner migration chain, resolving the documented collisions and superseded drafts.
5. Build one current-main disposable PostgreSQL workflow using real upstream owner migrations and minimal canonical fixtures. It must test:
   - schema ownership and least-privilege ACLs;
   - BP32 definition/assessment/award fail-closed behavior and BP06 publication;
   - BP33 employment lifecycle, leave cancellation, actual attendance, work/rest policy, idempotency and weekly-shift conflicts;
   - BP08 full-shift eligibility, single accountable NPC per slot, assignment/reassignment/closure history, paused-tick freeze and player-binding exclusion;
   - rollback, replay, migration checksums and missing-interface rejection.
6. Run BP16's focused disposable suite against the completed owner contracts and reconcile C09 evidence. Keep BP16 at 29/30 until every mapped assertion passes.
7. Only after repository and disposable evidence is complete, prepare a read-only production preflight, exact migration package size in MB, expected database-growth ceiling and explicit operation-specific approval request. No production write is part of steps 1–6.

## 7. Current boundary

- BP08: 47/47 historical source proposals recovered; no ordered owner chain yet.
- BP32: 7/7 qualification/assessment source proposals present; no owner chain yet.
- BP33: 10/10 HR proposals plus recovered historical employment foundation source; no owner chain yet.
- BP16: 29/30 active requirements pass; C09 remains partial.
- Production Neon: untouched by this work.
