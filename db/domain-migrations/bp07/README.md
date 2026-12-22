# BP07 Police Career Progression and Workforce Management

## Release 1 — career foundation (production installed)

The first BP07 release is compatible with the installed BP05/BP06 contracts. It creates:

- one career episode per BP06 personnel dossier;
- append-only career event history;
- append-only rank assignment history, constrained to BP05 rank definitions;
- append-only post appointment history, constrained to BP05 authorised posts;
- deterministic, idempotent opening-career materialisation.

Opening materialisation requires exactly 500 BP06 personnel and 500 active primary engagements. It creates 500 episodes and 500 opening events. The career track is derived only from BP06 category: sworn officer, reserve, or civilian. The BP07 opening-career materialiser itself assigns no rank or post. A separate BP06-owned, policy-pinned writer subsequently recorded the initial substantive Constable baseline for 398 sworn officers and 20 reserves; civilians remain unranked and all posts remain vacant. No promotion, transfer, retirement, or succession decision is invented.

## Release 2 — read models

Migration 0002 adds two read-only runtime views:

- sw_police.v_career_profile: one row per career episode with BP06 dossier/service fields and optional current rank/post assignment.
- sw_police.v_career_timeline: append-only career events joined to the owning personnel dossier.

Both views are owned by sw_police_career_owner, have SELECT granted to the game command and read-only roles, and expose no write privileges.

## Workflow enablement boundary

Promotion and acting-rank decisions require BP30 authority and BP42's installed identity/session/permission schema. BP42 has no verified production principal, session or permission-grant records yet, so restricted decisions remain fail-closed. Unit transfer and post-vacating require BP08 unit interfaces. Retirement checks now have BP06's installed current-service projection and BP37's installed tick-to-date reader. They remain disabled until a BP30-approved active BP37 calendar configuration and verified BP42 player session/permission grant are available. Command succession requires the installed BP05 chief-term lifecycle, plus a valid BP07 Chief post appointment, active BP37 calendar, running player-present runtime and verified BP42 session/permission. Professional-standards eligibility requires BP31. The BP37 schema and date reader are installed, but no production calendar has been registered or activated. BP30 authority tables remain empty; BP06 current-service projection and controlled service-transition writer are installed. BP42 schema and permission reader are installed, but verified production principal/session provisioning is absent. BP08 unit, BP31 professional-standards findings and BP32 qualification interfaces remain absent. BP05 Chief-term tables and lifecycle writers are installed; no term rows exist because the authorised Chief post remains vacant and no appointment has been fabricated. None is replaced with placeholder grants or text-only authority.

The foundation and read models are not the full requested BP07 operational completion. Do not describe live promotion, transfer, retirement, or succession as enabled until their owning interfaces are integrated, validated, and tested against production records.

## Production baseline verified 2026-12-22

Read-only Neon production audit:

- Installed owner ledgers: BP05 12/12, BP06 12/12, BP07 9/9, BP30 3/3, BP35 3/3, BP37 7/7, BP42 7/7; BP07 operations 1/1; global ledger 12/12.
- Personnel and primary service engagements: 500 each.
- Career episodes: 500; opening career events: 500; total timeline events: 918.
- Initial substantive Constable rank assignments: 418 (398 sworn officers + 20 reserves).
- Career post appointments: 0; BP06 current-service projection rows: 500; BP06 service events: 500.
- Database size after release: 132,268,032 bytes (126.14 MiB), a measured increase of 49,152 bytes (48 KiB) from the reviewed 132,218,880-byte baseline.
- Runtime remains unopened: state 0, player absent, bootstrap open, world tick 0.

BP30 authority grants/decisions/events are all empty. BP37 calendar configuration/activation is empty. BP42 schema and permission reader are installed, but policy versions, principals, sessions, principal roles, permission grants and audit records are all empty. The BP06 controlled service-transition writer is installed. BP30 and BP42 decision/permission readers are available to the command role only.

### Source-lineage reconciliation

The production BP07 ledger now contains nine contiguous entries, each source/checksum-verified by the guarded production runner:

1. `0001_bp07_career_foundation.sql`
2. `0002_bp07_career_read_models.sql`
3. `0003_bp07_runtime_compatibility.sql`
4. `0004_bp07_bp06_rank_writer_grants.sql`
5. `0005_bp07_bp05_chief_appointment_reader_grant.sql`
6. `0006_bp07_controlled_npc_post_appointment.sql`
7. `0007_bp07_bp33_career_reader_grant.sql`
8. `0008_bp07_bp08_career_rank_reader_grant.sql`
9. `0009_bp07_bp08_career_post_trigger_grant.sql`

The guarded production workflow runs the owner migration runners in dependency order and verifies every migration name and SHA-256 checksum against its installed ledger. The postflight verifier checks owner boundaries, function ownership, grants, unchanged career counts and the unopened runtime. The separate pinned-ledger verifier is an additional drift check, not a replacement for source checksum verification.

### Remaining operational gates

- BP42 verified external player identity/session provisioning and policy grants.
- BP30 trusted authority grant/decision creation.
- BP37 approved and activated calendar configuration for date-based retirement rules.
- BP08 unit membership/roster interfaces for unit transfer.
- BP31 professional-standards eligibility findings and BP32 qualification/award interfaces for promotion eligibility.
- BP05 chief-term schema and lifecycle writer are installed. A real Chief appointment still requires an authorised BP07 post appointment, active BP37 calendar, running runtime and verified BP42 player/session permission; Chief selection-cycle and acting-command interfaces remain outstanding.
- BP42-to-player identity binding (the `sw_player` owner interface is not installed).

No principal, session, permission, governance decision, calendar, qualification, chief term, promotion, transfer, retirement or succession event is to be fabricated to make these gates appear complete.

## Ownership and execution

- Schema: existing sw_police, owned by sw_police_owner.
- BP07 objects: sw_police_career_owner.
- BP07 ledger: sw_police.bp07_schema_migration.
- BP07 migrations are independent of BP05/BP06 ledgers and do not replay historical global migrations.
- Read-only verification is the default. Production application requires exact target, a source-reconciled migration chain, checksum verification, owner-role membership, explicit approval reference and a hard storage-growth ceiling.


BP07 migration 0005 grants BP05 only SELECT/REFERENCES on career episodes and post appointments. It does not grant BP05 appointment writes.


## Production integration update — 2026-12-22

The BP05 Chief-term lifecycle interface is now installed and source-reconciled in production. The BP07-owned migration 0005 grants BP05 only SELECT/REFERENCES on career episodes and post appointments; BP05 receives no appointment write privilege. The global BP35 event interface is installed with both source-event foreign keys, and the BP05 fingerprint checkpoint accepts only the valid pre-BP35 or complete post-BP35 state.

Verified production state: 500 personnel, 500 career episodes, 918 career events, 418 rank assignments (398 sworn and 20 reserve), zero career post appointments, zero Chief-term records, zero Chief-term events, one vacant authorised Chief post, one canonical Chief-term event type, BP05 12 migrations, BP06 12, BP07 9, BP07 operations 1, BP30 3, BP35 3, BP37 7, BP42 7, and global ledger version 12. No Chief appointment, Chief term, player session, governance decision or calendar activation was created.

This is a completed schema/interface integration, not completed command succession. The term writer correctly refuses to create a term without a real BP07 Chief appointment and an active BP37 calendar. BP42 production principal/session/permission records and BP30 authority records remain unprovisioned. Selection-cycle, acting-command and succession handover remain separate work.


## 0006/0007 controlled NPC post appointments and HR reader

BP07 `0006` owns the controlled NPC appointment writer and effective post-occupancy reader. It uses the actual BP07 career schema, BP06 temporal service reader, BP42 player-binding reader, BP35 event log and BP37 runtime lock contract. It never writes BP05 post-definition rows; occupancy is derived from BP07 appointment history.

BP07 `0007` grants BP33 HR read-only access to career episodes and post appointments. HR receives no career mutation privileges.


## 0008 BP08 career-rank reader grant

Migration 0008 grants BP08's sw_police_owner SELECT only on the BP07-owned career_rank_assignment history. BP08 may evaluate current rank against a post's rank band, but cannot create, alter or delete rank assignments. BP07 remains the sole owner of rank progression history.


## 0009 — BP08 career-post trigger boundary

BP07 grants the BP08 police owner the PostgreSQL TRIGGER privilege on the BP07-owned `career_post_appointment` table. This permits BP08 to attach its unit-membership and civilian-classification guard triggers without transferring ownership of career history or granting INSERT/UPDATE/DELETE rights. BP07 remains the owner of appointment records.


## Production Neon release — 2026-12-22 (supersedes the earlier 5/5 baseline)

**BP07 production schema/interface release: SUCCESS — 9/9 migrations installed.** GitHub Actions [run 51152618208](https://github.com/Joshuaogri/saltwater/actions/runs/51152618208), commit `b15c7bf78f8a80db06d6e1a2f688fa7b009a4802`, completed the guarded owner-ordered release and final verification.

The integrated disposable acceptance run [51153546059](https://github.com/Joshuaogri/saltwater/actions/runs/51153546059) also passed after exercising BP07 NPC appointment/Chief-term behavior, the 500-person BP33 employment baseline, BP06 service transitions, BP07 retirement, BP42 session binding and BP30 decision scope. The disposable player identity is a civilian person outside the police personnel cohort.

Installed owner ledgers now read BP05 12/12, BP06 12/12, BP07 9/9, BP07 operations 1/1, BP30 3/3, BP35 3/3, BP37 7/7 and BP42 7/7; the global ledger remains 12/12. BP06 supplies the temporal personnel-service reader; BP42 supplies the player-binding predicate; BP35 supplies the career event type/writer boundary; BP37 supplies the runtime lock grants. BP07 owns its NPC appointment writer and occupancy reader, grants BP33 HR read-only career access, grants BP08 read-only rank history, and grants BP08 trigger-only access to the post-appointment table.

Direct Neon read-back confirmed 500 personnel, 500 service engagements, 500 career episodes, 918 career events and 418 rank assignments. Career post appointments, Chief terms, Chief-term events, auth principals and auth sessions remain **zero**. Runtime remains unopened (state 0, player absent, bootstrap open, world tick 0). No player identity is linked to an existing police personnel record; the player has not joined. No Chief, promotion, transfer, retirement or succession record was fabricated.

The production database grew by 49,152 bytes (48 KiB), from 132,218,880 to 132,268,032 bytes. All four new BP07 migrations and the upstream provider migrations passed source-checksum, ownership, grant and data-preservation verification.

A later documentation-only push briefly triggered the old broad production path filter; [run 51153580807](https://github.com/Joshuaogri/saltwater/actions/runs/51153580807) correctly stopped at its exact-baseline preflight because the 9/9 release was already installed and made no writes. Production triggers are now restricted to migration SQL and runner changes, not README updates.

**Scope boundary:** BP07's production schema/interface release is complete, but this does not claim that every gameplay workflow is enabled. Promotion/acting-rank, transfer, retirement and succession remain fail-closed until their actual BP30 authority decisions, BP37 active calendar, BP08 unit interfaces, BP31 findings, BP32 qualifications and verified player-session requirements are satisfied. The absence of those records is intentional.


## Rank progression and promotion implementation boundary — 2026-12-22

The immutable rank-transition, confidential promotion-panel, manual promotion
decision, promotion-review and enforced Board-governance designs remain under
`source-proposals/` (0090, 0237, 0238, 0270 and 0272). They are not part of
the installed 0001–0009 BP07 owner stream. The current production contracts
also differ from several legacy proposal assumptions (including old personnel
service-state and player-binding fields). Do not replay these files verbatim.
BP07 promotion remains fail-closed until those contracts are reconciled against
BP06, BP30, BP35, BP37 and BP42 and accepted through disposable PostgreSQL.

## Chief of Police candidate eligibility — authoritative BP05 policy

BP05 owns the canonical Chief position and its substantive-rank eligibility band. The approved band is **rank orders 6–8 only**:

- Rank 6 — Chief Superintendent: eligible for Chief of Police selection.
- Rank 7 — Assistant Chief: eligible for Chief of Police selection.
- Rank 8 — Deputy Chief: eligible for Chief of Police selection.
- Rank 9 — Chief of Police: the incumbent office/rank; excluded from ordinary candidate selection and reappointment.

Rank 5 and below are ineligible. Rank 9 is not a candidate pool tier. BP07 selection-cycle, eligibility-snapshot and appointment pathways must consume the BP05 canonical position band and must not duplicate or widen it. A candidate must also satisfy all other independently verified qualifications, service, conduct, governance and appointment requirements; rank eligibility alone does not confer entitlement or appointment.

The canonical enforcement is BP05 migration `0017_bp05_chief_eligibility_rank_band.sql`, which sets `SWPS-POS-CHIEF.minimum_rank_order=6` and `maximum_rank_order=8`. The targeted acceptance is `tests/pkg001/bp05_chief_position_rank_policy_acceptance.sql`. No personnel are promoted, appointed or reappointed by this policy record. Chief term limits remain governed by BP05: one five-year initial term and at most one five-year renewal, subject to compulsory retirement after 35 years of police service.
