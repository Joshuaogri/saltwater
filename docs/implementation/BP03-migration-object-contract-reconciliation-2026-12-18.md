# BP03 migration object-contract reconciliation — 2026-12-18

## Scope and safety

Read-only comparison of the active production game-runtime branch's live object catalogue against BP03 migration source contracts in `main`. No production writes were performed. This is a partial, object-level reconciliation, not a complete semantic audit of every function body, grant, dependency, and migration checksum.

## Verified live BP03 contracts

| Migration | Source contract | Live evidence | Assessment |
|---|---|---|---|
| 0049 | Population qualification union and canonical person service | Person, population state/counter, qualification history and qualification writer exist; all 9,003 people have population state; current counter is 9,003 | Core objects present; full source-definition comparison remains |
| 0050 | Legacy person residence and residence history with writer | Both legacy tables exist; 9,000 current residence rows and 9,000 history rows; writer exists | Core objects present; full source-definition comparison remains |
| 0051 | BP04/BP02 address link, household, household member and household history | All four relations absent | Not installed |
| 0052 | Simulation state, simulation history, permanent relevance promotion, detail-tier writer | All three relations and writer exist | Core objects present; full source-definition comparison remains |
| 0053 | Person routines, movement events and writers | Both relations and both writers exist | Core objects present; full source-definition comparison remains |
| 0054 | Person knowledge item and sourced knowledge writer | Relation and writer absent | Not installed |
| 0055 | Person attribute claims and sourced claim writer | Relation and writer absent | Not installed |
| 0056 | BP02 runtime identity map and geography/name provenance bridge | Identity map exists with exactly 4,914 rows: 8 districts, 24 neighbourhoods, 420 parcels, 42 roads, 367 nodes, 685 segments, 420 addresses and 2,948 access points | Expected row counts match; full definitions and provenance-trigger comparison remain |

## Definition-level discrepancy found

The live catalogue shows:

- `sw_people.person_name_registry_sync` is an `AFTER INSERT OR UPDATE OF given_name, middle_name, family_name` trigger invoking `sw_names.sync_person_name()`.
- The source of migration 0056 explicitly drops that trigger and recreates it as `AFTER UPDATE OF given_name, middle_name, family_name` only. The source also documents that person creation registers names through the controlled, provenance-aware `create_person` path rather than an automatic insert trigger.
- The live `sw_names.sync_person_name()` definition declares older implementation variables (`v_new_id`, `v_old_id`) not present in the 0056 source definition.
- The live `sw_names.sync_geography_name()` definition likewise declares an older implementation shape than the final function body in migration 0056.

This is a confirmed difference between the live definitions and migration 0056 source. The cause is not yet established: a later migration may intentionally have changed these objects, or production may contain partial/older application of 0056. Do not alter either function or trigger until all later migration sources and the live migration provenance are reconciled. In particular, do not simply replay 0056: its preflight requires a stopped tick-zero runtime, while production is running at tick 56.

Other inspected controlled writer functions (canonical person creation, population qualification, residence assignment/end, detail-tier changes, routines, movement and BP02 location resolution) exist with SECURITY DEFINER and pinned search paths. This is a positive safety signal, not proof their full bodies exactly match source. Their complete semantic comparison and the table/sequence grant audit remain open.

## Important migration-order finding

Migration 0056's source preflight explicitly requires a stopped runtime at world tick zero. Production is already running with a player present at tick 56. Therefore migration 0056 must not be replayed against production. Its 4,914-row identity map is already present, but that fact alone does not prove every 0056 function, trigger, grant and data-provenance step matches the source.

Likewise, do not replay 0050, 0052 or 0053 merely because their principal objects exist. Their exact function definitions, security modes, grants, triggers, constraints and indexes still need semantic comparison. Migration 0051, 0054 and 0055 are clearly absent by their principal relations and writer functions.

## Population ceiling

Migration 0117 is not installed in production. The old population counter check constraint remains at 10,000 and the old population-cap trigger/function remain. The clean BP03 namespace migration 0118 is also not installed in production.

## Migration ledger

The live ledger remains eight entries: 1, 2, 40, 41, 42, 43, 44 and historical 102. Preserve historical version 102 as the old player-command-authorisation migration alias. Do not rewrite it, stamp guessed entries, or replay current migration 0111.

## Next safe steps

1. Trace the live name-trigger/function divergence through all later migration sources and determine the intended final definition.
2. Compare complete definitions and grants for the already-present 0049, 0050, 0052, 0053 and 0056 objects against source.
3. Review missing 0051, 0054 and 0055 as forward-only additions, including whether their preflights and dependencies can be satisfied on a live tick-56 world.
4. Keep 0117/0118 on isolated validation until a reviewed production change plan exists.
5. Preserve the current 9,003 people, 9,000 residences and tick-56 runtime. No production import or migration is authorised by this report.
