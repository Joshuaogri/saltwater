# BP04 off-map organisation containment — acceptance passed

**Date:** 2026-11-28  
**Criterion:** AC-D05 — off-map organisations cannot create external playable geography or population  
**Test:** `tests/pkg001/bp04_off_map_organisation_containment_acceptance.sql`  
**Workflow:** [BP04 canonical property stack — disposable PostgreSQL 16/18](https://github.com/Joshuaogri/saltwater/actions/runs/46174789209)

The dedicated SQL acceptance step passed on both PostgreSQL 16 and PostgreSQL 18. It records baseline row counts for every base table in the canonical BP02 `sw_geo` and BP03 `sw_people` schemas, inserts an off-map NPC external-supplier organisation reference in BP04, and verifies that no geography or person/population table changed. The external organisation remains a local simulation reference with no registered Saltwater city address.

The test demonstrates that an off-map supplier/provider reference does not materialise a second playable geography or population. It rolls back the fixture and runs only against disposable PostgreSQL. No production Neon migration, import or write occurred. AC-D05 is PASS for the current BP04 organisation-reference boundary.
