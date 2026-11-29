# BP37-03 — Temporal configuration persistence design

**Status:** design findings recorded; implementation and acceptance pending  
**Blueprint:** BP-37 Time and Scheduling  
**Dependency:** BP-39 checkpoint and controlled recovery  
**Scope:** disposable proposal and test design only; no production Neon write

## Existing authoritative mechanisms

- `sw_runtime.state.world_tick` is the sole committed simulation-time counter. It advances only one tick at a time while the runtime is running and the player is present.
- `sw_runtime.state.last_event_id` is the existing event watermark.
- `sw_core.simulation_event` enforces the committed runtime tick and lifecycle gates. Ordinary events are rejected while paused, recovering, stopped or player-absent; only the existing lifecycle event codes and a narrow tick-zero bootstrap allowlist bypass that gate.
- BP-39 captures a repeatable-read checkpoint in `sw_runtime.checkpoint_manifest`, including runtime state, player presence, world tick, event watermark/count, event-work counts and schedule counts. Manifest evidence is immutable except for the one-way validation state.
- BP-39 validation recalculates a manifest digest and checks the current runtime/event/schedule/population state. Its existing digest is an MD5 corruption fingerprint, not an authenticity signature.
- BP-39 recovery already refuses to proceed while BP37 schedule claims remain unresolved.

## Design decisions for the implementation

1. Keep the single existing runtime clock. Do not add another tick, elapsed-time counter, or event watermark.
2. Store temporal configurations as immutable records with stable configuration ID, positive version, canonical JSON payload and SHA-256 content fingerprint. The configuration ID/version identify the selected record; the fingerprint verifies its exact content.
3. Retain historical configuration versions. A new configuration is a new record, never an update to an existing version.
4. Represent the active configuration as one controlled runtime reference to a configuration ID/version. Enforce a foreign key to the immutable registry and a single active selection.
5. Activation must be a controlled, idempotent, provenance-bearing operation. It must not bypass `guard_state_update`, the simulation-event lifecycle guard, or BP35/BP39 recovery controls. Event insertion must use an explicitly authorised temporal-configuration event path and preserve the current committed `world_tick`.
6. Extend the existing BP-39 checkpoint manifest with the active configuration ID, version and SHA-256 fingerprint. Include all three fields in its digest and validation gate. Do not duplicate `world_tick` or `last_event_id`.
7. Checkpoint capture must fail closed if no active configuration exists or if its stored fingerprint does not match the canonical payload. Validation must fail if the active configuration identity/version/fingerprint differs from the captured values or if the captured registry record is missing.
8. Recovery/resume must validate the checkpoint's exact temporal configuration before returning the runtime to a playable state. A missing or changed configuration must leave the runtime safely unavailable; it must never silently substitute a newer version.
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

1. Add the immutable temporal-configuration registry and append-only activation history.
2. Add a controlled active-configuration reference and event-audited activation function, respecting the existing lifecycle/event guards.
3. Extend the existing BP-39 checkpoint manifest capture, digest and validation routines.
4. Add disposable PostgreSQL acceptance tests and an isolated workflow if the integrated workflow is blocked by unrelated failures.
5. Update the BP-37 specification and README only after the implementation and test evidence are verified.

**Completion is not claimed by this design note.** BP37-03 remains in progress until the database proposal, runtime integration, checkpoint/recovery checks and acceptance tests have passed.
