# BP04 business and organisation operations — acceptance passed

**Date:** 2026-11-28  
**Blueprint:** BP04 — Built World, Property, Businesses and Organisations  
**Result:** PASS for the implemented business/facility operational-state slice  
**Workflow:** [BP04 canonical property stack — PostgreSQL 16/18](https://github.com/Joshuaogri/saltwater/actions/runs/46149069870)

## Cross-version execution

The full disposable property-stack workflow completed successfully on both PostgreSQL 16 and PostgreSQL 18. On each version, all three operational acceptance steps passed:

1. Organisation, facility, healthcare, transport and essential-service dependency interfaces.
2. Actual service availability, capacity, timetable references and temporary-closure separation.
3. Business declared schedules versus actual opening, temporary closure, restoration and capacity changes.

The SQL acceptance suites are:
- `tests/pkg001/bp04_facility_health_transport_acceptance.sql`
- `tests/pkg001/bp04_facility_operational_state_acceptance.sql`
- `tests/pkg001/bp04_business_operational_state_acceptance.sql`

The business operational-state suite covers seven sectors. It proves that a planned schedule does not itself establish actual opening, that an explicit NPC closure changes observed operational state, that restoration and capacity events are represented, invalid event payloads are rejected, and the event history is append-only.

The facility suite covers seven facility classes and their services. It proves declared availability and schedules are not mistaken for live observation, and tests disruption/closure, restoration, capacity and immutable service-event history. The organisation/facility interface suite verifies distinct owners and operators, healthcare metadata boundaries, BP02 route/stop and BP37 timetable references, and recorded essential-service dependencies.

## Acceptance boundary

This completes the implemented business and facility operational-state foundation for BP04. It does **not** by itself close the separate strict-audit criteria for public-authority separation, provider-disruption propagation to every dependent facility, stock ledger reconciliation, supplier causal-event linkage, full material-change attribution, or end-to-end staff attendance. Those remain individually tracked in the 48-criterion BP04 audit.

All tests ran against disposable PostgreSQL 16/18. No production Neon migration, import or write occurred.
