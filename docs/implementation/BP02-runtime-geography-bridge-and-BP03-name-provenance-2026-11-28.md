# BP02 runtime geography bridge and person-name provenance — 2026-11-28

## Source change

Migration `0056_bp02_runtime_geography_and_person_name_provenance.sql` has been authored on `main`.

- Source size: **18,502 bytes / 0.019 MB**.
- Git blob SHA: `3b0b8c2bde76ed178c1af02347ff1be14695c964`.
- This is a Git blob identifier, not the migration's SHA-256 checksum.
- No production migration has been applied.

## BP02 live source inventory used to design the bridge

Read-only inspection of the current production snapshot returned:

| BP02 source table | Rows |
|---|---:|
| `bp02_district` | 8 |
| `bp02_neighbourhood` | 24 |
| `bp02_parcel` | 420 |
| `bp02_road` | 42 |
| `bp02_node` | 367 |
| `bp02_segment` | 685 |
| `bp02_address` | 420 |
| `bp02_access_point` | 2,948 |
| **Total bridge candidates** | **4,914** |

The following live parent-reference checks returned zero unresolved references:
- neighbourhood → district
- parcel → neighbourhood
- segment → road
- address → parcel

District, neighbourhood and road canonical display names had no duplicate lower-case values in the inspected source snapshot.

## What migration 0056 does

1. Adds `sw_runtime.bp02_identity_map`, a typed, composite-key crosswalk from the eight BP02 source tables to stable `sw_geo.entity.spatial_id` values. It is placed in `sw_runtime` so the authoritative migration runner's schema fingerprint includes it; BP02's independent `sw_geo` migration ledger remains untouched.
2. Creates runtime geography identities and version-1 records for the 4,914 BP02 source rows. District/neighbourhood/parcel/address and road/segment parent relationships are resolved into the same runtime identity graph. It does not modify the original BP02 source rows.
3. Adds `sw_runtime.resolve_bp02_location('bp02:<table>:<source_id>')` and guards person routine and movement writes so their location references must resolve to the BP02 crosswalk. Opaque, unvalidated free-form location references are no longer accepted by those writers.
4. Replaces the person-name insert-trigger approach. The trigger no longer creates a generic `domain-trigger` reservation on person insertion. The controlled BP03 `create_person` path continues to reserve the name with its explicit actor/source/reason; accepted police recruitment now reserves the name from the appointment event's actual authorising principal and appointment source.
5. Requires explicit actor and reason context for later canonical person-name changes. It also replaces geography name synchronization so actor/reason provenance is explicit; the bridge import itself uses the recorded migration actor and per-row BP02 source reference.
6. Fails closed if the runtime is not exactly one stopped singleton at tick zero, if routine/movement history already exists, if prerequisites are absent, if parent references cannot be resolved, or if the expected bridge count does not match.

## Static source checks

The authored migration has one outer BEGIN/COMMIT pair; all ten tagged dollar-quote blocks are balanced. Static inspection confirms the typed bridge, parent-integrity guard, location resolver, routine/movement guards, explicit recruitment principal provenance and removal of the generic person-insert trigger.

**Not verified:** PostgreSQL execution, trigger execution, name-registry collision behaviour, concurrency, import performance, and measured database growth. No disposable PostgreSQL 18 environment was run for this step. These are required before production approval.

## Storage accounting

Previous migration source 0040–0055: **258,443 bytes / 0.258 MB**.
Migration 0056: **15,998 bytes / 0.016 MB**.
Updated migrations 0040–0056: **274,441 bytes / 0.274 MB**.
Accepted BP03 compressed source data: **511,826 bytes / 0.512 MB**.
Combined migration + BP03 data source package: **788,898 bytes / 0.789 MB**.

The 4,914 geography bridge rows are derived from already-present BP02 production rows; they are not an additional uploaded data package. Actual database growth from the new identities, versions, indexes and name reservations is **unmeasured**. Production upload remains **0 MB**.

## Remaining release blockers

- The BP04-labelled production workflow still invokes the all-pending migration runner and would attempt 0003–0056 from the current live ledger. No BP03-only range is enforced.
- The BP03 relational population/residence/household importer is not ready.
- BP37 schedule-claim recovery remains incomplete.
- The authenticated NPC knowledge-access firewall remains incomplete.
- The new migration has not yet been executed against disposable PostgreSQL 18.

**Status: source remediation authored; BP03 remains NOT READY for production deployment or population import.** No production writes have been made.


## Final release-scope and seed-integrity hardening

Migration 0056's preflight now requires the accepted `SW-BP02-OPERATIONAL-GEOGRAPHY-V1` release record, `production_seed_approved=true`, the exact accepted counts in the manifest, and exact live row counts for the eight bridged tables. It uses the typed BP02 `parcel_source_id` relationship for address-parent mapping and the source address label as the preferred display name. A read-only cross-domain normalized-name collision query across all 4,914 proposed geography identities returned zero duplicates.

The migration runner now supports a bounded `--through-version` option. The BP04 production workflow is limited to version 0039 and checks the resulting ledger. The disposable validation workflow stages the main migrations through 0049, imports BP02 operational geography in disposable PostgreSQL, then applies 0050–0056. The first CI attempt exposed and fixed the `to_regclass`/function-resolution error in migration 0049; its preflight now uses `to_regprocedure`. The corrected PostgreSQL 18 workflow is queued, so full execution is not yet verified. No production writes have been made.


## Final migration-source and production-authority correction

The 0049 `create_person` function now forwards the transaction-local SW-UNS generation batch ID into each canonical reservation. Migration 0052's event description apostrophe is escaped correctly after disposable PostgreSQL identified the syntax error.

Migration 0056 pins the exact approved BP02 production package SHA-256 `ee250551239292e16808eb2d063d54dd290a04d001ab2127f2dd3773686ecc10` and requires `production_seed_approved=true` when the target database is `neondb`. The current repository package generated for disposable validation has approval false and digest `941fbecf5f06d0f5b321dde91d39d5fcfd38c2bacdf947f7185fda9d8daf8839`; it is not an approved production refresh package. The disposable migration test may use it because the target database is `saltwater_test`, while the production migration requires the already-installed approved live BP02 release record.

Latest migrations 0040–0056: **277,072 bytes / 0.277072 MB**. BP03 compressed data: **511,826 bytes / 0.511826 MB**. Combined source package: **788,898 bytes / 0.788898 MB**. Production upload remains **0 MB**. The latest PostgreSQL 18 validation run 46195146627 has passed the main migration stage through 0049; BP02 package/import and migration 0056 are still pending. No production writes.


## Geography naming-boundary correction — 2026-11-28

The prior disposable PostgreSQL run successfully applied migrations 0050–0055, then migration 0056 failed because SW-UNS rejected a near-duplicate geography label. The bridge was incorrectly treating structured address labels and technical parcel/node/segment/access-point identifiers as globally reserved proper names.

Migration 0056 now keeps all eight BP02 source types in the runtime identity map and version graph, but reserves SW-UNS canonical names only for named districts, neighbourhoods and roads. Structured address labels and technical IDs remain display/reference data, not proper names. For any genuine named-geography near-duplicate, the migration now reports both the candidate and conflicting registered name, rather than a generic error.

Current migration 0056 source: **18,502 bytes / 0.019 MB**, Git blob SHA `3b0b8c2bde76ed178c1af02347ff1be14695c964`. Migrations 0040–0056 total **277,072 bytes / 0.277072 MB**; BP03 compressed data remains **511,826 bytes / 0.511826 MB**; combined source package **788,898 bytes / 0.788898 MB**. Actual Neon growth remains unmeasured; production upload remains **0 MB**.

The latest disposable PostgreSQL 18 validation run is [46195729489](https://github.com/Joshuaogri/saltwater/actions/runs/46195729489), currently in progress. The preceding run passed migrations 0001–0055 and BP02 operational import, then exposed the 0056 near-duplicate issue now corrected. No production write has occurred.
