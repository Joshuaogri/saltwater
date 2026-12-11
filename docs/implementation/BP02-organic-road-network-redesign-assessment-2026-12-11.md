# BP02 Organic Road-Network Redesign Assessment — 2026-12-11

**Project:** Saltwater  
**Scope:** BP02 road geometry and map presentation  
**Status:** Assessment recorded; canonical V1 geometry unchanged  
**Authority:** Existing approved fictional geography dataset `SW-GEO-V1`

## Verified baseline

The approved source file `data/geography/saltwater-geography-v1.json` contains:

- 367 canonical junction nodes.
- 685 road/bridge segments.
- 42 named roads.
- 5 named routes.
- One connected graph component containing all 367 nodes.
- No isolated nodes; all 685 segments reference valid endpoints.
- 482 local-street segments, 84 district-connector segments, 117 primary-arterial segments and 2 bridge segments.
- 683 ordinary segments currently use two-point straight geometry; the two bridges use five-point geometry.
- Node degrees: 10 degree-2 nodes, 78 degree-3 nodes and 279 degree-4 nodes.

The graph is already topologically connected. The principal reason it reads visually as a rigid grid is the regular 500-metre orthogonal lattice and the predominance of straight two-point segments. A topology rebuild is not needed to solve that presentation problem.

## Redesign direction

Prepare an isolated, reviewable organic-geometry candidate while retaining the released V1 file as the untouched baseline.

1. Preserve every existing road, segment, junction and route ID.
2. Preserve each segment's `from_node_id` and `to_node_id`; connected segments must meet at the exact same canonical junction coordinate.
3. Retain the five existing route memberships and the two designated harbour bridge crossings.
4. Replace the rigid visual rhythm with gently varied street alignments, curved local streets, diagonal district connectors, and a small number of strong arterial corridors. District centres should feel distinct rather than like identical grid cells.
5. Keep every candidate coordinate within the fictional city boundary and respect recorded water crossings; do not create new bridge or water-crossing claims by visual inference.
6. Recalculate segment geometry lengths whenever geometry changes. Never retain stale `length_m` values after adding curve points or moving junctions.
7. Preserve district, neighbourhood, property, address and access-point identities. Any changed spatial relationship must be explicitly reconciled rather than silently inherited.
8. Generate the map from the candidate geography so the displayed roads and the route graph describe the same geometry.

## Acceptance gates for a future candidate

- Exactly one connected graph component.
- All 367 existing node IDs retained and incident to at least one segment.
- All 685 existing segment IDs retained with valid endpoint references.
- All route node/segment sequences remain contiguous.
- Every segment geometry begins and ends at its referenced node coordinates.
- Measured polyline length agrees with `length_m` within the geometry auditor's 0.01-metre tolerance.
- All road geometry remains inside the city-state boundary, with water crossings limited to the approved bridges.
- No accidental duplicate or zero-length segments.
- Road names, stable IDs and BP02-to-BP04 references remain intact.
- Candidate review and acceptance are separate from production release.

## Safety and release boundary

This assessment does not edit `SW-GEO-V1`, does not alter the approved BP02 release, does not create a new operational release, and does not write to Neon. A future candidate must pass the geometry and BP02 acceptance suites before any request to replace the released geography is considered.
