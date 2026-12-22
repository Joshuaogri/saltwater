# BP16 durable investigation persistence

This stream installs BP16's versioned investigation snapshot ledger and typed
BP17–BP27 specialist-owner snapshots. BP15 remains the owner of case identity,
case administration, and case chronology. The BP16 runner coordinates the
minimum BP15 prerequisite/interface migrations in the required dependency order.

## Migration ownership and order

- BP15 0001: durable case identity, lifecycle and append-only case events.
- BP15 0002: versioned case-administration snapshot and revision history.
- BP16 0001: versioned investigation snapshots and append-only snapshot event ledger.
- BP15 0003: append-only BP16 activity projection into the BP15 case chronology.
- BP16 0002: typed, versioned BP17–BP27 specialist owner-record snapshots and history.

The order is enforced by `scripts/migrate_bp16.py`. BP15 tables and chronology
functions remain owned by `sw_police_owner`; BP16 tables and functions are owned
by `sw_police_investigation_owner`. The runner verifies role membership and the
`sw_police` schema owner, and grants only the BP15 case read/reference and
BP16 investigation read interfaces needed across the boundary.

## Safety

The runner is read-only by default. Its apply mode is restricted to the
`saltwater_bp16_test` disposable database, requires `--allow-disposable` and a
non-empty approval reference, and has no production apply option. It does not
create personnel, cases, investigations, specialist records, player records,
or other gameplay data.

## BP39 checkpoint boundary

The historical BP16 proposal also contained checkpoint-binding tables/functions.
Those objects depend on the BP39-owned `sw_runtime.checkpoint_manifest`.
That BP39 manifest and its capture/validation contract are not in the current
main migration stream, so they are intentionally not copied into BP16's owner
migration. `PostgresInvestigationPort.bind_checkpoint` and
`validate_checkpoint_binding` must not be represented as production-ready
until the BP39 owner migration is restored and the end-to-end restore gate passes.

## Verification

`tests/pkg001/bp16_investigation_persistence_acceptance.sql` validates initial
write, parent-case enforcement, immutable case ownership, optimistic version
conflict, idempotent replay, append-only event history, case chronology
projection and read-only access. The dedicated disposable workflow applies
these migrations to an isolated PostgreSQL database only.
