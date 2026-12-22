# BP04 AC-B06 historical incident-location immutability acceptance

**Date:** 2026-11-28  
**Criterion result:** PASS — targeted BP12 incident acceptance step completed successfully in disposable PostgreSQL.

## Reproducible execution

The test is in `tests/pkg001/incident_management_acceptance.sql`. It ran in the `Verify BP12 incident schema and runtime boundary` step of [PKG-001 disposable PostgreSQL workflow 46176507394](https://github.com/Joshuaogri/saltwater/actions/runs/46176507394). GitHub reports that targeted step as completed successfully. The overall workflow remains in progress on a later, unrelated 20,000-name reservation step; that does not change the completed incident acceptance step result.

## Assertions

- A second incident-location reference is inserted idempotently and the expected location count is preserved.
- Updating the original incident-location row is rejected with the append-only guard message.
- Deleting the original incident-location row is rejected with the same guard.
- The history reader still returns the original raw description, canonical location reference and address source reference after both rejected mutation attempts.

The test proves that a later building/premises change cannot rewrite the already-recorded incident location through update/delete of the historical location record. This is disposable database evidence; no production Neon writes occurred.
