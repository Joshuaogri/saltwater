# GitHub-to-Neon schema synchronisation

**Canonical repository branch:** `main`  
**Neon project:** `misty-breeze-20463094`  
**Production database:** `neondb`  
**Production branch:** `br-still-cloud-bdvaw8u4` (`production`)

## Rule

A schema change is not complete when it is only committed to GitHub. It is complete only after the corresponding migration has been applied to the exact production Neon branch and its ledger/checksum and live schema have been verified.

## Automated lanes

- `neon-global-schema-sync.yml` watches `db/migrations/**` and `scripts/migrate.py`. It applies the ordered global migration stream using the canonical migration runner, then verifies every checksum and the live schema fingerprint.
- `neon-bp02-schema-sync.yml` watches `db/domain-migrations/bp02/**` and `scripts/migrate_bp02.py`. It applies and verifies the independent BP02 geography migration ledger.
- Both workflows run after pushes to `main`, serialize deployments per migration stream, and reject a connection unless its database, Neon project ID, and Neon branch ID exactly match Saltwater production.
- Proposal SQL, benchmark fixtures, tests, and seed/data imports are not migrations and are not automatically executed by these workflows.

## Fail-closed behaviour

- A checksum mismatch, version gap, unknown ledger version, wrong branch, or live-schema fingerprint mismatch fails the workflow.
- A failed migration stops the sequence; later migrations are not attempted.
- Global and BP02 migrations keep their separate ledgers. BP02 never writes `sw_ops.schema_migration`.
- Existing migration files must not be edited to represent new schema changes. Add a new forward-only migration with the next available version in the relevant stream.
- Never fabricate historical ledger rows or replay an unverified migration to close a ledger gap.
- Data imports and bulk materialisation are separate operations; these schema workflows do not authorise or perform them.

## Current production baseline — read-only verification, 2026-12-19

The exact production branch was queried directly through Neon:

- `sw_ops.schema_migration`: versions 1 and 2 only.
- `sw_geo.bp02_schema_migration`: versions 1–3, with checksums matching all three current BP02 migration files. Migration 0003 is now applied and verified on production.
- The separate `saltwater-game-runtime` branch has eight global ledger rows, including historical version 0102. That historical 0102 row is not present in production and must not be used to describe the production ledger.

Migration 0003 created the BP02 runtime identity bridge with 4,914 rows. The database measured 24,903,680 bytes (24.904 MB) immediately before the migration and 26,910,720 bytes (26.911 MB) afterward, a measured increase of 2,007,040 bytes (2.007 MB). The district and address resolver smoke checks passed using source IDs read from the live BP02 tables. The global ledger was not changed by this independent migration.

The global ledger/schema history is not yet reconciled. The new global workflow deliberately uses the existing runner's fingerprint and checksum barriers, so it refuses to apply pending global migrations while the live schema differs from the recorded baseline. This is intentional protection, not a successful global migration. Complete the read-only reconciliation and establish a reviewed, evidence-backed baseline before expecting the global lane to turn green.

No production database changes were made while establishing this policy.



## Superseding read-only production reconciliation — 2026-12-19

**Current status:** The prior two-stream migration description above is historical and is not an executable instruction. A subsequent live read-only audit of the exact production target on 2026-12-19 verified:

- Project `misty-breeze-20463094`
- Branch `production` / `br-still-cloud-bdvaw8u4`
- Database `neondb`, PostgreSQL 18.7
- `pg_database_size(current_database()) = 10,903,552` bytes (10.904 decimal MB)
- Only user schema: `public`; zero user tables, views, sequences or routines
- Neither `sw_ops.schema_migration` nor `sw_geo.bp02_schema_migration` exists
- Neither `sw_property.import_dataset` nor `sw_runtime.bp02_identity_map` exists

The current `main` tree also has no `db/migrations/` or `db/domain-migrations/bp02/` directory. GitHub Contents API returned 404 for both. The older ledger and 4,914-row BP02 bridge statements above do not describe the current live production state and must not be used as current facts.

**Policy correction:** Saltwater has one fresh global migration authority, beginning at 0001, as required by `SW-OPERATING-001 §5C`. The separate BP02 ledger and push-triggered production-apply design described earlier are superseded. GitHub push checks may detect/report parity read-only; production writes remain gated by explicit approval for the specific operation after a measured size report. No migration is authorised by this addendum.

No production SQL write was performed during this reconciliation. See [the architecture review](../database/SALTWATER-PRODUCTION-DATABASE-ARCHITECTURE-REVIEW-2026-12-19.md) for the detailed evidence and remaining design gates.
