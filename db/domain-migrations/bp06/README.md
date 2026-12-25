# BP06 police-personnel core migration stream

This is an independent BP06-owned migration stream. It does not replay the
historical global migration sequence or modify BP01–BP05 migration ledgers.

## 0001 scope

Installs six durable BP06 record families in the existing `sw_police` schema:

- personnel dossier linked to the canonical BP03 `sw_people.person` identity;
- service engagements with effective-tick intervals and one-active-primary guard;
- append-only service events;
- append-only service-number history (former numbers remain reserved);
- controlled service-number replacement using the installed production table contract, with command-only execution and idempotent replay;
- effective-dated personnel supervision links;
- metadata-only personnel-file reference index (the source document remains with
  its owning division).

No schema is created. No person is inserted or changed. No BP03 population
qualification, counter, residence or identity data is written. No BP05 post,
rank, position or hierarchy row is changed. All personnel and engagement tables
start empty.

## 0004 production-schema adaptation

`0004_bp06_production_service_number_replacement.sql` adapts PERS-006 to the live
production schema. It records the change in the existing immutable
`personnel_service_event` and `service_number_history` tables, uses the existing
service-number projection trigger, and uses the history source reference as its
idempotency anchor. It deliberately does not add a `sw_core.event_type` or assume
that `personnel_service_event` has an `event_id` (neither exists in the installed
production contract). The writer is executable by `sw_game_command` only.

The migration is forward-only; it does not rewrite the three checksummed
production migrations already recorded in Neon. The opening-cohort provisioner
continues to accept any contiguous installed baseline from migrations 0001–0007 because cohort creation depends only on migrations 0001–0003; migrations 0004–0007 are additive capabilities.

## 0009 personnel qualification-reference history

`0009_bp06_personnel_qualification_reference.sql` adds the BP06-owned,
append-only personnel qualification-reference record and controlled writer.
The writer creates the corresponding `PERSONNEL_QUALIFICATION_REFERENCE_RECORDED`
core event, requires a running/player-present/post-bootstrap runtime, retains
the BP32 award source and BP30/BP32 authority reference, and supports
idempotent replay. Game command receives function EXECUTE only; game roles
cannot directly read or write the underlying qualification-reference table.

BP06 owns the personnel-history reference. BP32 remains the owner of
qualification definitions, assessment outcomes, award authority and verified
award decisions. The BP06 migration does not seed a qualification catalogue,
award, or verified qualification.

## Deliberately deferred

Authentication principal FKs, BP03 population-qualification synchronization,
BP05 command delegation, BP07 career, BP08 unit deployment, BP31 conduct
outcomes, BP32 qualification definitions/awards, BP33 recruitment/HR/leave, BP35 event integration,
BP37 clock semantics and BP42 permission enforcement are not stubbed. Their
historical proposal SQL is retained as source evidence and will be integrated
only against authoritative owner contracts.

## Ownership and execution

The physical schema remains owned by `sw_police_owner`. BP06 objects are
created under the dedicated `sw_police_personnel_owner` role, with only the
schema and BP03 foreign-key privileges required by this migration. The local runner is read-only by default. Disposable PostgreSQL validation is
supported, and production application is exposed only through the manual BP06
guarded production Neon restore workflow. That workflow defaults to read-only
preflight; applying requires its explicit boolean confirmation, an exact
database-size baseline, an approval reference and a hard growth ceiling. The
runner independently enforces the exact neondb target and growth limit. The
migration batch and BP06 ledger rows commit atomically.

The migration is intentionally structural: no 500-person cohort, no new BP03
people, no service appointments, no vacancy filling, and no player/NPC career
creation.


## Production boundary

The production workflow installed the BP06 structural record families and the BP06-local checksum ledger; additive migrations 0005–0008 add the guarded opening-rank writer, bootstrap guard, current-service projection and controlled service-state transition. Migration 0009 adds the qualification-reference writer and is proposed, not yet production-applied. It does not import the 500-person
cohort, create BP03 identities, alter the 9,000-resident population, fill BP05
posts, or create BP07/BP08 career and deployment records. Those are separate
owner-domain integrations and approvals.


## Additive production service-number migration

The guarded workflow `.github/workflows/bp06-production-restore.yml` now targets the existing production baseline rather than the retired empty-core restore. Its read-only preflight requires the verified 9,500-person world and existing 500-person BP06 cohort, confirms BP06 ledger versions 1–3, and checks the exact database-size baseline. Its apply switch defaults to false and the migration runner applies only unapplied migration 0004. The operation adds no people, personnel, appointments or cohort rows. The postflight verifies the command-only writer, BP06 ownership, narrow runtime lock privilege and unchanged 500-person cohort.


## 0005 opening substantive Constable writer

`0005_bp06_initial_constable_rank_writer.sql` adds the BP06-owned, command-only
writer for the user-approved opening substantive Constable baseline. It is
restricted to the exact opening policy reference and tick zero, requires a
running player-present simulation, and accepts the 418-person sworn-service
cohort as 398 regular sworn officers plus 20 reserve officers. The 82 civilian
employees are rejected. The writer creates no posts, unit memberships,
qualifications or promotions. It records rank assignments and BP07 career
events idempotently; later promotions remain subject to BP30 governance and
BP42 decision-scoped permissions.

The migration is installed in Neon production. BP06 ledger is now 6/6 after the bootstrap-guard correction in migration 0006; BP07 ledger is 4/4. The function owner is `sw_police_personnel_owner`; execution is
granted only to `sw_game_command`, not PUBLIC or `sw_game_readonly`.
Migration 0006 corrects the one-time writer to require the unopened, player-absent tick-zero bootstrap (`state=0, player_present=false, bootstrap_open=true, world_tick=0`). The approved opening policy has now been applied idempotently to all 418 sworn-service personnel: 398 sworn officers and 20 reserves. The 82 civilian employees remain unranked; no posts, unit memberships or qualifications were created.

BP06 ledger 7/7, BP07 ledger 4/4, BP30 ledger 2/2 and BP37 ledger 2/2 are installed. The 418 rank assignments and 418 corresponding rank-change career events are present; the career timeline contains 918 rows (500 opening episodes plus 418 rank events). The BP06 writer remains owned by `sw_police_personnel_owner`, executable by `sw_game_command` only, and unable to update append-only career events. The runtime remains stopped at tick zero.


## 0006 opening bootstrap guard and production rank materialisation

Migration `0006_bp06_opening_constable_bootstrap_guard.sql` supersedes the
initial migration-0005 runtime-state condition without rewriting applied
migration history. It permits the initial rank baseline only while the world
is unopened, player-absent and at tick zero. It was applied and recorded as
BP06 migration 6.

Production postflight confirms:

- 500 personnel and 500 active primary engagements.
- 500 active NPC career episodes and 500 opening career events.
- 398 sworn officers + 20 reserves + 82 civilian employees.
- 418 substantive Constable rank assignments and 418 corresponding career events.
- 0 civilian rank assignments and 0 post appointments.
- 500 career profile rows and 918 career timeline rows.
- Runtime state remains `0:false:true:0`.

The 418-row materialisation increased database size by 573,440 bytes
(0.546875 MiB) from the BP30 2/2 post-migration baseline. It was an idempotent
function-driven career-history write, not a bulk personnel re-import.


## 0007 current personnel service projection

Migration `0007_bp06_personnel_service_current_view.sql` adds the BP06-owned
read-only `sw_police.personnel_service_current` view. It joins the current
primary BP06 service engagement to the BP03 population-state projection and
the BP37 runtime tick, returning only service engagements effective at the
current world tick. It does not create or alter personnel, engagements,
service events, population qualifications or career facts.

- Migration source: 1,411 bytes.
- SHA-256: `fd2afdfd91df4c711de5a57ece6de75901895e2f5616e84e38587c4b22447d9f`.
- Production ledger: BP06 8/8.
- The view returns 500 distinct personnel rows at tick zero: 398 sworn, 20
  reserve and 82 civilian; all 500 are in active primary service.
- View owner: `sw_police_personnel_owner`.
- SELECT is granted to game command, read-only and BP07 career owner; no
  write privileges are granted.
- Database growth: 16,384 bytes.
- Runtime remains `0:false:true:0`.

This projection supplies the current-service read contract for BP07. It does
not itself retire, separate, rehire or otherwise change a service engagement;
those lifecycle writers remain BP06-owned and are still required.


## 0008 controlled service-state transition writer

Migration `0008_bp06_controlled_service_transition_writer.sql` provides the
BP06-owned low-level service lifecycle transition used by BP07 orchestration.
It serializes transitions at the committed world tick, enforces an explicit
state-transition matrix, uses unique source-reference idempotency, appends
immutable service events, and closes terminal engagements at their effective
tick. It is executable only by `sw_police_career_owner`; game-command and
read-only roles cannot call the writer directly. A unique open-primary
engagement index prevents overlapping primary service appointments.

This is a service-history primitive, not a complete retirement or transfer
workflow. BP07 must still validate temporal eligibility and governance before
calling it; BP08 must close unit memberships and BP05 must reconcile post
occupancy through their own owner functions.


## 0008 controlled service-state transition writer — production

- Migration source: `0008_bp06_controlled_service_transition_writer.sql`.
- Source bytes: 5,219.
- SHA-256: `f08287b2984ade8c3ea5f6a800923fbaa4e518bcfc0f02c6495ea13581f7dbdb`.
- BP06 ledger: 8/8.
- Production database size before: 131,842,048 bytes.
- Production database size after: 131,883,008 bytes.
- Growth: 40,960 bytes (0.0390625 MiB).
- The function `sw_police.transition_personnel_service_engagement(uuid,text,text,text,text,text)` is owned by `sw_police_personnel_owner` and executable only by `sw_police_career_owner`.
- A unique open-primary engagement index and a no-TRUNCATE guard protect service history.
- The 500 opening service events, 500 active engagements and 500 current-service rows remain unchanged.
- Runtime remains `0:false:true:0`.

BP07 must validate BP30 governance and BP42 session permission before invoking this low-level BP06 writer. The writer is not a standalone retirement policy and does not determine retirement age or eligibility.


BP06 migration 0010 grants BP05 only SELECT/REFERENCES on the BP06-owned personnel identity table, enabling Chief-term identity checks and FKs without write access.


## 0012 temporal service reader and 0013 BP32 gate

- `0012` exposes `personnel_service_at_tick(uuid,bigint)` as an owner-controlled, fail-closed reader for BP07 and BP33. It returns a row only when exactly one primary service engagement is effective at the requested tick. BP33/BP07 receive read-only personnel access and execute-only reader access.
- `0013` attaches the BP32 verified-award validator to the BP06-owned qualification-reference table. The BP32 workflow installs this BP06-owned trigger only after BP32's validator exists.


## BP32 disposable integration boundary

The BP32 disposable workflow creates a deliberately minimal upstream owner-contract fixture. It executes BP06 migration `0013` against that isolated fixture to prove that the BP32 validator and owner grant permit the BP06-owned trigger to install and that the BP32 acceptance tests exercise the resulting gate. This is an integration test only: the fixture does not construct the authoritative BP06 migration ledger and the direct `psql` execution must never be treated as a BP06 migration application or production-ledger entry. The authoritative BP06 migration stream remains `scripts/migrate_bp06.py`, which verifies the ordered checksum ledger and refuses to skip missing migrations. Production BP06 `0013` remains blocked until BP32's validator and owner grant are installed, after which BP06 must be advanced through its guarded owner migration workflow.

## 0014 BP08 temporal service-reader grant

Migration 0014 grants the BP08 owner (sw_police_owner) SELECT on the BP06-owned personnel_service_current projection and EXECUTE on personnel_service_at_tick(uuid,bigint). It does not grant direct SELECT or DML on personnel_service_engagement, preserving BP06 ownership of primary-service history. BP08 uses these interfaces for unit readiness, substantive NPC post-holder resolution and roster eligibility. Production application remains separately gated; no personnel or service rows are changed.


## 0015 BP08 qualification-reference reader grant

Migration 0015 grants BP08 owner (sw_police_owner) SELECT only on the BP06-owned personnel_qualification_reference history. It grants no INSERT, UPDATE or DELETE. This permits BP08's roster eligibility reader to verify the current qualification evidence for a post without transferring ownership of personnel qualification history from BP06 or award authority from BP32. Production application remains separately gated; no qualification rows are created or changed.


## Production reconciliation — 2026-12-22

The current Neon owner ledger contains migrations **0001–0012 (12/15)**. The
three later numbered files are present on `main`, but are not recorded as
applied in the BP06 ledger:

- `0013` attaches the BP32 verified-award validator to the BP06-owned
  qualification-reference table. It is correctly blocked until the BP32
  validator and its BP32-to-BP06 owner grant exist. The current production
  read-only check found no `sw_training.require_authorised_bp32_award_for_bp06()`
  function, so this migration must not be bypassed.
- `0014` grants BP08 read-only access to the current-service projection and
  effective-tick service reader.
- `0015` grants BP08 read-only access to qualification-reference history.

Neon currently shows the corresponding BP08 SELECT/EXECUTE privileges, but
the BP06 ledger does not contain 0014 or 0015. The privilege state therefore
must not be reported as a BP06-owned migration release until the exact
migration checksums and ordered owner-ledger entries are reconciled. The
migration runner correctly refuses to skip 0013 and apply later versions.

The disposable BP06 workflow deliberately stops at version 0012 while the
BP32 validator prerequisite is absent. No production write was made during
this reconciliation.


## 0018 BP06 controlled rank-writer assignment lock grant

Migration 0018 grants UPDATE on the BP06-owned career_rank_assignment table to the BP06 SECURITY DEFINER function owner (sw_police_personnel_owner). The controlled NPC rank-progression writer uses SELECT ... FOR UPDATE and reconciles the tick-zero Constable assignment into its approved opening rank. UPDATE is required for that row lock and reconciliation. The grant is not made to sw_game_command, which retains no direct UPDATE privilege on career rank assignments. This is a narrowly scoped owner-to-owner grant; no personnel or rank rows are modified by the migration.


## 0019 forward repair — rank-assignment row-lock ACL

Migration `0019_bp06_reassert_rank_assignment_lock_grant.sql` reasserts the
narrow UPDATE grant required by the BP06 SECURITY DEFINER rank-progression
writer to lock and reconcile the current row in the BP07-owned
`sw_police.career_rank_assignment` table. It verifies that the grant is held
by `sw_police_personnel_owner` and is not granted directly to either game
command or read-only roles.

The migration runner executes both migrations 0018 and 0019 as
`sw_police_career_owner`, the owner of the career-rank table, then returns to
the BP06 owner for the BP06 migration ledger. Migration 0019 is additive and
does not alter rank assignments, career events, personnel, posts, or rosters.
Production application remains a separate explicitly approved operation.
