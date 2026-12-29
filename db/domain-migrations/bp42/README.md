# BP42 actor, session and permission foundation


## Current production ledger — 2026-12-29

Neon production is at BP42 migration **19/19**. Migrations 0001–0019 are installed and checksum-verified. The latest owner migration is 0019 (BP41 mailbox player grants).

BP27 migration 0018 contributes 31 scoped legal workflow/linked-reference grants, 8 BP38 canonical-record permissions and 1 player gameplay command grant. It grants no hidden-truth access and creates no production legal records.

### 0013 BP23 evidence permissions

Migration 0013 adds 60 rows in total:

- 51 BP23-scoped action, linked-record and field-level grants.
- 8 BP38 canonical-record create/correct/find/list/read/source/reference/field grants for the evidence.exhibit.record owner domain.
- 1 player gameplay grant for the evidence command.

The BP23 guarded production workflow applied migration 0013 and independently verified 158 active player allow grants and 17 gameplay grants in Neon production. The disposable BP21–BP24 canonical-record integration workflow now applies migration 0014 as part of its BP42 owner-migration chain.


### 0014 BP24 forensic examination permissions

Migration 0014 adds 59 rows in total:

- 49 BP24-scoped action, linked-record and field-level grants for requests, examiner/method work, sample continuity, findings, QA, reports, corrections and source-limited reads.
- 8 BP38 canonical-record create/correct/find/list/read/source/reference/field grants for the restricted forensics.examination.record owner domain.
- 1 player gameplay grant for the forensics command.
- 1 separate field-limited forensic output grant for the forensic_review purpose.

Historical expected post-install inventory at the time migration 0014 was introduced: 217 active player allow grants and 18 gameplay grants. This is not the current production inventory; see the live production boundary below.

### 0018 BP27 legal-process permissions

Migration 0018 adds 40 BP27 player permission grants:

- 31 scoped BP27 action and linked-record grants for referral creation/list/read, submission, NPC legal decision, disclosure, court filing, and the associated case/person/source/offence/court references.
- 8 BP38 canonical-record create/correct/find/list/read/source/reference/field permissions for the restricted `legal.legal.referral` record type.
- 1 player gameplay grant for the legal-process command.

Production guarded workflow [52323798896](https://github.com/Joshuaogri/saltwater/actions/runs/52323798896) applied migration 0018 and verified BP42 ledger version 18, all 31 scoped BP27 grants, all 8 canonical-record permissions, the gameplay grant, and zero hidden-truth grants. No legal referral, charge or court record was seeded.

### 0019 BP41 mailbox and reports permissions

Migration 0019 adds the player permission grants required for BP41 mailbox and
reports access. It is installed in Neon production and checksum-verified.
The BP41 production installation verified BP42 ledger version 19 alongside
global migration 27. No mailbox, report, notification or delivery-receipt
records were seeded by this permission migration.

## Migrations

- `0001_bp42_actor_session_authorization.sql` creates the provider-neutral
  principal, session, policy-version, principal-role, permission-grant and
  immutable audit record families.
- `0002_bp42_decision_scoped_permission_reader.sql` creates
  `sw_auth.matching_permission_grants(uuid,text,text,text,timestamptz)`.
  PostgreSQL derives the principal and role set from the supplied verified
  session ID; callers cannot supply an arbitrary principal or role.
- The reader is executable only by `sw_game_command`; read-only and PUBLIC
  cannot execute it. Game roles have schema USAGE but no direct table or
  sequence access.
- Session credential material is stored only as a 32-byte digest. Raw tokens
  are not stored. NPCs do not receive login accounts or sessions.

## Ownership and prerequisites

- Schema and objects: `sw_auth_owner`.
- BP03 owns `sw_people.person`; BP42 receives only USAGE and REFERENCES
  privileges needed for the person foreign keys.
- Ledger: `sw_auth.bp42_schema_migration`.
- No BP42 table is directly readable or writable by ordinary game roles.
- A future verified authentication provider must create the principal/session
  facts. The migration does not invent a player principal or session.

## 0003 BP07 career-owner permission-reader grant

Grants `sw_police_career_owner` schema USAGE and EXECUTE on
`sw_auth.matching_permission_grants(...)` only. It does not grant SELECT,
INSERT, UPDATE or DELETE on principals, sessions, permission grants or audit
records. The migration refuses a missing or privileged career-owner role and
verifies the restricted ACL.

This allows BP07's security-definer career action writer to validate a
session-bound permission without reading or writing BP42's private records.
The migration is BP42-owned and must be applied through the BP42 migration
runner.

## Current production boundary — verified 2026-12-29

The Neon production branch `production` was queried directly. Its
`sw_auth.bp42_schema_migration` ledger contains the contiguous versions
1–19, with migration names, SHA-256 checksums and application timestamps.
Version 19 (`bp42_bp41_mailbox_player_grants`) was applied at
2026-12-29 11:21:22 UTC.

The initial production inventory was principal 0, session 0, policy_version 1,
principal_role 0, permission_grant 397, audit 0 and player_profile 0.

Following explicit player-identity provisioning approval, the canonical
standalone player identity was registered through the BP42-owned
`sw_auth.register_standalone_player` function on this production branch:

- `principal`: 1 active player principal (`saltwater-game` issuer); `person_id`
  remains NULL, so the player is not incorrectly bound to a police personnel
  record before recruitment acceptance.
- `player_profile`: 1 profile for display name `Winnersroadmap`.
- `session`: 0 at the time of verification; a session is issued atomically by
  the existing API bootstrap/OAuth token path when the configured runtime
  authenticates against this same database.
- `principal_role`: 0; player access is currently driven by the explicit
  principal-kind permission grants, not a manually assigned role.
- `policy_version`: 1; `permission_grant`: 397; `audit`: 0 at the time of
  verification.

The production identity exists, but an active production session and a
verified end-to-end live-runtime connection are not yet evidenced. The
`saltwater-game-runtime` branch is a child snapshot of production from
2026-12-10 18:21:21 UTC (parent LSN `1/D909B0`), not a current production
replica. At the latest read-only comparison it contained 9,003 people, 3
principals, 188 active sessions and 49 grants; production contained 9,500
people, 1 principal, 0 sessions and 397 grants. The runtime branch has the
base principal/session tables but no `player_profile` table and no BP42
migration ledger. The API's database connection is selected by
`SALTWATER_RUNTIME_DATABASE_URL`; live runtime session evidence is on the
stale child branch, not production.

Its existing player principal uses issuer
`saltwater://vercel-protected-player`, subject `winnersroadmap`, and
`person_id=3`; the newly provisioned production principal uses issuer
`saltwater-game`, subject `player:909927e3-5688-4782-9c61-230d9f68dbd5`, and
`person_id=NULL`. Although the principal UUID is the same, these identity facts
do not match. Do not bind production to person 3 or treat the live runtime's
188 sessions as production sessions without an explicit, verified identity
migration plan. The presence of 397 grants does not itself prove a live
production session or provider-backed login. The session-bound permission
reader remains fail-closed without a verified session and matching grant.

The separate `saltwater-game-runtime` Neon branch was also checked and does
not contain `sw_auth.bp42_schema_migration`; this 19/19 installation claim
applies specifically to the `production` branch.

Disposable PostgreSQL tests create synthetic principals and sessions only
in the test database. Those fixtures are not copied to production.


BP42 migration 0004 exposes active session character identity through a SECURITY DEFINER reader and grants BP05 EXECUTE only. BP05 receives no direct session, principal or permission-catalogue SELECT.


## 0005 player-person binding reader

Migration 0005 adds `sw_auth.is_player_person_bound(integer)`, a narrow
BP42-owned predicate for trusted game-command code. It returns only a boolean
indicating whether a person is bound to a `player` principal. The binding is
persistent across session expiry or logout, so the NPC Director cannot assign
a former/offline player character as an NPC. The function does not expose
principal, session, credential or permission rows; only `sw_game_command`
may execute it. The BP16 NPC-readiness adapter consumes this interface.


## 0006 privacy-preserving player-binding consumer grants

Migration 0006 grants only schema USAGE and EXECUTE on `sw_auth.is_player_person_bound(integer)` to the BP08 `sw_police_owner` and BP33 `sw_hr_owner` roles. Both owners receive a boolean-only privacy-preserving predicate; neither receives direct SELECT on principal or session records. This supports BP08 controlled NPC roster assignment and BP33's opening employment/work-rest materialisers without crossing the BP42 data boundary.


## 0006/0007 player-binding consumer grants

BP42 `0006` grants the canonical boolean player-binding reader to BP05 and BP33 owners. BP42 `0007` adds the BP07 career owner. Consumers receive only schema usage and function execution; they receive no direct access to BP42 identity-binding tables.


## 0017 BP26 structured custody-control permission

Migration 0017 grants the player the BP26-owned `bp26.custody.control`
action on an existing custody episode. It enables validated structured
control snapshots stored inside the BP38 `custody.episode` record; it adds
no tables, does not grant BP23 exhibit ownership, and seeds no production
custody records. Apply through the guarded BP42 migration runner only.
