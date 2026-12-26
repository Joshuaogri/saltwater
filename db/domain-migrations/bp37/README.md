# BP37 temporal configuration persistence

## 0001 temporal configuration registry

This BP37-owned migration extracts only the temporal configuration registry,
activation history, guarded active pointer and read API from historical
migration 0057. It deliberately excludes BP39 checkpoint-manifest changes and
does not write to the global `sw_ops.schema_migration` ledger.

Registration and activation require an approved BP30 decision with exact
actor, action, scope and current world tick. The BP30 decision ID is supplied
as `approval_ref`; the scope is
`scope_kind=temporal_configuration`; `scope_ref=<configuration_id>:<version>`. No configuration is registered or activated
by the migration itself.

The activation writer is BP37-owned, writes a core simulation event, updates
the runtime singleton's event watermark and appends activation history. The
active-configuration reader is available to game-command and read-only roles;
the underlying tables remain inaccessible to those roles.

## Owner dependencies

- BP37 objects: `sw_runtime_owner`.
- Core event type/table/sequence permissions: granted by `sw_core_owner`.
- BP30 authority reader: `sw_runtime_owner` receives execute-only access via
  BP30 migration 0002.
- BP39 checkpoint-manifest integration remains BP39-owned and is not included.
- Ledger: `sw_runtime.bp37_schema_migration`.

No active configuration is seeded. Without a BP30 decision, register and
activate calls fail closed.


## Production installation status

BP37 migrations 0001 and 0002 are installed in Neon production.

- BP37 ledger: 2/2.
- Migration 0001 checksum: `cb076a0ced2f3ddb4b37d8ba7d44c7cb4f18ff2f3d89b4e97898efe56b188ba3`.
- Migration 0002 checksum: `c62664e6f1e84df8fc0335a2f87113b8b7b33d4ee468eb5508195b71140e3c0f`.
- Database size before: 131,203,072 bytes.
- Database size after: 131,424,256 bytes.
- Growth: 221,184 bytes (0.2109375 MiB).
- Owner: `sw_runtime_owner`.
- The runtime owner receives INSERT/REFERENCES on `sw_core.simulation_event` and SELECT only on its `event_id` column for INSERT RETURNING; it has no full-table SELECT.
- Command and read-only roles can execute `world_date_at_tick(bigint)`; configuration tables remain inaccessible.
- No temporal configuration has been registered or activated. The date reader fails closed without an approved active configuration.
- Runtime state remains `0:false:true:0`.

Disposable PostgreSQL acceptance passed in GitHub Actions run #19:
https://github.com/Joshuaogri/saltwater/actions/runs/50880292942

The disposable calendar used only for acceptance is not production canon and was not imported.


## Production installation status

BP37 migrations 0001 and 0002 are installed in Neon production (ledger 2/2).
The temporal registry, activation history, active pointer and historical
world-date reader are owned by `sw_runtime_owner`. The core event type was
installed by `sw_core_owner`; runtime event permissions are least-privilege:
INSERT/REFERENCES plus SELECT on `event_id` only, not table-wide SELECT.

- Migration package: 22,644 bytes (0.021595 MiB).
- Immediate preflight database size: 131,203,072 bytes.
- Database size after installation: 131,432,448 bytes.
- Observed growth: 229,376 bytes (0.21875 MiB), below the 2 MiB ceiling.
- BP37 ledger: 2/2.
- Temporal configurations: 0.
- Activation history: 0.
- Active configuration pointer rows: 0.
- Temporal activation core events: 0.
- BP30 authority grants and decisions: 0.
- Runtime state remains `0:false:true:0`.

Registration and activation require a matching approved BP30 decision. The
world-date reader fails closed when no configuration has been activated. No
calendar, epoch, timezone or active date has been invented.


BP37 migration 0003 grants BP05 REFERENCES on temporal configuration and column-only UPDATE(last_event_id) on runtime state. No broad runtime-state UPDATE is granted.


## 0007 BP07 career runtime lock

BP37 `0007` grants the BP07 career owner read access to runtime state and update access only to the singleton/last-event lock columns required by the controlled appointment writer.


## BP11 communications consumer grant

Migration 0022 grants `sw_comms_owner` schema usage and SELECT-only access to the authoritative `sw_runtime.state` singleton. BP11 uses it to enforce player-presence, pause and current-tick boundaries; it cannot update or advance runtime state.


The BP37 owner stream now extends through migration 0022. Migration 0022 grants `sw_comms_owner` SELECT-only access to `sw_runtime.state` so BP11 can enforce the authoritative pause, player-presence and simulation-tick boundaries without owning or advancing the clock.
