# BP08 source proposal archive

This directory contains the recoverable BP08 SQL source proposals. These files are source artifacts, not an ordered production migration chain. They must not be applied to Neon by copying this directory or by filename order.

## Current source set

- `0026_bp08_unit_deployment.sql` — unit catalogue, establishment, membership and base deployment model.
- `0048_bp08_effective_unit_membership.sql` — effective-dated post ownership and membership integration.
- `0070_bp08_temporal_post_ownership_readers.sql` — temporal ownership readers.
- `0122_bp08_bp42_protected_unit_roster_reader.sql` — protected roster reader.
- `0241_bp08_controlled_unit_deployment_orders.sql` — controlled non-incident unit deployment orders.
- `0242_bp08_geographic_attachment_lifecycle.sql` — geographic responsibility and temporary attachments.
- `0243_bp08_unit_status_and_dissolution_controls.sql` — controlled operational status and unit lifecycle.
- `0244_bp08_unit_profile_integrity.sql` — unit profile integrity constraints.
- `0245_bp08_bp37_attachment_duration_guard.sql` — BP37-backed attachment duration enforcement.
- `0246_bp08_civilian_post_classification_gate.sql` — civilian job-family classification and post-fit guard.
- `0247_bp08_position_qualification_policy_gate.sql` — explicit fail-closed qualification policy.
- `0248_bp08_opening_personnel_allocation_ledger.sql` — immutable opening cohort allocation ledger.

## Recovery provenance

Proposals 0242–0248 were restored byte-for-byte from repository commit
`777ad61ff589f2f9b25702c05934d281531dba91`, the parent of the historical
commit that removed the legacy proposal files. The BP08 implementation
reconciliation document now records proposal 0245 and the corrected 370/110/20
opening allocation baseline.

## Deployment boundary

Restoring source files does not install schemas, execute migrations, create
personnel classifications, allocate live memberships, appoint personnel to
posts, or publish live rosters. BP08's original UNIT-001–UNIT-040 acceptance
remains disposable-test evidence. Production Neon remains untouched. Before
production use, the proposal set must be reconciled into an ordered, checksum-
tracked BP08 owner migration chain with dependency, ACL, rollback/recovery and
production preflight evidence, and explicit production authorization.
