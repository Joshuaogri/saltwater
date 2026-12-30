# BP03 dwelling readiness evidence contract

**Status:** design record; no dwelling records or database rows changed.

## Purpose

BP03's opening 9,000 resident-to-dwelling allocation is accepted as a unique candidate mapping. The separate occupancy-capacity assessment is not a habitability certificate. It must not turn generated design details into observed real-world conditions.

## Findings from the current source

The canonical source is `SW-PROPERTY-WORLD-V1`.

- The property-world summary reports 31,785 residential dwelling units and 55,558 household-eligible dwelling units.
- The unit generator currently writes `unit_condition` from the fictional design vocabulary `good`, `fair`, `recently_refurbished`, and `serviceable`.
- It writes `occupancy_state: unassigned` and an empty `occupant_person_ids` array.
- The current allocation builder consumes explicit unit-level `availability_status`, `suitability_state`, and `fitout_state` values; selected allocation records carry those values plus readiness provenance.
- `unassigned` means no occupant allocation has been recorded. It must not be silently reinterpreted as vacant, available to let, or ready for immediate occupation.
- Generated `unit_condition` is fictional opening-world canon, not a physical inspection or independent habitability observation.

## Unit-level readiness fields and provenance

Add these as explicit generated fictional-canon fields to the property-world unit record, preserving their provenance:

| Field | Required meaning |
|---|---|
| `availability_status` | `available`, `occupied`, `reserved`, `under_maintenance`, or `not_available` |
| `suitability_state` | `suitable`, `restricted`, `unsuitable`, or `not_assessed` |
| `fitout_state` | `complete`, `partial`, `incomplete`, or `not_assessed` |
| `readiness_effective_from_tick` | Simulation tick at which the generated readiness state takes effect |
| `readiness_source_ref` | Stable reference to the generator and source unit |
| `readiness_evidence_class` | `generated_fictional_canon`; never `observation` or `source_documented` |

The source generator must assign these values deterministically from stable unit IDs. `runtime/opening_resident_dwelling_allocation.py` now selects only active dwelling units whose explicit values are `available`, `suitable`, and `complete`, and includes the readiness fields in the selected allocation. Its acceptance tests verify these gates and the source hashes.

## Capacity assessment rules

1. Keep floor-area scenarios labelled illustrative; they are not statutory standards or household-size evidence.
2. Count a unit as readiness-qualified only when availability is `available`, suitability is `suitable`, and fit-out is `complete`.
3. Exclude occupied, reserved, under-maintenance, not-available, restricted, unsuitable, partial, incomplete, and not-assessed units from verified-ready capacity.
4. Report each unknown or excluded state separately by neighbourhood.
5. Report the number of the selected 9,000 allocation units that pass all three readiness gates. If fewer than 9,000 pass, do not claim the opening allocation is fully ready; regenerate/reallocate candidates from the eligible inventory or record the shortfall.
6. Preserve a separate statement that actual household composition and infrastructure capacity remain unverified unless independently modelled and evidenced.

## Acceptance requirements

- Deterministic output for identical source inputs.
- Every unit has the six readiness/provenance fields above.
- All readiness values are from the controlled vocabularies.
- Generated fictional-canon provenance is explicit.
- The 9,000 allocations remain unique and each selected unit passes the readiness gates.
- Neighbourhood-level counts reconcile to the 9,000 selected units and to the full eligible dwelling inventory.
- Tests prove unknown or ineligible states cannot be counted as ready.
- Read-only assessment and disposable PostgreSQL validation only; no production Neon write or import is implied or authorised.

## Current production reconciliation — 2026-12-30

The default production branch already contains 9,000 current BP03 permanent residences. Their source provenance identifies the archived `SW-PROPERTY-WORLD-V1` payload by SHA-256 `426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49` and the applied allocation manifest by SHA-256 `22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1`.

The checked-in `main` allocation summary represents a newer/different source release, not the release already materialised in production. The production residence rows match the older property-world SHA `426e62cbf112f2d5db8b7e3d67d4faf3e85a61e6d8695dc9a83484aa184c1d49` and allocation manifest `22fe2c5a90d87f831ce75f04ac196c6c5fdb03e475c9da12fa86a526cd7506f1`; current `main` uses property-world SHA `abfe87ae984cd5b03601684eb303fd97c2fb132335c69c9e13f20f33fa0ffdea` and allocation manifest `0b55ed563852e2f8407fff4bcad4d43d353e90ac3db952ee4dd88b923e9bb8a1`. Both source summaries report 10,893 readiness-qualified units, but matching totals do not prove row-level identity equivalence. Keep the production residence release pinned; use its exact archived source for identity projection or perform a complete cross-release reconciliation first.

The 9,000 current residences refer to 9,000 distinct units across 116 properties, 456 buildings, 4,730 premises and 116 BP04 address identities. Those BP04 source IDs are not yet backed by typed operational BP04 rows on default production; the relevant BP04 identity tables are empty. The separate live runtime branch has neither BP04 schema/archive nor BP03 current-residence table. See [BP04/BP03 property and household preflight](BP04-BP03-property-household-preflight-2026-12-30.md).

Household membership remains a separate missing capability: no household tables exist in the current production `sw_people` schema, and the one-person-per-dwelling allocation is not a household-composition source. Do not infer one household per person or import household rows until BP03 has a current-ledger household schema and a separately sourced, provenance-bearing composition dataset.

## Current decision

Do not use `occupancy_state: unassigned` as an availability shortcut. Keep the explicit readiness gates in the allocation builder. Reconcile the current `main` candidate release against the older production release before any seed or identity projection; do not overwrite the 9,000 existing residences. Preserve the already materialised 9,000 production residences; do not re-import them. Household composition and actual occupancy remain unverified.
