# BP04 AC-G02 business/property registry drift reconciliation evidence

**Date:** 2026-11-28  
**Targeted result:** PASS — 28 business-registry audit tests passed.

[BP04 business registry audit workflow 46177114882](https://github.com/Joshuaogri/saltwater/actions/runs/46177114882) completed successfully with 28 tests. New tests verify:

- business, establishment and business-unit-link totals equal their distinct identity counts;
- lifecycle summary, orphan establishment/link and current-occupancy drift counters all reconcile to zero;
- canonical property-world register counts are exposed for properties, addresses, buildings, premises and units, alongside BP02 district/neighbourhood counts;
- resolved business-primary-address and establishment-to-property/building/premises/unit/address relationship totals are reported;
- unresolved relationship count and drift count are zero for the accepted 10,000-business dataset.

The business/property reconciliation component passes. AC-G02 remains PARTIAL because organisation/facility and broader cross-register reconciliation are not yet covered by this single report.
