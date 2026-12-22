# Production schema-only snapshot and offline reconciliation

Date: 2026-12-17  
Repository: `Joshuaogri/saltwater` (`main`)  
Mode: read-only source capture; isolated restore and comparison only

## Purpose

The production migration inventory records sampled observations, not a complete semantic audit. A schema-only snapshot allows those observations to be checked against a consistent PostgreSQL catalog without copying production rows or applying migrations to production.

This procedure does not prove that a migration ran. Object presence is evidence about the current schema only; migration-ledger identity, object definitions, grants, data invariants and historical conflicts remain separate checks.

## Hard safety boundaries

- Do not run migrations, DDL, DML, seed imports, or repair statements against production.
- Do not create a Neon branch, snapshot, export, or temporary database as part of this procedure without explicit approval.
- Do not put a production connection string, password, API token, or secret into GitHub Actions, repository files, issues, logs, or chat.
- Do not include production table data in the snapshot.
- Do not restore the snapshot over an existing database. Use a newly created disposable local PostgreSQL database/container.
- Keep the original dump private. It may contain function bodies, role names, comments, and internal schema details even though it contains no table rows.
- The production schema capture is an operator-run action. This repository procedure does not initiate a production connection.

## Capture a schema-only dump

Run this locally from a trusted machine with PostgreSQL client tools installed. Supply the connection string through a private environment variable or a local password file; never put it in shell history or a committed file.

```sh
pg_dump --schema-only --no-owner --no-privileges \
  --format=plain \
  --file=saltwater-production-schema-only.sql \
  "$SALTWATER_PRODUCTION_DATABASE_URL"
```

The command is a read-only catalog/schema extraction. It does not export table rows or change database objects. It may wake a suspended Neon compute and incur compute usage. Do not run it if that usage is not acceptable.

Before sharing or storing the dump, inspect it for credentials or environment-specific secrets in function bodies and comments. Do not blindly publish it to the repository. Prefer keeping it local and deleting it securely after the review.

Record separately (without credentials):
- capture timestamp and timezone;
- project/branch/database identifiers;
- PostgreSQL server version;
- pg_dump client version;
- dump file SHA-256 and byte size;
- confirmation that `--schema-only`, `--no-owner`, and `--no-privileges` were used.

## Restore only into disposable PostgreSQL

Create a fresh local disposable PostgreSQL database/container that is not connected to Neon. Restore the schema dump there:

```sh
createdb saltwater_schema_audit
psql --set=ON_ERROR_STOP=1 --dbname=saltwater_schema_audit \
  --file=saltwater-production-schema-only.sql
```

If restore fails because an extension or role is unavailable, record the exact failure. Do not edit the source dump to conceal it and do not install production extensions or alter production roles. Resolve dependencies only in the disposable environment, or mark affected checks as not verifiable.

## Run the repository's read-only inventory assertions

From the checked-out repository:

```sh
python scripts/validate_migration_inventory.py
SALTWATER_DISPOSABLE_DATABASE_URL='postgresql://.../saltwater_schema_audit' \
  python -m pytest -q tests/database/test_migration_reconciliation_inventory.py
```

Use a local disposable DSN only. The test is designed to reject a Neon host and the production database name. It opens a read-only transaction for catalog assertions and does not apply SQL.

The current inventory test checks the explicit object, column, constraint, index, and trigger assertions encoded in the JSON inventory. It does not yet compare every function body, view definition, policy, grant, owner, sequence property, extension, or data invariant. Those must not be reported as verified by this run.

## Report format

For each explicit assertion, report one of:

- `present`: the expected catalog object/attribute exists;
- `absent`: the expected catalog object/attribute does not exist;
- `different_definition`: the object exists but its definition differs from the repository migration expectation (requires a definition-specific comparison);
- `not_verifiable`: restore/dependency/privilege or parser limitations prevent a reliable result.

For each migration, retain the inventory's original status and add the snapshot observation separately. Do not overwrite the historical status or infer applied migration versions from object presence.

For the known 0072/0102 historical identity conflict, compare the production ledger row and the actual live function definition independently. Never rewrite the old ledger row or replay a migration to make the version numbers appear continuous.

For migration 0117, verify the old cap trigger/function, replacement accounting trigger/function, counter constraints, and world configuration constraints in the restored schema. Do not apply 0117 to production as part of reconciliation.

## Acceptance criteria

A reconciliation is complete only when:
1. the snapshot provenance and SHA-256 are recorded;
2. restore succeeds in a disposable environment;
3. the static inventory validator passes;
4. all encoded catalog assertions have a recorded result;
5. definition-sensitive conflicts have dedicated comparisons;
6. every skipped or unsupported check is listed as `not_verifiable`;
7. the report explicitly states that production was not changed.

A schema-only snapshot does not contain production table data. It therefore cannot verify row counts, migration backfill outcomes, population totals, or data-level invariants. Those require separate, narrowly scoped read-only queries and must be reported separately.
