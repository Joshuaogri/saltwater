# BP37-03 — Temporal configuration persistence design

**Status:** registry, activation, BP39 checkpoint/recovery binding and PostgreSQL-backed runtime calendar reader implemented and passed isolated disposable PostgreSQL acceptance; Saltwater's actual calendar values remain unselected  
**Blueprint:** BP-37 Time and Scheduling  
**Dependency:** BP-39 checkpoint and controlled recovery  
**Scope:** disposable proposal and test design only; no production Neon write

## Existing authoritative mechanisms

- `sw_runtime.state.world_tick` is the sole committed simulation-time counter. It advances only one tick at a time while the runtime is running and the player is present.
- `sw_runtime.state.last_event_id` is the existing event watermark.
- `sw_core.simulation_event` enforces the committed runtime tick and lifecycle gates. Ordinary events are rejected while paused, recovering, stopped or player-absent; only the existing lifecycle event codes and a narrow tick-zero bootstrap allowlist bypass that gate.
- BP-39 captures a repeatable-read checkpoint in `sw_runtime.checkpoint_manifest`, including runtime state, player presence, world tick, event watermark/count, event-work counts and schedule counts. Manifest evidence is immutable except for the one-way validation state.
- BP-39 validation recalculates a manifest digest and checks the current runtime/event/schedule/population state. Its existing digest is an MD5 corruption fingerprint, not an authenticity signature.
- BP-39 recovery refuses to proceed while BP37 schedule claims remain unresolved. A claim released before owner handoff at a pause boundary returns to pending; a claim retained after owner handoff remains unresolved until the owner determines whether its side effect committed.

## Design decisions for the implementation

1. Keep the single existing runtime clock. Do not add another tick, elapsed-time counter, or event watermark.
2. Store temporal configurations as immutable records with stable configuration ID, positive version, canonical JSON payload and SHA-256 content fingerprint. The configuration ID/version identify the selected record; the fingerprint verifies its exact content.
3. Retain historical configuration versions. A new configuration is a new record, never an update to an existing version.
4. Represent the active configuration as one controlled runtime reference to a configuration ID/version. Enforce a foreign key to the immutable registry and a single active selection.
5. Activation must be a controlled, idempotent, provenance-bearing operation. It must not bypass `guard_state_update`, the simulation-event lifecycle guard, or BP35/BP39 recovery controls. Event insertion must use an explicitly authorised temporal-configuration event path and preserve the current committed `world_tick`.
6. Extend the existing BP-39 checkpoint manifest with the active configuration ID, version and SHA-256 fingerprint. Include all three fields in its digest and validation gate. Do not duplicate `world_tick` or `last_event_id`.
7. Checkpoint capture fails closed if no active configuration exists or if its stored fingerprint does not match the canonical payload. Validation fails if the active configuration identity/version/fingerprint/activation tick/event differs from the captured values or if the captured registry record or activation evidence is missing.
8. Recovery/resume now requires a checkpoint ID and validates its exact temporal configuration, activation evidence and unchanged world tick before returning the runtime to ready/player-absent state. A missing or changed configuration leaves the runtime in recovery; it never silently substitutes a newer version.
9. Keep the calendar epoch, calendar pattern, timezone, tick duration, civil-time policy and all other unresolved Saltwater choices as explicit configuration content. This persistence work must not select defaults for them.
10. Restrict registry, active-reference and checkpoint writes to controlled database functions/roles. Revoke direct public mutation. Preserve append-only activation history and actor/approval/source provenance.

## Required acceptance coverage

- Register a new configuration and verify its canonical payload and SHA-256 fingerprint.
- Reject duplicate ID/version with different content; allow idempotent replay only for identical content.
- Reject update/delete of a registered configuration and activation-history record.
- Activate a configuration through the controlled path and verify event provenance, committed tick and active reference.
- Reject activation under invalid lifecycle states, stale expected version, invalid fingerprint, missing provenance and unauthorised role.
- Verify that an activation cannot advance `world_tick` or modify `last_event_id` except through the normal event watermark mechanism.
- Capture a BP-39 checkpoint and verify all three temporal identity fields are included in its digest.
- Validate a matching checkpoint; then independently test missing registry record, changed payload/fingerprint, changed active version and changed active ID as fail-closed cases.
- Verify recovery cannot resume a checkpoint with unresolved or mismatched temporal configuration.
- Confirm paused/player-absent time remains frozen and no host wall-clock value is used.
- Run all tests against disposable PostgreSQL and retain CI logs. Production Neon remains untouched.

## Implementation sequence

1. **Implemented:** immutable temporal-configuration registry and append-only activation history.
2. **Implemented:** controlled active-configuration reference, event-audited activation and verified active-configuration reader.
3. **Implemented:** BP-39 checkpoint fields, manifest digest and validation gate for configuration ID/version/SHA-256/activation tick/event.
4. **Implemented:** recovery completion now requires a checkpoint reference and refuses mismatched calendar identity or world tick.
5. **Passed:** isolated disposable PostgreSQL workflow covering registration, activation, checkpoint pinning, version mismatch, recovery refusal/resume, and Python adapter contracts.
6. **Implemented:** Python payload parser, fingerprint-verifying PostgreSQL configuration store, live clock adapter that reloads the active version on each snapshot, and player-application wiring.
7. **Passed:** disposable PostgreSQL integration loads the active synthetic calendar through the real SQL reader and verifies the runtime clock does not advance world time.
8. **Remaining design input:** the actual Saltwater calendar, epoch, tick scale, weekday catalogue and timezone transition rules have not been selected. The runtime is ready to load them when defined; no fictional calendar has been silently invented.

## Verified implementation increment (2026-11-29)

- Proposal: `db/proposals/0051_bp37_temporal_configuration_persistence.sql`.
- Migration source: `db/migrations/0057_bp37_temporal_configuration_persistence.sql` (not deployed to Neon).
- Checkpoint binding stores the active configuration ID, version, SHA-256, activation tick and activation event ID; all are covered by the manifest digest and an explicit validation gate.
- Checkpoint capture requires a valid active configuration. Recovery completion requires a checkpoint ID and rejects changed configuration identity or world tick.
- [BP37/BP39 disposable PostgreSQL acceptance, run 46262598122](https://github.com/Joshuaogri/saltwater/actions/runs/46262598122): PASS, including registry, activation, checkpoint/recovery, synthetic runtime-reader integration and Python adapter tests.
- [BP37 calendar engine unit tests, run 46262507188](https://github.com/Joshuaogri/saltwater/actions/runs/46262507188): PASS.
- Only synthetic calendar fixtures were used in disposable PostgreSQL. No Saltwater calendar, epoch or timezone policy was selected.
- Production Neon remains untouched.

**BP37-03 implementation is complete for the persistence/runtime integration layer.** The active configuration is now consumed by the game runtime and is bound to checkpoint/recovery. The actual Saltwater calendar values remain a separate game-world configuration choice; the system deliberately does not invent them.
