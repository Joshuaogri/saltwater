# BP03 dwelling readiness evidence contract

**Status:** design record; no dwelling records or database rows changed.

## Purpose

BP03's opening 9,000 resident-to-dwelling allocation is accepted as a unique candidate mapping. The separate occupancy-capacity assessment is not a habitability certificate. It must not turn generated design details into observed real-world conditions.

## Findings from the current source

The canonical source is `SW-PROPERTY-WORLD-V1`.

- The property-world summary reports 31,785 residential dwelling units and 55,558 household-eligible dwelling units.
- The unit generator currently writes `unit_condition` from the fictional design vocabulary `good`, `fair`, `recently_refurbished`, and `serviceable`.
- It writes `occupancy_state: unassigned` and an empty `occupant_person_ids` array.
- It does not currently write explicit unit-level `availability_status`, `suitability_state`, or `fitout_state` fields.
- `unassigned` means no occupant allocation has been recorded. It must not be silently reinterpreted as vacant, available to let, or ready for immediate occupation.
- Generated `unit_condition` is fictional opening-world canon, not a physical inspection or independent habitability observation.

## Required unit-level readiness fields

Add these as explicit generated fictional-canon fields to the property-world unit record, preserving their provenance:

| Field | Required meaning |
|---|---|
| `availability_status` | `available`, `occupied`, `reserved`, `under_maintenance`, or `not_available` |
| `suitability_state` | `suitable`, `restricted`, `unsuitable`, or `not_assessed` |
| `fitout_state` | `complete`, `partial`, `incomplete`, or `not_assessed` |
| `readiness_effective_from_tick` | Simulation tick at which the generated readiness state takes effect |
| `readiness_source_ref` | Stable reference to the generator and source unit |
| `readiness_evidence_class` | `generated_fictional_canon`; never `observation` or `source_documented` |

The generator must assign these values deterministically from stable unit IDs. The selected opening allocation must be re-evaluated against the resulting statuses; it must not force an unavailable, restricted, unsuitable, or incomplete unit into the 9,000-person allocation.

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

## Current decision

Do not use `occupancy_state: unassigned` as an availability shortcut. Implement the readiness fields in the canonical property-world generator first, then update the resident allocation and capacity assessment to consume them. Keep the current BP03 importer and its passing disposable acceptance evidence unchanged until the readiness dataset is regenerated and cross-checked.
