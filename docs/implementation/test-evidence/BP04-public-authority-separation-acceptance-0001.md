# BP04 public-authority separation — acceptance passed

**Date:** 2026-11-28  
**Criterion:** AC-D02 — public authority is not inferred from an organisation record  
**Test:** `tests/pkg001/bp04_public_authority_separation_acceptance.sql`  
**Workflow:** [BP04 canonical property stack — disposable PostgreSQL 16/18](https://github.com/Joshuaogri/saltwater/actions/runs/46174481704)

The dedicated SQL acceptance step completed successfully on both PostgreSQL 16 and PostgreSQL 18 in the workflow run. The test inserts an organisation whose `organisation_type` is deliberately `public_authority`, then verifies that the BP04 organisation identity schema contains no authority-bearing columns and that no public-authority register exists to grant or derive public powers from that organisation row.

This is an explicit fail-closed boundary: an organisation label is not a mandate, jurisdiction, grant, enforcement power or authority scope. If public authority is added in a later implementation, it must be modelled as a separate explicitly granted and scoped record with stable identity and grant provenance; this acceptance will force the separation contract to be revisited if the schema changes.

The test runs inside the disposable PostgreSQL property-stack workflow and rolls back its fixture. It does not alter production data or Neon. AC-D02 is therefore PASS for the current BP04 implementation.
