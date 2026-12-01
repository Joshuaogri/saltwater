# Cross-division test overlap audit — BP06–BP14

**Date:** 2026-12-01  
**Branch:** `main`  
**Authority:** Original BP01–BP44 specifications; test rationalisation register.

## Scope

This first semantic overlap pass examines the original acceptance catalogues for BP06–BP14. It does not retire or renumber any acceptance ID. BP01–BP04 remain outside the reduction scope per the user's direction. BP05 remains protected because its architecture coverage is substantial.

The reviewed catalogues contain:
- BP06: 30 PERS scenarios
- BP07: 44 CAREER scenarios
- BP08: 40 UNIT scenarios
- BP09: 58 RES scenarios
- BP10: 90 PAT scenarios
- BP11: 120 COM scenarios
- BP12: 100 IM scenarios
- BP13: 100 CA scenarios
- BP14: 140 CG scenarios

**Total reviewed: 722 scenario IDs.** This is a count of specification catalogue rows, not 722 automated test functions.

## Candidate shared-contract groups

These groups have repeated cross-domain invariants. They are candidates for shared fixtures and parameterised integration harnesses, not permission to remove the domain-specific outcomes.

| Shared contract | Original scenarios | Consolidation opportunity | Assertions that must remain |
|---|---|---|---|
| Living-person cap and canonical identity | PERS-022; CAREER-035; UNIT-035; RES-057; PAT-066; CG-024, CG-093, CG-134 | One shared BP03 population-cap fixture can drive each domain adapter in a parameterised contract suite. | Personnel admission, career recruitment, unit staffing, resource-triggered person creation, patrol contact/person creation and generated-occurrence participants must each prove the correct domain-specific block/hold/reuse result. |
| Paused simulation clock | CAREER-005, CAREER-033; UNIT-037; RES-038; PAT-067–068; CG-091–093 | Reuse one paused-clock fixture and temporal assertion helper across the relevant domains. | No career/probation progression, deployment transition, reservation/expiry/maintenance time, patrol elapsed time or queued NPC/event progression while paused; exact resume state retained. |
| Idempotent event delivery and replay | PERS-004; CAREER-028; UNIT-022; RES-011, RES-040; PAT-016, PAT-069; CG-009–010, CG-098 | Shared idempotency helper and duplicate-delivery fixture; parameterise the domain writer and conflicting-payload case. | Each writer's own event identity, side effects, quantity/assignment changes, conflict response and audit record. Same-key/different-payload rejection must remain explicit. |
| Event-sourced projection rebuild and historical queries | PERS-025–026; CAREER-038; UNIT-040; RES-050; PAT-070; CG-099, CG-136 | Shared event replay/rebuild harness can supply deterministic event histories and compare current/historical projections. | Each domain's authoritative projection, effective-time semantics, provenance, correction handling and restore result. |
| Access denial, audit and information minimisation | PERS-023–024; CAREER-039, CAREER-044; UNIT-038; RES-012, RES-051; PAT-063; CG-089–090, CG-139 | Shared principal/role fixture, denial assertion and audit verifier; table-driven protected-resource cases. | Distinct personnel, panel, roster, restricted resource, patrol lookup and hidden-occurrence data boundaries. No cross-domain permission assumption or accidental disclosure. |

## Important non-duplicates

The following scenarios may look similar but test different outcomes and must not be collapsed into a single opaque pass/fail:
- **PERS-021 vs UNIT-006/007:** living personnel headcount is not authorised establishment capacity or post occupancy.
- **PERS-022 vs CAREER-035 vs UNIT-035 vs RES-057 vs PAT-066 vs CG-024/093/134:** all share the population cap, but each domain must prove it cannot bypass BP03 through its own creation/assignment pathway.
- **CAREER-005 vs UNIT-037 vs RES-038 vs PAT-067 vs CG-091–093:** the common clock freeze does not make career, deployment, asset reservation, patrol activity and event queue state equivalent.
- **PERS-004 vs CAREER-028 vs UNIT-022 vs RES-011/040 vs PAT-016/069 vs CG-009/010/098:** idempotency is a shared contract; the side effects and duplicate/conflict semantics are owned by each writer.
- **PERS-025/026 vs CAREER-038 vs UNIT-040 vs RES-050 vs CG-099/136:** projection rebuild, historical query and full restore are related but not interchangeable.
- **Security cases:** common harnesses can test principal setup and audit mechanics, but each domain's data classification and permitted projection remain separately asserted.

## Initial reduction decision

No canonical scenario ID is retired in this pass. The valid reduction target is duplicated **test code, fixtures, setup and repeated workflow execution**, not the scenario inventory. The next implementation step is to inspect the corresponding automated test modules and acceptance SQL, select one shared contract at a time, then replace duplicate harness code with parameterised helpers while preserving the scenario IDs as explicit test vectors.

## Dashboard reconciliation warning

The current BP01–BP44 completion dashboard still records BP01 and BP03 as criterion-level reconciliation pending, while BP02 and BP04 are recorded verified. The user has clarified that BP01–BP04 are already done and must be excluded from rationalisation. This audit therefore does not change their completion statuses or reinterpret the dashboard; the discrepancy between the user's completion direction and the dashboard's criterion-level evidence record must be reconciled separately using the actual BP01/BP03 evidence. BP05 remains at its recorded substantial/partial state and is protected from broad reduction.
