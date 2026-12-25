# BP09 historical implementation source archive

**Recovery date:** 2026-12-25  
**Source commit:** `05be3c26d0a2edfd14a63d7fc82123aca48ab023`  
**Source tree:** `21400a772d1dbc5fc50b7d9503561e96dbea1fe8`  
**Historical completion record:** `2414c0800bd0bcec2c6fbbd66c5a2b476f60c13e`  
**Historical disposable run:** [47589673737](https://github.com/Joshuaogri/saltwater/actions/runs/47589673737) — 69 steps passed, 0 failed.  
**Historical fast-feedback run:** [47589673755](https://github.com/Joshuaogri/saltwater/actions/runs/47589673755) — six jobs passed.

This directory preserves the exact Git blob objects from the historical completed BP09 package. It is a source-recovery archive, not an executable migration chain.

## Contents

- `proposals/`: historical BP09 resource lifecycle SQL (including original proposal numbering).
- `cross-blueprint-migrations/`: historical BP38 event-subject extension required by that older package.
- `acceptance-tests/`: historical BP09 schema, reservation, occurrence and cross-blueprint acceptance sources.
- `runtime/`: historical BP09 resource and occurrence runtime adapters.
- `docs/`: the historical BP09 implementation reconciliation record.

**Archived files:** 47

## Execution boundary

The archive is retained for provenance, recovery and semantic comparison. Do not apply these proposal files to the current fresh-schema baseline or treat their old proposal numbers as current migrations. The fresh-schema owner chain must be newly authored under `db/domain-migrations/bp09/0001_...`, with a BP09-owned migration runner/ledger, current BP05/BP06/BP08/BP12/BP30/BP37/BP38/BP42 interfaces, and disposable-only validation.

No SQL in this archive has been applied to Neon by this recovery operation. No production data, resource catalogue, asset, stock, person, property or facility has been seeded.
