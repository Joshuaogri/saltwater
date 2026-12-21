# BP37 temporal configuration persistence

## 0001 temporal configuration registry

This BP37-owned migration extracts only the temporal configuration registry,
activation history, guarded active pointer and read API from historical
migration 0057. It deliberately excludes BP39 checkpoint-manifest changes and
does not write to the global `sw_ops.schema_migration` ledger.

Registration and activation require an approved BP30 decision with exact
actor, action, scope and current world tick. The BP30 decision ID is supplied
as `approval_ref`; the scope is
`temporal_configuration:<configuration_id>:<version>` (encoded as
`<configuration_id>:<version>`). No configuration is registered or activated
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
