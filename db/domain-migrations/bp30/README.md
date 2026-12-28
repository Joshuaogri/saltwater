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
read-only roles. The reader function is executable by `sw_game_command` and, after migration
0003, the BP07 career owner. Record insertion remains BP30-owner controlled;
BP07 receives no direct table or sequence privileges.
Migrations 0001–0007 establish the empty authority foundation; BP30 migration 0008 later adds the two BP26-scoped opening-world delegations.

## 0003 BP07 career-owner reader grant

Grants `sw_police_career_owner` schema USAGE and EXECUTE on the narrow
`decision_authorises(...)` function only. This is required so BP07's
security-definer career writer can validate a BP30 decision without direct
access to governance tables. The migration refuses a missing or privileged
career-owner role and verifies that direct table reads remain denied.

This migration is owner-scoped to BP30. It does not create authority grants,
governance decisions, or player principals.

## Ownership

- Schema and objects: `sw_governance_owner`.
- Ledger: `sw_governance.bp30_schema_migration`.
- Game command: function execution only.
- Read-only role: no schema or table access.
- BP07 must not create, update or duplicate governance records.

The runner is read-only by default. Production apply requires the exact
`neondb` target, an approval reference and a database-growth ceiling.


## Production installation status

BP30 migrations 0001 and 0002 are installed in Neon production. The `sw_governance`
schema and all three append-only authority record tables are owned by
`sw_governance_owner`; the `decision_authorises` reader is executable only by
`sw_game_command`. Game-command and read-only roles have no direct table
access, and read-only/PUBLIC cannot execute the reader.

- BP30 ledger in production at last audit: 2/2; migration 0003 is proposed and not yet applied.
- BP30 2/2. Database size at the latest full BP07 verification: 131,432,448 bytes.
- Observed BP30 growth from its initial preflight baseline: 401,408 bytes (0.3828125 MiB); migration 0002 added 8,192 bytes (0.0078125 MiB).
At the initial BP30 v1 baseline (before migration 0008):
- Authority grants: 0.
- Governance decisions: 0.
- Authority grant lifecycle events: 0.
- Unknown decision references return false.

BP37 runtime has execute-only access to the BP30 decision reader so temporal registration and activation can validate exact actor/action/scope/tick. Migrations 0001–0007 provide the read-only authority foundation; migration 0008 adds the limited BP26 custody delegation without granting general BP30 write access to game roles.
Trusted BP30 record writers remain blocked pending BP42 session-scoped actor
identity and permission integration. No authority has been invented or seeded.


## BP10 governance-reader grant (0006)

Migration 0006 grants the BP10 owner role read-only access to the BP30 authority-grant, authority-grant-event and governance-decision records used by field-activity handover and external-handoff checks. It grants no write privileges and does not expose these records to game roles.


## 0007 BP16 scoped decision-reference reader

Adds `sw_governance.bp30_authorised_decision_refs(actor, action, scope, tick)`,
a `SECURITY DEFINER` reader that returns decision IDs only when the
decision and its linked authority grant are approved, effective, unexpired,
unsuspended and an exact match for the requested actor, action and scope.
The game-command role receives EXECUTE only; the read-only role and PUBLIC
cannot execute it, and neither game role receives direct governance-table
access. BP16 uses this interface to discover the exact BP30 decision reference
that its existing `decision_authorises` mutation gate will independently
revalidate.

The function exposes no rationale, conditions, proposer, approver or other
governance record fields. It does not create, change or seed any authority
decision or grant.

- Source migration: `0007_bp30_authorised_decision_reference_reader.sql`.
- Production status at this change: BP30 ledger 6/6; 0007 is committed on
  `main` but is not installed in Neon production.
- Production authority grants and decisions are unchanged by this migration.


## 0008 BP26 custody authority delegation

Migration 0008 extends `decision_authorises(...)` so a wildcard BP30 decision/grant
is accepted only for concrete `custody:<id>` scopes. No other scope kind or
action receives wildcard matching.

It records two opening-world decisions for the existing `npc-director:main`
Simulation Director actor, delegated by `player:world-creator`:

- `custody_detention`
- `custody_booking_identity_correction`

Both are non-subdelegable and effective from canonical tick 0. The booking
correction grant remains constrained by BP26 runtime checks: the canonical
BP03 person cannot change and an existing booking snapshot is required.
No release or transfer authority is granted. BP28 court orders remain the
release authority.

The grant and decision rows are immutable BP30 records. The migration verifies
exact identity, action, scope, actor, provenance and idempotency. Game-command
and read-only roles receive no direct governance-table access.

- Migration: `0008_bp30_bp26_custody_authority_delegation.sql`.
- Approval: `docs/production-approvals/BP26-BP30-CUSTODY-AUTHORITY-DELEGATION-2026-12-28.md`.
- Approval reference: `CHAT-AUTHORIZATION-2026-12-28-BP26-COMPLETE-INSTALL`.
- Production installation is guarded, limited to BP30 ledger version 8 and a 1 MiB database-growth ceiling.


## Production installation status — 28 December 2026

BP30 owner migration 0008 is installed and verified in the Saltwater production Neon database.

- BP30 migration ledger: version 8.
- Global migration ledger: version 20 at the time of BP30 installation.
- BP42 migration ledger: version 17.
- BP39 migration ledger: version 2.
- Custody authority grants: exactly 2.
- Custody governance decisions: exactly 2.
- Both decisions authorize only `npc-director:main` for `custody_detention` and `custody_booking_identity_correction` on concrete `custody:<id>` scopes.
- Release and non-custody actions return denied.
- No custody episode or custody canonical record was seeded.

The migration was applied by GitHub Actions run `52305183976`; the corrected idempotent production postflight passed in run `52305411612`. Neon read-only verification confirmed the decision function returns true for the two approved actions and false for release and non-custody scope. The database grew by 8,192 bytes for the two grants, two decisions and migration ledger entry.
