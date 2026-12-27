# BP42 actor, session and permission foundation


## Current production ledger — 2026-12-27

Neon production is at BP42 migration **12/13**. Migrations 0001–0012 are installed; migration 0013 is pending explicit production-write approval.

The current production permission catalogue has 98 active player allow grants, including 16 gameplay command grants. BP21 contributes 20 purpose-scoped grants and BP22 contributes 54 purpose-scoped grants.

### 0013 BP23 evidence permissions

Migration 0013 adds 60 rows in total:

- 51 BP23-scoped action, linked-record and field-level grants.
- 8 BP38 canonical-record create/correct/find/list/read/source/reference/field grants for the evidence.exhibit.record owner domain.
- 1 player gameplay grant for the evidence command.

The disposable BP21–BP23 canonical-record integration workflow applied all 13 BP42 migrations and passed. After production application, the expected inventory is 158 active player allow grants and 17 gameplay grants. No BP23 production permission grants have been written yet.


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
