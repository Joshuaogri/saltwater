# BP08 executable owner migration chain

The historical SQL proposals remain preserved under source-proposals. The executable chain is the reviewed current-contract integration surface for unit profiles, unit membership, command authority, roster planning, qualification and full-shift eligibility, controlled NPC assignment, release/cancellation, and auditable reassignment.

## Ordered migrations

1. 0001 — unit deployment schema, effective membership, temporal post ownership, substantive command-role and post-staffing readers.
2. 0002 — roster plans, civilian classification and qualification policy, already-appointed NPC roster candidates, BP33 employment/leave/attendance/work-rest readiness and consolidated eligibility.
3. 0003 — controlled NPC slot assignment, release/cancellation history, and submit/authorise/publish roster-plan lifecycle.
4. 0004 — capability-qualification requirement ledger and immutable readiness guard; extends unit readiness with qualification coverage and adds the BP42 permission-checked, session-scoped roster reader.
5. 0005 — controlled non-incident deployment proposal and lifecycle writers. It enforces substantive unit command authority, active NPC crew membership, minimum crew, BP06 verified qualification evidence, unit readiness, idempotency and append-only deployment events. Beat, call-response, incident, case-support and emergency-redeployment orders remain blocked pending their separate owner interfaces.
6. 0006 — idempotent tick-zero opening roster-plan initialiser. It derives an eight-hour shift and coverage slots only from staffed substantive NPC posts, active BP06 service, and BP33 employment/work-rest facts. It creates no personnel, appointments, qualifications or HR records.
7. 0007 — immutable one-row-per-person opening police allocation ledger for the 500-person cohort. It records the unit-post, reserve and progression-pool disposition without creating or changing personnel, posts, appointments or qualifications.

The chain adapts legacy proposal references to the current BP06 dossier/service model and BP42 boolean player-binding reader. It does not use the obsolete `sw_player.identity_binding` table or `personnel.service_status` field. BP06 and BP33 remain owners of their source facts.

## Required provider interfaces

- BP02 0004–0005: spatial location resolver and canonical location-record resolver; BP08 consumes `sw_geo.resolve_bp02_location_record(text)`.
- BP03 0003: read-only person-reference interface for HR.
- BP04 0038–0039: read-only organisation/employer interface and canonical police employer.
- BP05 0014: HR read-only Chief-term interface and police-schema usage.
- BP05: authorised-post ownership/occupancy and reporting relationships.
- BP06 0014/0015 source files define the intended read-only current-service, temporal-reader and qualification-history interfaces. BP06's authoritative production ledger is now 15/15, including the temporal-service and qualification-reference provider migrations.
- BP07: career episodes, substantive post appointments, occupancy and rank history.
- BP33 0005: read-only employment, leave, attendance and work/rest interfaces for BP08.
- BP42 0006: execute-only player-binding predicate for BP08; no principal/session table access.
- BP35/BP37: simulation event ledger and runtime tick/lock interfaces; BP37 0008 grants BP08 the read-only temporal-configuration reader.
- BP42: execute-only permission-match reader for the protected roster reader; no principal/session table access.

## Production Neon status — 2026-12-24

**Production BP08 ledger remains 4/4.** BP08 migrations 0005–0007 are on `main` and have passed the full-scale disposable acceptance, but have **not** been applied to production Neon. The clean full-scale run is [run 51612012003](https://github.com/Joshuaogri/saltwater/actions/runs/51612012003), commit `1a836dd2257951241502201f67357709c1115cbc`; every job step passed. It built the 500-person opening cohort, applied 370 controlled post appointments and primary unit memberships, reconciled the 110-person progression pool and 20 reserves, verified all 288 sworn opening qualification awards, and passed the BP08 command/staffing/qualification/leave/work-rest readers, deployment-writer safe-rejection checks, opening roster/coverage initialiser and BP33 HR read-only integration. All of that ran in disposable PostgreSQL only.

Current production owner ledgers: BP05 18/18, BP06 15/15, BP07 9/9, BP08 4/4, BP30 4/4, BP32 8/8, BP33 8/8, BP35 3/3, BP37 8/8 and BP42 7/7.

Production read-back after BP05 0018:

- Exact target: project \`misty-breeze-20463094\`, branch \`br-still-cloud-bdvaw8u4\`, database \`neondb\`.
- Database size: 134,897,664 bytes (128.65 MiB); 500 police personnel.
- 31 BP08 unit profiles are installed.
- Rank assignments: 418, all opening Constable assignments.
- Career post appointments, Chief terms, unit memberships, deployments, roster plans, shift instances, coverage slots and roster assignments: all zero.
- BP33 HR employment and work/rest policy versions: zero.
- No production operational staffing records were created by the BP05 0018 migration or the new BP08 disposable migrations.

The full-scale disposable acceptance now proves the 500-person opening staffing allocation and HR/roster integration against a fresh PostgreSQL database. It does **not** constitute a production materialisation. BP08 still requires production installation of migrations 0005–0007, followed by separately authorised production population of command appointments, rank progression, Chief appointment/term, unit deployments, rosters and HR records. The test validates the deployment writer and its rejection paths; it does not populate the 31-unit deployment plan or appoint the Chief. BP08 is not complete.

## Migration runner and validation

`scripts/migrate_bp08.py` is read-only by default. Production apply requires explicit `--apply`, `--allow-production`, the expected database name, an approval reference and a database-growth ceiling. CI validates the owner chain in disposable PostgreSQL and exercises NPC assignment/release/reassignment while rejecting player-bound identities. No production cohort materialisation is performed by this migration chain.




## BP10 patrol integration prerequisite (0016)

The current production branch has BP08 migrations 0015/0015 installed. BP10's NPC patrol input adapter requires the read-only `sw_police.roster_assignment_attendance_at_tick(bigint)` projection, which reconciles BP08 duty-roster assignments with BP33 verified attendance. Migration `0016_bp08_assignment_attendance_reconciliation.sql` promotes the previously validated source-proposal 0142 into the executable BP08 owner chain. It creates no roster, attendance or personnel records. Apply it before BP10.


## 0017 BP11 incident-dispatch deployment boundary

Migration 0017 installs BP11's incident deployment writer and deployment-to-vehicle reservation ledger under BP08 ownership. It consumes BP09's canonical vehicle readiness projection and BP35's event catalogue; it does not create an incident master or seed deployments, vehicles, crews, or route records. The dispatch selector receives a narrow NPC crew-candidate function and read-only access to the operational rows it must inspect. Direct game-role DML remains denied. BP12 remains authoritative for incident facts and receives the separate narrow reader grant in BP12 migration 0004.


## 0018 Opening roster plan replay correction

Migration 0018 aligns opening-plan replay validation with the actual draft-to-published lifecycle. The command appointment remains the authority input used for the unit-scoped command check; the plan stores its stable workflow approval reference. Replay now permits lifecycle actor fields to remain unset on a draft, while rejecting any later non-null submit/authorise/publish actor that differs from the original NPC command actor. This makes the initial create/replay operation idempotent without weakening the command, NPC, or approved BP33 work/rest checks.


## 0019 Protected authorised-post ownership reader

Migration 0019 makes the canonical post-component ownership resolver a narrow SECURITY DEFINER reader owned by `sw_police_owner`. Game command and read-only roles can execute the scalar resolver without direct access to the underlying append-only component-transfer ledger. This supports unit-readiness and opening-deployment flows without widening table privileges.
