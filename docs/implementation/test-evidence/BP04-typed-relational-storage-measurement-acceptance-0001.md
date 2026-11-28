# BP04 typed-relational storage measurement acceptance

**Date:** 2026-11-28  
**Workflow:** [BP04 typed import acceptance — disposable PostgreSQL 16/18, run 46184145127](https://github.com/Joshuaogri/saltwater/actions/runs/46184145127)  
**Result:** PASS on PostgreSQL 16 and PostgreSQL 18.

## Measured scope

- 14 canonical BP04 datasets
- 109 source collections
- 1,978,514 source rows
- Full 113-table typed-relational schema, including shared identity references, indexes and event/history relations
- 29,758,780 compressed archive bytes
- Database and per-relation storage measured before and after an idempotent repeat import
- Row insert/update/delete statistics compared before and after the repeat import

## Results

| Measure | PostgreSQL 16 | PostgreSQL 18 |
|---|---:|---:|
| Database size after typed import | 632,970,263 bytes | 633,632,447 bytes |
| Database-size delta after exact repeat import | 1,171,456 bytes | 1,163,264 bytes |
| Maintenance-growth allowance | 2,097,152 bytes | 2,097,152 bytes |
| Result | Within allowance | Within allowance |

The repeat import preserved row-level insert/update/delete statistics. Relation sizes were captured using `pg_total_relation_size`, which includes table and index storage. The database-level repeat-import growth stayed below the 2 MiB allowance on both PostgreSQL versions.

## Acceptance decision

The existing 113-table typed-import workload provides a measured storage baseline across the canonical property/business datasets, shared references, indexes and event/history relations. The full source inventory is loaded rather than a small synthetic sample, and the repeat-import comparison demonstrates stable row state and bounded storage growth. This is sufficient for BP04's practical storage acceptance; a separate artificial high-entropy stress suite is not required for this single-player NPC simulation.

This measurement used disposable PostgreSQL only. No production Neon migration, import or write was performed.
