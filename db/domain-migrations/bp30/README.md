# BP30 governance authority record stream

BP30 is the sole owner of governance decisions and delegated authority. This
stream provides the database authority record interface consumed by BP07 and
other blueprint owners.

## 0001 authority record foundation

Creates append-only authority grants, grant lifecycle events, governance
decisions and the narrow `sw_governance.decision_authorises(...)` reader.
The reader returns false unless an approved decision and matching live
delegation agree on actor, action, scope and effective tick. Suspended or
revoked delegations fail closed.

The tables are not directly readable or writable by game-command or
read-only roles. Only the reader function is executable by
`sw_game_command`. Record insertion remains BP30-owner controlled until
session-scoped BP42 actor authentication and BP30 writer services are integrated.
No production authority grants or governance decisions are seeded by this
migration.

## Ownership

- Schema and objects: `sw_governance_owner`.
- Ledger: `sw_governance.bp30_schema_migration`.
- Game command: function execution only.
- Read-only role: no schema or table access.
- BP07 must not create, update or duplicate governance records.

The runner is read-only by default. Production apply requires the exact
`neondb` target, an approval reference and a database-growth ceiling.
