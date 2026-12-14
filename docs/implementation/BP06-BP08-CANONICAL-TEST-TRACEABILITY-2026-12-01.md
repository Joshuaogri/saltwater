# BP06–BP08 canonical acceptance traceability — 2026-12-01

**Authority:** restored BP01–BP44 specifications on `main`.  
**Purpose:** conservative mapping of assertions actually inspected in current SQL tests to original PERS/CAREER/UNIT acceptance scenarios.  
**Disposition:** traceability candidates only; no scenario is marked passed solely from a thematic match.

## BP06 — PERS-001–PERS-030

| Test asset | Observed assertion | Candidate canonical scenario(s) | Mapping status |
|---|---|---|---|
| `bp06_npc_personnel_career_acceptance.sql` | Serving personnel dossier is linked to a person; initial rank and authorised post are created; invalid initial rank rejected; replay is idempotent; personnel/career/post/unit histories reconcile | PERS-001, PERS-003, PERS-004, PERS-007 | Partial: no evidence here for all required identity, provenance and history edges |
| `bp06_npc_recruit_progression_acceptance.sql` | NPC recruit dossier, supervisor linkage, probation progression/confirmation, replay and rank/post progression | PERS-001, PERS-003, PERS-004; CAREER-001, CAREER-006 | Cross-domain supporting evidence; PERS-002 applicant-without-appointment is not established by the inspected assertions |
| `bp06_qualification_eligibility_acceptance.sql` | Leave blocks operational appointment; missing/unverified qualification blocks specialist appointment; verified qualification permits appointment; replay checked | PERS-008, PERS-009 | Partial: qualification ownership/expiry semantics and full historical validity need separate proof |
| `bp06_service_career_continuity_acceptance.sql` | Leave projection; effective post transfer; rank closure; immutable history; replay; current and historical views | PERS-009, PERS-013 (only if the inspected relationship assertion is present), PERS-026 | Partial/supporting: this test primarily proves service/career/post continuity, not the full PERS lifecycle |
| `bp06_temporal_personnel_reporting_acceptance.sql` | Effective supervisor/reporting links; no duplicate occupancy rows; current and historical tick reads; reader security boundary | PERS-013, PERS-014, PERS-026, PERS-023 | Partial: exact temporary-acting and access-denial coverage must be confirmed against the complete SQL assertions |

The original BP06 catalogue contains PERS-001 through PERS-030. The current BP06 SQL labels `BP06-AT-01`, `BP06-AT-02`, and `BP06-AT-03` are legacy consolidated identifiers, not canonical PERS IDs. They cannot be counted as a complete pass of the original PERS catalogue.

Not evidenced by the inspected BP06 tests as complete acceptance: PERS-005, 006, 010–012, 015–020, 021–025, 027–030. Some may have supporting implementation evidence elsewhere; this document does not assert absence of implementation, only absence of a proven mapping in these test assets.

## BP07 — CAREER-001–CAREER-044

| Test asset | Observed assertion | Candidate canonical scenario(s) | Mapping status |
|---|---|---|---|
| `bp06_npc_recruit_progression_acceptance.sql` | Valid person/personnel identity, recruit episode, probation and confirmation | CAREER-001, CAREER-006 | Supporting evidence; no complete recruit/probation catalogue pass |
| `bp07_npc_post_vacate_acceptance.sql` | Post-vacating event, future/effective tick boundary, exact replay, membership closure, rank preserved, duplicate closure rejected | CAREER-011, CAREER-036, CAREER-041 (boundary overlap only) | Supporting evidence; principally post/appointment lifecycle, not a full career transfer catalogue |
| `bp07_npc_post_transfer_acceptance.sql` | Transfer between authorised posts/units, effective handover, exact replay, old/new membership, rank unchanged, source post reused | CAREER-011, CAREER-036, CAREER-041 | Partial; no proof of all career policy and player-choice cases |
| `bp07_npc_rank_transition_acceptance.sql` | Immutable rank closure, exact replay, duplicate closure rejection, later rank row at effective boundary | CAREER-010, CAREER-036 | Partial; no promotion vacancy/selection/eligibility policy proved by this test alone |
| `bp07_retirement_contract_acceptance.sql` | Retirement writer contract, BP37 temporal configuration guard, career-ended event and post closure boundary | CAREER-019, CAREER-026 | Contract-level only; not positive-path acceptance |
| `bp07_retirement_positive_path_acceptance.sql` | 35-year service retirement, service-credit decisions/conflicts/reversal/unresolved state, Chief renewal/player principal controls, append-only events, idempotency, BP06 engagement close, BP07 career end, BP08 membership close, post vacancy and successor cycle | CAREER-019, CAREER-021–CAREER-028, CAREER-038, CAREER-040 | Broad integrated supporting evidence; scenario-by-scenario assertions still need explicit extraction and mapping |

The original BP07 catalogue contains CAREER-001 through CAREER-044. The positive retirement workflow is large and cross-domain; it must not be counted as all 44 scenarios. Its BP05 Chief-term and BP08 membership assertions are evidence for those interfaces, not replacement BP05/BP08 acceptance suites.

Not mapped by the inspected tests as complete acceptance: CAREER-002–005, 007–009, 012–018, 020, 029–035, 037, 039, 041–044. The list is a traceability gap, not a claim that no implementation exists.

## BP08 — UNIT-001–UNIT-040

The inspected BP07 tests provide cross-domain evidence only:
- NPC post transfer/vacating and retirement close/open BP08 unit-membership intervals at effective ticks.
- Effective unit supervisory readiness reads current membership, current authorised-post ownership and substantive rank supervision, and rejects understrength/non-supervised dispatch readiness.
- These checks provide candidate evidence for UNIT-013, UNIT-016/017, UNIT-020/021, UNIT-031 and UNIT-034 only where the corresponding exact assertion is present.

They do not establish the complete UNIT-001–UNIT-040 catalogue. The division specification itself states that temporal ownership reconciliation is not a full unit acceptance suite and that no opening-cohort memberships were fabricated.

## Test rationalisation decision

1. **No test or canonical acceptance ID is retired.**
2. The overlapping BP06 fixture setup is a code-maintenance candidate, not a duplicate acceptance scenario. Extracting it would not reduce the number of unique assertions.
3. BP07 concurrency setup and dependent transfer/rank/readiness tests remain sequential. Their dependency is intentional and must be preserved.
4. The retirement positive-path test must remain an integrated cross-domain test. Any later split must preserve transaction boundaries, replay, service-credit conflict/reversal, temporal guards, player-principal checks and all BP06/BP07/BP08 side effects.
5. Before any acceptance status is changed, create a row-level matrix linking each canonical ID to an exact assertion location, runner invocation, successful run SHA, and evidence artifact. An untested or unmapped ID remains unverified.

## Next executable step

Extract assertion-level line ranges and run-order dependencies for the BP06/BP07 SQL files, then compare those with the canonical requirement register and CI runner. Only after a disposable end-to-end run can a fixture helper be introduced safely. Production Neon remains untouched.


## CI runner reconciliation — important execution gap

Inspection of `.github/workflows/pkg001-disposable-postgres.yml` confirms the workflow explicitly executes:
- `personnel_service_acceptance.sql` and `career_history_acceptance.sql` (legacy broad tests);
- `bp06_npc_recruit_progression_acceptance.sql`;
- `bp06_qualification_eligibility_acceptance.sql`;
- `bp06_service_career_continuity_acceptance.sql`;
- `unit_deployment_acceptance.sql`.

The workflow does **not** currently invoke the following inspected test assets as independent steps:
- `bp06_npc_personnel_career_acceptance.sql`;
- `bp06_temporal_personnel_reporting_acceptance.sql`;
- `bp07_npc_post_concurrency_acceptance.sh` and its setup script;
- `bp07_npc_post_vacate_acceptance.sql`;
- `bp07_npc_post_transfer_acceptance.sql`;
- `bp07_npc_rank_transition_acceptance.sql`;
- `bp07_effective_unit_supervisory_readiness_acceptance.sql`;
- `bp07_retirement_contract_acceptance.sql`;
- `bp07_retirement_positive_path_acceptance.sql`.

This means their existence in the repository is not evidence that the current PKG-001 workflow runs them. Some may be invoked by a separate focused workflow or another orchestrator; that must be verified before any status is assigned. In particular, do not claim the current PKG-001 run validates these files unless a workflow step or called script proves it.

**Runner decision:** do not add these steps blindly. The BP07 files have documented fixture-order dependencies, and the concurrency script requires a separate-session runner. The next change must establish a deterministic disposable test sequence (including fixture setup, shell execution, transaction cleanup and prerequisites) and run it end-to-end. No production database is involved.


## BP08 NPC unit governance and command continuity — 2026-12-04
BP08 section 21 specifies NPC organisational agency, command accountability and succession, unit lifecycle/readiness decision boundaries, deployment discretion, player-role authority and simulation-time/audit controls. It reinforces existing ownership: BP05 authorises posts/command hierarchy, BP06 owns personnel status, BP07 owns career/rank history, BP09 owns resources, BP10/BP11/BP12 own patrol/dispatch/incident execution, BP15/BP16 own case direction, BP32 owns qualifications, BP37 owns simulation time, BP42 owns permissions and BP44 governs change. All personnel and institutional actors remain NPCs; the user is the sole player. No unit hierarchy, roster, shift pattern or individual post allocation was invented. This is specification-only; no UNIT acceptance status changes, no tests rerun and no production Neon write.


## BP08 establishment governance and workforce planning — 2026-12-04
BP08 section 22 defines the use of approved BP05 establishment as the controlling capacity; workforce-planning inputs and source ownership; NPC allocation proposal/validation/approval/execution/reconciliation; person-to-post and unit-membership safeguards; bounded temporary capacity exceptions; provenance-rich planning outputs; and NPC/player authority boundaries. It explicitly preserves the existing BP08 temporal ownership test's narrow evidence scope (31 units and 480 authorised posts) and does not claim individual NPC allocation, opening roster population or full UNIT-001–UNIT-040 acceptance. No acceptance status changed, no tests rerun, no new staffing numbers or unit hierarchy invented, and no production Neon write.


## BP08 command and supervisory governance — 2026-12-04
BP08 section 23 operationalises effective-dated command resolution, typed/scoped supervisory relationships, policy-sourced span-of-control validation, vacancy/absence/conflict/acting continuity, NPC decision boundaries and auditable reconciliation. It explicitly leaves command hierarchy, post titles, deputies, succession order, individual supervisory assignments, numerical span limits and shared event/status vocabularies unresolved pending source-owner approval. This is specification-only: no appointments or supervisory relationships populated, no acceptance status changed, no tests rerun, and no production Neon write.


## BP08 membership and posting lifecycle — 2026-12-04
BP08 section 24 specifies time-bounded unit membership, eligibility preconditions, primary posting and transfer transitions, temporary attachment/task-group controls, end/suspension/cancellation/correction, handover, notification, reconciliation, derived roster views and access filtering. It preserves source ownership across BP05/BP06/BP07/BP32/BP33/BP37/BP42 and does not invent individual postings, unit staffing, shift patterns or attachment duration limits. Existing effective-tick ownership, membership interval, overlap-guard and planned-end evidence is reused only for the exact assertions it proves. This is specification-only: no acceptance status changed, no tests rerun, no live roster populated and no production Neon write.
