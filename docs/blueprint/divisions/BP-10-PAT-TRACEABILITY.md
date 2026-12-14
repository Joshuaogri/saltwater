# BP10 PAT-001–PAT-090 ownership and evidence reconciliation

**Status:** Reconciled ownership register; not a pass declaration. Concrete NPC patrol reader/executor and the evidence-gated BP02 access-node resolver are now implemented and covered by focused fast-feedback tests.  
**Canonical source:** BP-10-PATROL-OPERATIONS.md, §22.  
**Rule:** BP10 owns patrol/field execution records. Other divisions retain their own authoritative records and are tested through interface contracts. A PAT scenario is not passed merely because a related component exists.

## Scenario ownership

| ID | Scenario | Owning divisions / interfaces |
|---|---|---|
| PAT-001 | Start with valid attendance/assignment/capability | BP08, BP33, BP32 |
| PAT-002 | Rostered officer absent | BP08, BP33 |
| PAT-003 | Stale assignment | BP08 |
| PAT-004 | Approved plan never executed | BP10 |
| PAT-005 | Amend patrol plan | BP10, BP30 |
| PAT-006 | Route uses canonical roads | BP10, BP02 |
| PAT-007 | Closed/inaccessible route | BP10, BP02 |
| PAT-008 | Travel with congestion/weather | BP10, BP35 |
| PAT-009 | Planned versus actual route | BP10, BP02 |
| PAT-010 | Checkpoint reached | BP10 |
| PAT-011 | Checkpoint missed | BP10 |
| PAT-012 | No confirmed patrol presence | BP10 |
| PAT-013 | Directed patrol | BP10, BP08 |
| PAT-014 | Patrol visibility effect | BP10, BP14, BP35 |
| PAT-015 | Receive dispatch task | BP11, BP10 |
| PAT-016 | Duplicate dispatch | BP11, BP35 |
| PAT-017 | Unit already committed | BP08, BP11 |
| PAT-018 | Priority changes en route | BP11, BP10 |
| PAT-019 | Unit departs | BP10, BP11 |
| PAT-020 | At address, not access point | BP10, BP02, BP04 |
| PAT-021 | Cancel after movement | BP10 |
| PAT-022 | Self-initiate task | BP10, BP11 |
| PAT-023 | Self-initiate outside authority | BP05, BP10, BP42 |
| PAT-024 | Public assistance contact | BP10 |
| PAT-025 | Anonymous person | BP03, BP10 |
| PAT-026 | Voluntary contact refusal | BP10, BP25 |
| PAT-027 | Suspicious circumstance | BP10, BP13 |
| PAT-028 | Conflicting observations | BP10, BP21 |
| PAT-029 | Limited negative observation | BP10 |
| PAT-030 | Unverified identity | BP03, BP10 |
| PAT-031 | Uncertain registration | BP10, BP03 |
| PAT-032 | Unsafe traffic stop | BP10, BP09 |
| PAT-033 | Roadside collision | BP10, BP12 |
| PAT-034 | Specialist task | BP08, BP32, BP10 |
| PAT-035 | Request assistance | BP10, BP11 |
| PAT-036 | No assistance available | BP11, BP08 |
| PAT-037 | Assistance not acknowledged | BP11, BP10 |
| PAT-038 | Stale officer status | BP08, BP10 |
| PAT-039 | Officer distress | BP10, BP11 |
| PAT-040 | Communications outage | BP11, BP37 |
| PAT-041 | Missing qualification | BP32, BP08, BP10 |
| PAT-042 | Qualification suspended mid-task | BP32, BP08, BP10 |
| PAT-043 | Vehicle unserviceable | BP09, BP10 |
| PAT-044 | Patrol consumes stock | BP09, BP10 |
| PAT-045 | Missing equipment | BP09, BP10 |
| PAT-046 | Initial scene protection | BP22, BP10 |
| PAT-047 | Possible evidence | BP23, BP10 |
| PAT-048 | Scene handover unacknowledged | BP22, BP10 |
| PAT-049 | Arrest | BP25, BP10 |
| PAT-050 | Custody transfer | BP26, BP10 |
| PAT-051 | Formal interview starts | BP19, BP10 |
| PAT-052 | Intelligence report | BP21, BP10 |
| PAT-053 | Surveillance task | BP20, BP10 |
| PAT-054 | Case referral | BP15, BP10 |
| PAT-055 | Partial completion | BP10 |
| PAT-056 | End shift with active task | BP10, BP08, BP11 |
| PAT-057 | Equipment not returned | BP09, BP10 |
| PAT-058 | Handover to incoming unit | BP10, BP08, BP11 |
| PAT-059 | Briefing received after event | BP10, BP35, BP42 |
| PAT-060 | NPC chooses field action | BP10, BP35, BP36, BP42 |
| PAT-061 | Player consequential choice | BP01, BP10 |
| PAT-062 | Player asks unavailable action | BP01, BP10 |
| PAT-063 | Unauthorised lookup | BP42, BP10 |
| PAT-064 | Hidden culprit exists internally | BP01, BP14, BP42 |
| PAT-065 | Materially connected person | BP03, BP10 |
| PAT-066 | Population cap reached | BP03 |
| PAT-067 | Player exits | BP01, BP37 |
| PAT-068 | Player resumes | BP01, BP37 |
| PAT-069 | Duplicate event replay | BP35, BP38, BP39 |
| PAT-070 | Out-of-order events | BP35, BP37, BP38 |
| PAT-071 | Engine replay | BP35, BP39 |
| PAT-072 | Report amended | BP10, BP38 |
| PAT-073 | Late report | BP10, BP37, BP38 |
| PAT-074 | Conduct complaint | BP31, BP10 |
| PAT-075 | Performance metric | BP10, BP41 |
| PAT-076 | Map contradicts text | BP40, BP02, BP10 |
| PAT-077 | Low location confidence | BP02, BP10 |
| PAT-078 | Multi-unit task | BP08, BP11, BP10 |
| PAT-079 | Beat detachment | BP08, BP10 |
| PAT-080 | Utility/weather disruption | BP35, BP10 |
| PAT-081 | Unauthorised interagency request | BP05, BP30, BP42 |
| PAT-082 | New person breaches cap | BP03 |
| PAT-083 | Police headcount duplicated | BP03, BP06 |
| PAT-084 | Invalid location | BP02, BP10 |
| PAT-085 | Duty restriction mid-shift | BP33, BP32, BP08, BP10 |
| PAT-086 | Unverified claim in assessment | BP10, BP21 |
| PAT-087 | Later review finds error | BP10, BP31, BP38 |
| PAT-088 | Handover rejected | BP10, BP08, BP11 |
| PAT-089 | Historical disposed vehicle | BP09, BP38, BP10 |
| PAT-090 | Full task lifecycle | BP10, BP08, BP11, BP12, BP35, BP37, BP38, BP42 |

## Evidence mapping

| Scenario group | Required evidence / existing test anchors | Acceptance position |
|---|---|---|
| PAT-001–005, 013, 019, 021–032, 055–056, 058, 072–073, 075, 077, 084, 086–088, 090 | BP10 lifecycle/attendance/movement/observation/handover SQL acceptance; runtime field-activity, movement and observation tests; reporting and chronology tests | Existing slices are evidence only for the behaviours they assert. Full cross-interface scenarios remain open. |
| PAT-006–009, 020, 076–077, 084 | BP02 release and identity-map acceptance; BP10 route planner tests; test_bp10_access_node_connector.py | Route planner and resolver tests pass. Proposal 0193 is installed and its fail-closed SQL acceptance passed in disposable PostgreSQL. The approved connector table still requires reviewed mapping records; unresolved links cannot be used. |
| PAT-010–012, 075, 079 | bp10_patrol_coverage_evidence_acceptance.sql; test_bp10_coverage_evidence_contract.py; BP10 checkpoint/coverage lifecycle tests | Verified checkpoint coverage is measured; shift/beat variance and presence-duration reconciliation still require end-to-end acceptance. |
| PAT-015–018, 033–040, 035–037, 078, 088, 090 | BP11 dispatch lifecycle, assignment, deployment-state and BP12 handover acceptance; BP10 handover tests | Interface ownership is mapped. Consolidated concurrent dispatch/field/handover acceptance remains open. |
| PAT-041–045, 057, 089 | BP32 qualification, BP08 deployment, BP09 resource lifecycle/vehicle readiness acceptance | BP09 is authoritative for resources. BP10 must consume live readiness and preserve equipment-return discrepancies. End-to-end patrol scenarios remain open. |
| PAT-046–054 | BP22 scene, BP23 exhibit, BP25 arrest, BP26 custody, BP19 interview, BP21 intelligence, BP20 surveillance and BP15 referral acceptance | Cross-division interface contracts; BP10 records observation/referral/handover only and must not duplicate the receiving division's authoritative record. |
| PAT-059–064, 067–071, 080–083, 085 | BP01 player agency/hidden-truth tests; BP03 population cap; BP35 event engine; BP36 NPC knowledge; BP37 clock; BP42 access-control tests | Global simulation invariants. Must be exercised from the BP10 field workflow, not reimplemented inside BP10. |
| PAT-074, 087 | BP31 professional-standards and BP38 append-only correction/audit acceptance | BP10 supplies source records; it does not adjudicate complaints or overwrite original reports. |

## Consolidated acceptance gate

The final BP10 gate must prove, in one disposable PostgreSQL scenario, all of the following:

1. The concrete PostgresNPCPatrolInputReader derives NPC patrol eligibility from effective BP08 assignment/membership, BP33 verified attendance, active NPC service/career identity, BP08 qualification/dispatch readiness, BP09 unit resource readiness and the BP37 tick; its focused runtime tests pass.
2. PostgresNPCPatrolActivityExecutor uses the selected NPC person identity and BP10's durable start_field_activity writer, revalidating eligibility in the same transaction; no player credential is substituted.
3. The access-point origin resolves through proposal 0193 to exactly one approved, physically verified and legally authorised BP02 road node; missing, stale, ambiguous or rejected mappings fail closed.
4. Route legs, movement, checkpoints and coverage evidence reconcile without inferred presence minutes.
5. Shift-end handover transfers responsibility only after recipient acceptance; rejected/pending handover leaves responsibility with the current owner.
6. Reports, amendments, observations and cross-division referrals retain immutable provenance and correct owner boundaries.
7. Dispatch, incident, attendance, resource, clock, population, security and NPC-knowledge interfaces pass their existing owner-side contracts without duplicate records.

**No blanket pass is recorded here.** All 90 scenarios have owner/interface mappings. The NPC adapter and connector fail-closed tests have focused passing evidence, but reviewed mapping data, full route graph/travel-policy integration, shift-end handover, coverage variance, reporting/review and the consolidated PAT acceptance gate remain open.
