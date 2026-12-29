# BP42 actor, session and permission foundation


## Current production ledger — 2026-12-28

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

Expected post-install inventory: 217 active player allow grants and 18 gameplay grants. The BP42 standalone-player postflight count is updated to 18. Production remains at 13/14 until the BP24 installation is explicitly approved and verified.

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

## Production boundary

The schema and permission reader are installed in Neon production at ledger
2/2 (migration checksums recorded and verified). Production contains no policy version, principal, session, principal-role
assignment, permission grant or audit row. Consequently, the reader returns no
permission grants and restricted BP07 promotion-panel access remains
fail-closed until a verified player/session integration and policy grant exist.

Disposable PostgreSQL tests create synthetic principals and sessions only in
the test database. Those fixtures are not copied to production.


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
