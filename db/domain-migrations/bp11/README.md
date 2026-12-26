# BP11 — Emergency Communications owner migrations

This is the canonical fresh-schema BP11 communications migration stream.

- Owner: `sw_comms_owner`
- Schema: `sw_comms`
- Ledger: `sw_comms.bp11_schema_migration`
- Current chain: 17 contiguous, SHA-256-verified migrations.
- Runner: `scripts/migrate_bp11.py` (read-only by default).
- Owner bootstrap: `scripts/bootstrap_bp11_owner.py` (guarded; NOLOGIN/NOINHERIT/non-privileged).

## Cross-blueprint installation order

1. Bootstrap `sw_comms_owner` under the guarded role-bootstrap script.
2. BP03 migration 0004 grants read/reference access to canonical person IDs.
3. BP04 migration 0040 creates the partner-service registry under `sw_property_owner` and grants the narrow BP04 reads.
4. BP09 migration 0025 creates console, channel, recipient and fallback configuration under `sw_police_owner`.
5. BP37 migration 0022 grants BP11 SELECT-only access to authoritative runtime state.
6. BP10 migration 0024 grants BP11 read-only deployment reconciliation access. Apply BP10 only through 0024 at this stage.
7. Apply BP11 migrations 0001–0017 under `sw_comms_owner`.
8. Apply BP10 migration 0025 under `sw_police_owner` to install the duty, qualification, console/channel and handover-aware sign-off readers. Then verify BP10 25/25.

The BP03/BP04/BP09/BP10/BP37 owner grants remain in their respective owners. BP11 does not create shadow person, business, resource, deployment, clock or incident records.

## Explicitly gated owner dependencies

- BP12 incident master is now installed in production Neon under `sw_incident_owner` (ledger 3/3). BP11 has schema usage and controlled EXECUTE access to BP12 incident creation and lifecycle functions. Duplicate linkage still follows BP12's explicit duplicate-link lifecycle rules; no incident records are seeded.
- BP38/BP39 retention/legal-hold relations are not installed. Text-record retention reads return `policy_unavailable`; no expiry is inferred and no record is deleted.
- No operational data is seeded: no callers, contacts, console sessions, messages, partner services, channels, recipients, consoles, dispatches or outage records.

## Verification

The disposable workflow creates minimal upstream owner contracts, applies each owner migration in dependency order, installs BP11 through its runner, installs BP10 0025 after BP11, verifies owner/ACL/empty-table boundaries, and runs BP11 Python unit tests plus cross-blueprint readiness SQL acceptance.

Production application requires provider-attested Neon target verification, an explicit approval reference, the exact preflight database byte count and a reviewed growth ceiling.
