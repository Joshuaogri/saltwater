# BP12 — Incident Management database migrations

Canonical BP12 PostgreSQL owner package for Saltwater.

- Owner role: `sw_incident_owner` — NOLOGIN, NOINHERIT, non-privileged.
- Schema: `sw_incident`.
- Ledger: `sw_incident.bp12_schema_migration`.
- Bootstrap: `0000_bp12_owner_bootstrap.sql`.
- Numbered migration chain: `0001`–`0003`, contiguous and SHA-256 checked.
- Production target: Neon project `Saltwater`, database `neondb`, production branch.
- No operational records are seeded by these migrations.

## Apply order

1. Run the owner bootstrap as the authorized Neon database owner. It creates the isolated schema and ledger and grants BP12 only the upstream access needed for canonical person, geography, personnel, unit, event and runtime references.
2. Keep the bootstrap session on `sw_incident_owner`.
3. Apply `0001_bp12_incident_core.sql`.
4. Apply `0002_bp12_command_handover.sql`.
5. Apply `0003_bp12_owner_security_grants.sql`.
6. Record each exact source SHA-256 in `sw_incident.bp12_schema_migration`.
7. Reset the role and revoke the temporary `sw_migration_executor` membership from `sw_incident_owner`.

The numbered migrations must be applied atomically and in order. Do not replay an applied version with changed source. Compare the ledger checksum with the exact repository file before any retry.

## Owned database objects

- 8 operational tables: incident, incident event, assessment, source link, location, party, decision and command handover.
- 1 read-only current-incident view.
- 11 owner-bound functions for incident creation, assessment, lifecycle, location history, operational timeline and command handover.
- 8 owned sequences, including the migration-independent identity sequences.

The operational tables must remain empty after schema installation. Incident records are created only by normal game operations.

## Access boundaries

- `sw_incident_owner` owns every BP12 relation, sequence and function.
- `sw_game_command` receives EXECUTE only on the approved command functions; it has no direct INSERT, UPDATE, DELETE or TRUNCATE access to BP12 tables.
- `sw_game_readonly` receives read-only view/history access.
- `sw_comms_owner` receives only schema usage and the incident create/transition function calls needed by BP11.
- Upstream BP02/BP03/BP07/BP08/BP10/BP11 records remain owned by their own blueprints. BP12 uses narrow references and does not duplicate them.

## Production verification

On 2026-12-26, BP12 was installed in production Neon:
- ledger 3/3, contiguous, SHA-256 source checksums;
- 8/8 operational tables empty;
- 1 view and 11/11 functions owned by `sw_incident_owner`;
- no direct game-role DML on operational tables;
- BP11 communications owner can call the approved incident creation/transition API;
- no incident, dispatch, caller, personnel or command-handover records were seeded.

BP12's existing disposable PostgreSQL acceptance remains the behavioral test source. Production verification here establishes schema, ownership, access and empty-state installation; it does not claim a new live gameplay session or API deployment.


## 0004 BP08 incident-reader grants

Migration 0004 grants BP08's owner and the trusted game-command role column-limited SELECT access to incident identity, status, category, priority and location facts. It grants no incident mutations or direct table DML; BP12 remains the sole incident master.


## 0005 BP10 corrected-destination consumer grant

Migration 0005 extends the BP12 operational timeline writer to accept the corrected-route crew acknowledgement event and grants BP08/BP10's police owner execute-only access to BP12's canonical incident-location writer. BP12 remains the owner and writer of incident-location and timeline records.
