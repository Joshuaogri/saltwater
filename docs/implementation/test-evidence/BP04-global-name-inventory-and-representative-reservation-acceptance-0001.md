# BP04 global name inventory and representative reservation acceptance

**Date:** 2026-11-28  
**Criterion:** AC-A04 — duplicate, placeholder and off-map entity controls  
**Workflow:** [46181712036](https://github.com/Joshuaogri/saltwater/actions/runs/46181712036)  
**Branch:** `main`  
**Result:** Focused acceptance passed.

## Source inventory audit

The workflow audited the complete BP04 source collections in memory and verified stable identifiers, named-record coverage at or above the 90% acceptance threshold, and normalized exact-name collision candidates across the audited domains.

| Domain | Source records | Named records | Coverage |
|---|---:|---:|---:|
| Property | 420 | 420 | 100% |
| Building | 1,474 | 1,474 | 100% |
| Premises | 27,730 | 27,730 | 100% |
| Organisation | 824 | 824 | 100% |

No normalized exact-name duplicate candidates were found across these four audited source domains. Source records were not modified.

## Disposable PostgreSQL integration

The workflow applied the naming and BP04 proposals to disposable PostgreSQL, then reserved representative canonical property, building, premises and organisation names. It verified reservation counts, idempotent replay, searchability, and rejection of exact and near-duplicate cross-domain names against the business namespace.

The near-duplicate fixture was measured above the configured 90% trigram-similarity threshold. The final focused workflow completed successfully.

The separate 20,000-business-name reservation acceptance remains evidenced by earlier successful business-reservation runs, including [46168320377](https://github.com/Joshuaogri/saltwater/actions/runs/46168320377).

## Scope and remaining gap

This acceptance avoids full-volume property/organisation materialisation in PostgreSQL. It audits the complete BP04 property, building, premises and organisation source collections and tests the live reservation mechanism with representative rows.

**AC-A04 remains PARTIAL.** The remaining requirement is a complete adopted-canonical-name reconciliation across every SW-UNS-001 namespace/domain, not merely the four BP04 source domains and the tested business/organisation conflict path. Full-volume database materialisation is deferred as a performance test, not represented as passed.

No production Neon writes, migrations or seeds were performed.
