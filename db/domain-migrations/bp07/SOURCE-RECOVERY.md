# BP07 recovered source proposals

This directory preserves the 24 BP07 SQL proposal files from historical source commit
`1f2598ead5ea9841ddb850ee626d7e6d49c3c131`. They are archived as **source evidence only** and are deliberately
not named as executable migrations. The current production branch did not contain
these files, and the historical files are not safe to replay directly.

## Production integration findings

The live Neon production database has BP05 and BP06 structures, including the
500-person BP06 cohort, but currently has no BP07 career tables or migration ledger.
It also lacks several historical cross-domain prerequisites used by these proposals:
`sw_auth`, `sw_player`, `sw_governance`, BP08 unit/resource tables, and BP42
permission infrastructure. BP05 chief-term/succession tables are also absent.

The historical proposals additionally assume a career-episode foundation that
was created in legacy global migration 0043. That migration is not part of the
current production migration lineage. The legacy global migration sequence must
not be replayed wholesale.

## Required integration work

1. Define a BP07-owned career-episode foundation compatible with the installed
   BP06 personnel/service contract and current BP05 rank/post definitions.
2. Add a BP07-owned checksum ledger and guarded migration runner; do not write
   to the legacy global migration ledger.
3. Adapt the recovered career, rank, post, transfer, acting, retirement,
   probation and service-credit logic to the current schema and owner contracts.
4. Integrate promotion-board decisions with BP30 governance authority and BP42
   confidential-record access only after those owner interfaces are installed
   and verified. Do not substitute free-form authority strings for live grants.
5. Integrate chief succession through BP05's owner-controlled chief-term
   lifecycle; do not create duplicate BP07 chief records.
6. Validate the full stream and 500-person career materialisation on disposable
   PostgreSQL before any production write.
7. Apply to Neon only after preflight confirms exact checksums, expected database
   baseline, target database, growth ceiling and approval reference.

## Historical source inventory

The source proposal names are retained unchanged. Their original order is not
necessarily a valid execution order; dependency ordering must be established
during adaptation. No source file in this directory is executable by the BP06
migration runner or any production workflow.

## Detailed live dependency comparison

The proposal SQL was statically scanned for cross-schema relations and compared
with the live production catalog. The following current owner interfaces exist:

- BP03: `sw_people.person`, `sw_people.population_state`.
- BP05: `sw_police.rank_definition`, `position_definition`,
  `authorised_post`, `sw_runtime.state`.
- BP06: `sw_police.personnel`, `personnel_service_engagement`,
  `personnel_service_event`, `service_number_history`.
- Core: `sw_core.event_type`, `simulation_event`.

The following objects used by the historical BP07 proposal set are absent:

| Missing dependency | Historical BP07 consumers | Correct owner |
|---|---|---|
| `sw_police.career_episode`, career event/rank/post tables | career foundation, promotion, transfer, retirement | BP07 |
| `sw_player.identity_binding`, `sw_player.profile` | player career reader, player promotion decline, NPC/player separation | player identity owner |
| `sw_auth.principal/session/audit/matching_permission_grants` | rank authority FK, promotion decision, confidential panel reader | BP42/auth owner |
| `sw_governance.authority_grant/governance_decision` | service-credit authority and Board proceeding | BP30 |
| `sw_police.unit_membership/unit_profile/unit_status_event/resource_*` | post transfer/vacating, unit readiness and closure handover | BP08 |
| `sw_police.personnel_service_current`, `personnel_service_event_current` | readiness, probation and terminal-service closure | BP06 |
| `sw_professional_standards.bp31_downstream_finding_reference` | promotion eligibility evidence | BP31 |
| `sw_runtime.active_temporal_configuration` | exact-boundary retirement | BP37 |
| BP05 chief-term/renewal/succession records | chief succession handover and command lifecycle | BP05 |

This is not merely a missing BP07 table problem. The historical SQL contains
hard dependencies on owners whose interfaces are not installed in production.
In particular, the existing BP05 rank/post definitions are present, but the
historical BP07 writer also assumes `sw_auth`, BP08 unit records, BP30
authority decisions, BP31 findings and BP37 temporal configuration.

## Correct sequencing decision

Do not replay or bulk-copy the historical proposals into a production migration.
The next implementation must be split by owner:

1. BP07 career episode, immutable event, rank and post history foundation,
   compatible with the installed BP05/BP06 contracts.
2. BP06 service-current projections needed by career/probation/closure writers.
3. BP30 authority records before any promotion-board or service-credit decision
   writer can be enabled.
4. BP08 unit interfaces before post transfer/vacating workflows claim unit
   membership continuity.
5. BP31 evidence references and BP37 temporal configuration before eligibility
   and exact-boundary retirement are enabled.
6. BP42 auth/session/permission infrastructure before confidential panel and
   player-facing career readers are enabled.
7. BP05 chief-term lifecycle before command succession can be verified.

A BP07 release may not be marked production-complete while any requested
workflow is disabled or backed by a placeholder authority check.