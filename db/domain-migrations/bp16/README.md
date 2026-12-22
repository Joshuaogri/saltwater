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
- BP35 0001: BP35-owned registration of the `BP16_TASK_OVERDUE` event consumed by
  BP16 deadline notifications and BP41 reporting.

The order is enforced by `scripts/migrate_bp16.py`. BP15 tables and chronology
functions remain owned by `sw_police_owner`; BP16 tables and functions are owned
by `sw_police_investigation_owner`; the event catalogue remains owned by
`sw_core_owner`. The runner verifies role membership and both schema/table owners, and grants
only the BP15 case read/reference and BP16 investigation read interfaces needed
across the boundary.

## Safety

The runner is read-only by default. Its apply mode is restricted to the
`saltwater_bp16_test` disposable database, requires `--allow-disposable` and a
non-empty approval reference, and has no production apply option. It does not
create personnel, cases, investigations, specialist records, player records,
or other gameplay data.

## BP02 scene-location boundary

BP02 migration 0004 exposes `sw_geo.resolve_bp02_location(text)`, a
BP02-owned resolver for the six approved stable SW-GEO-V1 scene-reference types accepted by
BP16 (district, neighbourhood, landmark, route, geo-zone and road). It returns only the stable spatial ID; `sw_game_command` and `sw_game_readonly` receive execute permission without
requiring direct SELECT on BP02 address/parcel records. The BP16
persistence adapter calls this interface, and the disposable acceptance checks
canonical addresses, parcels, districts, neighbourhoods, roads, nodes,
segments, access points, unknown-reference rejection and off-map context.

## BP39 checkpoint boundary

The historical BP16 proposal also contained checkpoint-binding tables/functions.
Those objects depend on the BP39-owned `sw_runtime.checkpoint_manifest`.
That BP39 manifest and its capture/validation contract are not in the current
main migration stream, so they are intentionally not copied into BP16's owner
migration. `PostgresInvestigationPort.bind_checkpoint` and
`validate_checkpoint_binding` must not be represented as production-ready
until the BP39 owner migration is restored and the end-to-end restore gate passes.
The BP35 overdue event type is installed by the BP35 owner migration; it does not
provide the missing BP39 checkpoint contract.

## Verification

`tests/pkg001/bp16_investigation_persistence_acceptance.sql` validates initial
write, parent-case enforcement, immutable case ownership, optimistic version
conflict, idempotent replay, append-only event history, case chronology
projection and read-only access. The dedicated disposable workflow applies
these migrations to an isolated PostgreSQL database only.
