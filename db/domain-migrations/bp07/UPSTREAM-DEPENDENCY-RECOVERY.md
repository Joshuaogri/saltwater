# BP07 upstream dependency source recovery

## Provenance and safety

The following historical owner SQL sources were recovered verbatim from repository commit `1f2598ead5ea9841ddb850ee626d7e6d49c3c131` into their respective owner `source-proposals/` directories. They are preserved as source evidence only. They are not executable migrations, have not been replayed, and must not be bulk-imported into Neon. The current production baseline is materially different; each owner must reconcile its own schema, grants, migration ledger and runtime contract before preparing a new migration.

## Recovered source files

- BP05: 0042 command succession/acting command; 0052 chief interview assessment; 0055 chief term ledger; 0056 chief term lifecycle writer; 0261 Chief position qualification policy.
- BP06: 0024 personnel service records; 0071 temporal personnel reporting readers; 0211 controlled rehire service appointment; 0217 BP30 qualification approval reference support.
- BP08: 0026 unit deployment; 0048 effective unit membership; 0070 temporal post ownership readers; 0122 BP42-protected unit roster reader; 0241 controlled unit deployment orders.
- BP09: 0160 vehicle fleet operations; 0185 vehicle dispatch readiness gate.
- BP30: 0061 governance authority records.
- BP31: 0110 minimum professional-standards interface.
- BP32: 0145 qualification award authority gate; 0146 qualification definition and award; 0147 exact award-to-BP06 binding; 0148 publish award to BP06; 0149 assessment outcome evidence gate; 0150 assessment authority gate.
- BP37: 0057 temporal configuration persistence; 0113 world-date-at-tick reader.
- BP42: 0042 actor/session authorization; 0072 decision-scoped permission reader.

## Current authoritative production baseline

BP07 migrations 0001–0004 are installed in Neon production. The 500 career episodes and opening events are present; the career profile returns 500 rows and the timeline returns 918 rows (500 opening plus 418 initial rank events). BP06 migrations 0001–0008 are installed; the BP06-owned opening-rank writer recorded 418 substantive Constable assignments (398 sworn officers and 20 reserves), with 82 civilians unranked and all posts vacant. BP30 migrations 0001–0002 are installed, with no grants or decisions. BP37 migrations 0001–0002 are installed, with no registered or active calendar. The following operational owner interfaces or production facts remain absent from the audited production baseline:

- BP06: `sw_police.personnel_service_current` and `sw_police.transition_personnel_service_engagement(...)` are installed. The low-level transition writer is restricted to the BP07 career owner; BP07 must enforce BP30/BP42 decision checks before calling it.
- BP08: `sw_police.unit_membership` and `sw_police.unit_roster_at_tick(uuid,text,bigint)`.
- BP30: the `sw_governance.decision_authorises(text,text,text,text,text,bigint)` reader is installed; authority grant and decision tables are empty, and trusted BP30 record writers remain pending BP42 actor/session integration.
- BP32: qualification definitions, controlled assessment evidence and award publication to BP06.
- BP37: schema, registry and `world_date_at_tick(bigint)` reader are installed; no active temporal configuration is registered, so date conversion fails closed.
- BP42: migrations 0001–0002, `sw_auth` principal/session/permission schema and `sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)` are installed. Production has zero policy versions, principals, sessions, principal-role assignments, permission grants or audit rows. Verified external login/session provisioning and BP42-to-player identity binding remain unavailable.
- BP05: Chief-term tables and lifecycle writer are installed (BP05 12/12); Chief selection-cycle, acting-command and succession-handover interfaces remain outstanding. The term lifecycle requires a valid BP07 post appointment, active BP37 calendar, running player-present runtime and BP42 authenticated incumbent session for renewal.
- BP31: professional-standards findings interface used by promotion eligibility.

## Required owner-first implementation order

1. BP37 temporal configuration and BP30 governance decision validation (the read-only authority reader is installed and granted to BP37 runtime; trusted record writers and approved decisions remain pending). These are prerequisites for exact retirement boundaries and any authoritative personnel decision.
2. BP42 session identity and decision-scoped permission schema are installed. Production has no verified principal, session or permission grant. Complete verified external login/session provisioning and the confidential promotion-panel reader before restricted panel access or trusted BP30 governance writers are enabled.
3. BP06 controlled service lifecycle writer for retirement/separation/rehire. The current-service projection is installed; BP06 remains the sole owner of personnel/service state.
4. BP08 unit membership and protected roster reader. BP08 remains the sole owner of unit membership and deployment.
5. BP32 qualification definitions, assessment evidence and award publication; BP31 professional-standards current finding reference.
6. BP05 chief-term, renewal, selection-cycle and succession lifecycle, consuming BP06/BP07/BP30/BP37 interfaces without duplicating them.
7. BP07 action writers and runtime adapters: promotion, post/unit transfer, retirement coordination, succession handover, promotion-panel access, service-credit decisions and owner handover. Each must use the exact version-pinned owner interfaces in `runtime/bp07_dependency_contracts.py` and fail closed when any contract is absent or mixed.

## Guardrails

- Never replay the historical global migration sequence into production.
- Never install an owner interface under BP07's schema ownership.
- Never accept a free-form `authority_ref` as proof of a BP30 grant.
- Never expose confidential promotion-panel material without BP42 session-scoped permission checks and durable audit.
- Never infer ranks above the policy-approved initial Constable baseline, qualifications, post appointments, unit memberships, service credit or chief tenure for the 500 opening personnel.
- Keep the BP07 PR draft until all owner packages, integration tests, runtime wiring and production verification are complete.


## BP05 Chief-term production status — 2026-12-22

BP05 Chief-term schema and lifecycle writer are installed in production (BP05 ledger 12/12). BP07 migration 0005 grants BP05 read/reference access to the authoritative career episode and post appointment tables without appointment write access. Global BP35 migration 0012 is installed with both source-event foreign keys. The fingerprint guard fix is on main.

Production currently has one vacant authorised Chief post, zero career post appointments, zero Chief-term records and zero Chief-term lifecycle events. This is an intentional, truthful state: the player has not supplied a Chief appointment decision, and no synthetic appointment or term is to be inserted. A valid BP07 appointment and approved active BP37 calendar are required before a Chief term can be created. Runtime must be running/player-present; renewal additionally requires a verified BP42 session bound to the incumbent and a scoped permission. BP30 authority records and BP42 principal/session/permission records remain empty. Chief selection-cycle, acting-command and succession handover remain outstanding.
