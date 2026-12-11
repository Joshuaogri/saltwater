# BP02 Gameplay Enhancement — City Explorer, Road Navigation and Property Explorer

**Status:** Approved feature direction; implementation not yet evidenced  
**Target:** Extend the existing Saltwater map and player interface without reopening BP02's verified completion  
**Branch:** main  
**Data policy:** Reuse accepted BP02 geography and existing BP04 property lookup. No new geography identities, duplicate property register, production Neon writes, migrations, or live game-state changes are authorised by this scope.

## 1. Objective

Turn the existing read-only Saltwater Master City Atlas into a useful player-facing geography workspace through three connected capabilities:

1. **City Explorer** — search and explore the existing city atlas, districts, neighbourhoods, roads, landmarks and canonical spatial references.
2. **Road Navigation** — choose a known origin and destination, calculate a route over the accepted BP02 road graph, inspect ordered junction/road legs, and later support movement through the city.
3. **Property Explorer** — search and inspect the existing 420 canonical gameplay property/address identities and their linked BP04 buildings, premises and businesses.

These are gameplay/interface enhancements. They do not change the BP02 completion record or its 37/37 accepted baseline.

## 2. Ownership boundaries

| Capability | Owner | Reuse / boundary |
|---|---|---|
| City geometry, districts, neighbourhoods, parcels, addresses, roads, junctions, landmarks and graph topology | BP02 | Existing accepted source and stable IDs remain authoritative. |
| Map presentation, search controls, route display and player navigation screens | BP40 | UI only; no second geographic source. |
| Property/building/premises/unit/business records and lookup | BP04 | Reuse existing read-only BP04 lookup; do not create a browser-side property database. |
| Police patrol routing and operational deployment | BP10/BP11 | Existing patrol route planner is not automatically the player's civilian/ordinary travel service. |
| In-game movement, authoritative position, event chronology and simulation ticks | BP35/BP37 and relevant operational owners | Must be integrated explicitly; browser scrolling or route preview is not movement. |
| Persistence and recovery | BP38/BP39 | No new persistence implementation in this enhancement slice. |

## 3. Feature requirements

### 3.1 City Explorer

- Reuse website/assets/saltwater-master-map-v2-atlas.svg and its existing map legend.
- Provide a searchable city index for the eight districts, 24 neighbourhoods, named roads, landmarks and displayed property/building references where the atlas supplies them.
- Selecting a result focuses the existing atlas; it must not create or move geometry.
- Keep the atlas readable on desktop and mobile, with existing zoom controls and a clear reset.
- Show source/version and fictional-grid limitations.
- Search results must preserve ambiguity; never guess a location when multiple records match.
- The existing atlas is a visual reference. Stable source IDs and accepted geography remain authoritative.

### 3.2 Road Navigation

- Use the accepted BP02 road graph and its stable node/segment IDs; do not trace routes from the decorative map image.
- Support a selected origin and destination that resolve to valid network nodes. Prefer exact, authorised access-point-to-road-node mappings; do not invent entrances.
- Calculate a deterministic feasible route respecting direction, travel mode and access restrictions.
- Present ordered road/junction legs, total distance where source lengths are available, graph version and route limitations.
- If the graph, endpoint mapping, route profile or source data is unavailable, fail clearly. Do not draw a guessed route or invent distance/ETA.
- Do not claim real-time traffic, calibrated civil-time ETA, live closures or physical access verification.
- A route preview is not travel. Actual driving/walking, position changes, elapsed simulation time, interruption, arrival and resume require an explicit BP35/BP37-compatible movement lifecycle and must not be simulated by browser scroll or wall-clock time.
- Reuse the deterministic route algorithm where appropriate, but do not directly expose a police patrol route executor as a general player travel command.

### 3.3 Property Explorer

- Search by canonical property ID, displayed parcel code, address, street/road, district or neighbourhood where the existing BP04 lookup supports it.
- Inspect a selected property using the existing BP04 property detail operation.
- Display only fields returned by the authorised lookup: property ID, address, use, district/neighbourhood, linked building count, linked businesses, geography binding, provenance and uncertainty.
- Provide links back to the city atlas and preserve the distinction between a parcel/address locator (BP02) and property/building/premises records (BP04).
- Never infer occupancy, ownership, entrance verification or live operating status from a map symbol.

## 4. Delivery sequence

### Slice 1 — City Explorer and Property Explorer interface
- Upgrade the existing map workspace with searchable atlas references and focus/zoom.
- Add a dedicated property search and inspection experience using the existing read-only BP04 lookup.
- Retain the original atlas as the visual source and retain a text-first fallback.
- Add Chromium coverage for search, no-match, ambiguous-match, map focus, zoom/reset, property detail and session-expiry handling.

### Slice 2 — Read-only Road Navigation
- Verify the accepted BP02 graph is available to the runtime without adding or seeding production data.
- Add a read-only route-planning service with exact endpoint resolution, graph-version provenance and deterministic route output.
- Add route preview and ordered directions to the interface.
- Test disconnected endpoints, restricted/one-way segments, unavailable graph, ambiguous access points, deterministic ties and no fabricated metrics.

### Slice 3 — Actual player movement (separate approval gate)
- Design a BP35/BP37-owned movement lifecycle: current position, selected route, next leg, movement ticks, interruption, rerouting, arrival and history.
- Reuse existing route planning; do not duplicate the graph or create a second simulation clock.
- Test pause/absence rules, replay, interruption, position integrity and persistence before enabling travel in the live game.

## 5. Acceptance principles

- BP02 remains **COMPLETE — VERIFIED FOR FICTIONAL GAMEPLAY**.
- Existing 420 property/address identities, 685 road segments, 42 named roads and 54 mapped geography features are reused; displayed inventory counts must be checked against the source manifest before being presented as live totals.
- No production Neon writes, migrations, seeds, imports or uploads.
- No fabricated map coordinates, addresses, access points, route lengths, ETAs or live conditions.
- No gameplay mutations from search, inspection or route preview.
- The browser must remain usable without a graphical map; text search and location descriptions remain available.
- Completion is recorded only after implementation, Chromium tests and relevant acceptance evidence pass.

## 6. Current verified starting point

- The website already has a Master City Atlas workspace with zoom controls.
- The atlas is a static SVG visualisation (SW-GEO-V1 / SW-PROPERTY-WORLD-V1), approximately 1.44 MB, showing map labels and parcel/building references.
- The website already has a read-only find property / find address / inspect property / inspect address path through the authenticated player API and BP04 lookup.
- The current property workspace is primarily an overview; it is not yet a complete search-and-inspection explorer.
- The current atlas is not an interactive route planner.
- The existing deterministic route planner is used by patrol-routing services. Its use for player travel requires an explicit service and movement integration; it must not be assumed to provide an already working player-driving feature.
- No implementation or live data change is implied by this scope document.
