# BP04 AC-E04/E05/E06 disposable PostgreSQL acceptance evidence

**Date:** 2026-11-28  
**Status:** PASS on PostgreSQL 16 and 18.

## Reproducible run

[BP04 canonical property stack disposable PostgreSQL 16/18 workflow 46176213303](https://github.com/Joshuaogri/saltwater/actions/runs/46176213303) completed successfully on both database versions. The workflow applied the BP04 migrations to disposable databases only; no production Neon migration, import or write occurred.

## AC-E04 — tracked stock movement reconciliation

`tests/pkg001/bp04_stock_ledger_acceptance.sql` proves that a tracked item reconciles 100 received − 30 issued − 5 adjustment = 65 on hand, records all three append-only movements, and rejects movement against an item with inventory tracking disabled. The stock ledger suite passed on PostgreSQL 16 and 18.

## AC-E05 — supplier/service disruption causal references

`tests/pkg001/bp04_facility_health_transport_acceptance.sql` creates an essential-service dependency from a clinic to its utility provider and records a service disruption with a causal supplier event reference, affected dependency ID, provider organisation and dependency type. The acceptance assertion joins the event to the dependency and verifies causal/source reference consistency and affected provider/dependency identity. The facility health/transport suite passed on PostgreSQL 16 and 18.

## AC-E06 — lifecycle attribution

`tests/pkg001/bp04_lifecycle_attribution_acceptance.sql` exercises the `sw_property.append_property_lifecycle_event` writer and verifies actor, reason, source, effective tick, recorded tick and evidence class. It also verifies exact idempotent replay returns the original event and rejects a blank reason. The business operational event fixture verifies reason and evidence class are retained. The lifecycle attribution suite passed on PostgreSQL 16 and 18.

## Scope

These results establish the tested ledger, causal-event linkage and lifecycle-writer acceptance. They do not claim that every future supplier class or every possible business/property event type has a bespoke fixture; the writer and event schema provide the common attributed event path.
