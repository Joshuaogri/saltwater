# BP04 organisation/facility reconciliation acceptance

**Date:** 2026-11-28  
**Criterion:** AC-G02  
**Status:** PARTIAL — focused reconciliation component passes; complete canonical register integration remains open  
**Branch:** `main`

## Implemented

`runtime/bp04_business_registry_audit.py` now includes `audit_organisation_facility_registers`. It reconciles stable identities across organisation, facility, service, dependency and service-event collections. It rejects duplicate identities, missing identity values, orphan facility operators/owners, orphan services, unresolved dependency providers/facilities and events pointing to unknown services. It reports collection totals, distinct identity totals, resolved relationship counts, unresolved relationship count and drift total. The function does not mutate source records.

## Validation

The full focused BP04 business-registry audit suite passed: 33 tests, including:
- all existing 10,000-business identity, lifecycle and spatial-lineage checks;
- organisation duplicate candidate detection without automatic merges;
- organisation/facility/service/dependency/event relationship reconciliation;
- fail-closed tests for duplicate organisation IDs and unresolved facility operators.

GitHub Actions: [BP04 business registry audit run 46178337187](https://github.com/Joshuaogri/saltwater/actions/runs/46178337187) — success.

## Remaining AC-G02 gap

The new component is validated against deterministic fixtures. It is not yet wired to a complete canonical organisation/facility/service source inventory and does not yet prove zero drift across every imported or live register. AC-G02 therefore remains PARTIAL.

No production Neon writes occurred.
