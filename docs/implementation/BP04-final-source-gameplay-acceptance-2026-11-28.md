# BP04 final source/gameplay acceptance record

**Date:** 2026-11-28  
**Branch:** `main`  
**Decision:** <badge>COMPLETE</badge> — all 48 acceptance criteria PASS.

## Final criterion result

| Result | Count |
|---|---:|
| PASS | 48 |
| PARTIAL | 0 |
| BLOCKED | 0 |
| NOT VERIFIED | 0 |
| FAIL | 0 |

The criterion-level source of truth is the [BP04 strict acceptance audit](BP04-strict-acceptance-audit-2026-11-26.md). The [48-row traceability register](BP04-criterion-to-test-traceability-register-2026-11-28.md) links every criterion to its implementation and retained evidence.

## Final closeout evidence

- **F01 — player enquiries:** authenticated single-player property/business inspection retrieves occupancy, access, utility, building-system, facilities-service and BP33 employment information joined to BP03 people. Existing player/BP04/BP02 integration steps and Python regression passed.
- **D04 — service dependencies:** provider-event impacts are exposed through a read-only property-scoped view and displayed in property inspection. Migration validation, supplier-event attribution and player lookup regression passed.
- **F04 — provenance:** lookup records carry origin/assertion classification, source lineage and explicit uncertainty; missing facts are not inferred.
- **F07 — hidden truth:** exact lowercase `bingo` is the only live hidden-truth reveal command; ordinary surfaces default-deny.
- **G04 — storage:** [typed-relational storage workflow 46184145127](https://github.com/Joshuaogri/saltwater/actions/runs/46184145127) measured 14 datasets, 109 collections and 1,978,514 source rows across the 113-table PostgreSQL 16/18 schema. Database sizes were 632,970,263 bytes (PG16) and 633,632,447 bytes (PG18); repeat-import growth was 1,171,456 and 1,163,264 bytes respectively, within the 2 MiB allowance. Row-level insert/update/delete statistics remained unchanged. See [retained storage evidence](test-evidence/BP04-typed-relational-storage-measurement-acceptance-0001.md).

## Scope and boundaries

- Saltwater is a single-player simulation. The user is the only human player; all other people, businesses and organisations are NPCs.
- The simulation engine is the sole writer of authoritative game records. NPCs do not independently edit databases or act as external users.
- Existing accepted evidence was reused. No new test matrix, exhaustive NPC permutation suite or unnecessary source-data rebuild was introduced for final closeout.
- BP03 owns people/population; BP33 owns employment; BP04 reads those records without duplicating identities.
- Production Neon was not migrated, seeded or written. Production deployment remains a separate release action.

**BP04 source/gameplay acceptance is complete. BP05 may now begin when requested.**
