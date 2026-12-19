# BP02 Gameplay Enhancement — City Explorer, Road Navigation and Property Explorer

**Status:** City Explorer, Property Explorer, map-click Point A/B selection, route preview and BP35/BP37 travel backend implemented; automated travel verification passed; approved BP02 operational geography is deployed to production Neon; a direct production road-segment lookup passed; live authenticated player-session travel E2E and full runtime route-query verification remain outstanding  
**Target:** Extend the existing Saltwater map and player interface without reopening BP02's verified completion  
**Branch:** main  
**Data policy:** Reuse accepted BP02 geography and existing BP04 property lookup. The separate approved BP02 geography release is now deployed to production Neon. Runtime contract 0284 is applied only to saltwater-game-runtime (one event type and one player permission); this enhancement has not created geography identities, a duplicate property register, player movement records or world-clock state.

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
- [x] Reuse the accepted `SW-BP02-OPERATIONAL-GEOGRAPHY-V1` graph through the existing read-only PostgreSQL graph reader; no seed/import/migration is performed by this feature.
- [x] Add a separate player route-preview service. It reuses the deterministic route algorithm but does not use patrol travel speeds, patrol dispatch or movement execution.
- [x] Add `navigate car|walk <origin-id> <destination-id>` as a read-only player command and add a route-preview panel to City Explorer.
- [x] Return ordered road legs, canonical node IDs, source road labels where recorded, total fictional distance, BP02 release and graph version.
- [x] Keep endpoint resolution exact. A direct canonical road-node ID is accepted; an access-point ID must resolve through the existing approved connector function. Candidate proximity is never treated as a usable entrance.
- [x] Backend route-preview unit tests and Python compilation passed in [fast-feedback run 48852871953](https://github.com/Joshuaogri/saltwater/actions/runs/48852871953); the `fast-patrol-operations` group passed. The live City Explorer, Property Explorer and Road Navigation Chromium checks passed in [run 48852439190, attempt 2](https://github.com/Joshuaogri/saltwater/actions/runs/48852439190). The overall fast-feedback workflow still has an unrelated BP12 incident-command bounded-expiry test failure.
- [x] Add exact atlas-road-name lookup against the accepted BP02 road graph. Selecting a road label returns its canonical junction node IDs for use as route endpoints; unknown or ambiguous road names fail closed.
- [x] Test the isolated accepted-release road-name index reader, exact road-label-to-node resolution, ambiguous/unknown fail-closed behaviour and command grammar in the `fast-patrol-operations` group; passed in [fast-feedback run 48856217508](https://github.com/Joshuaogri/saltwater/actions/runs/48856217508).
- [x] Verify the live City Explorer atlas-label selection, unique junction choices, endpoint selection and read-only route-preview submission in [Chromium run 48856009760](https://github.com/Joshuaogri/saltwater/actions/runs/48856009760).
- [x] Add direct map-click endpoint selection: the first canonical BP02 junction fills Point A, the next fills Point B, and clearing the form resets selection order. The UI continues to submit previews through the existing authenticated `navigate` command; no parallel API was added. Website tests passed in [run 48975001710](https://github.com/Joshuaogri/saltwater/actions/runs/48975001710), Chromium smoke passed in [run 48975001703](https://github.com/Joshuaogri/saltwater/actions/runs/48975001703), and GitHub Pages deployment succeeded in [run 48975001746](https://github.com/Joshuaogri/saltwater/actions/runs/48975001746).
- [ ] Property-to-road selection remains gated on a verified BP10 connector. BP04 property/access-point locators alone are not assumed to be physical/legal entrances.

### Slice 3 — Actual player movement (backend implemented; live player-session verification pending)
- Design and implement a BP35/BP37-owned movement lifecycle: current position, selected route, next leg, movement ticks, interruption, rerouting, arrival and history.
- Reuse the structured BP02 route plan and existing BP37 `RetirementTickCoordinator`; do not duplicate the graph, create a second clock, or create a parallel movement table.
- Persist journey state and current position in the existing append-only `sw_core.simulation_event` stream. Each completed road segment is recorded as metadata on the same `CLOCK_ADVANCE` event that commits its tick. Journey start/stop/completion use one typed `PLAYER_ROAD_JOURNEY_STATE_CHANGED` event.
- Initial Point A establishes the player's starting junction only when no position exists. After that, Point A must equal the last committed position; travel cannot teleport.
- One completed road segment consumes one BP37 tick (one fictional minute). A command processes at most 25 segments; longer routes remain resumable at the last committed junction. This is a discrete gameplay rule, not a speed model or ETA.
- Paused/absent runtime state prevents movement. A due NPC/simulation task failure preserves any already committed movement and tick; the player can continue after the task is resolved.
- Stopping preserves the last completed junction. Rerouting is performed from that current junction. Movement history remains append-only in the event stream.
- Car and walking modes use the existing BP02 graph constraints. No vehicle ownership/inventory, live traffic, closures, physical accessibility or ETA is introduced.
- The event type and narrowly scoped `player.command.travel` permission from [runtime contract proposal 0284](../../../db/proposals/0284_bp02_player_road_travel_event_contract.sql) are applied only to `saltwater-game-runtime`. The separate BP02 geography migrations and seed were applied to the approved production `neondb` target on 2026-12-19; this travel slice did not create a second geography schema or movement table.
- Test pause/absence rules, replay, interruption, position integrity, persistence, authorization and browser interaction before enabling travel in the live game.
- Backend implementation evidence: [BP02 player road travel verification](https://github.com/Joshuaogri/saltwater/actions/runs/48976598429) passed. The authenticated command gateway has a separate `player.command.travel` permission check; [website tests](https://github.com/Joshuaogri/saltwater/actions/runs/48976447710), [Chromium smoke](https://github.com/Joshuaogri/saltwater/actions/runs/48976447663) and [GitHub Pages deployment](https://github.com/Joshuaogri/saltwater/actions/runs/48976447706) passed. These checks do not constitute live travel E2E: the runtime contract is installed, but an authenticated player session has not yet completed a live start/continue/stop journey against the deployed runtime.

## 5. Acceptance principles

- BP02 remains **COMPLETE — VERIFIED FOR FICTIONAL GAMEPLAY**.
- Existing 420 property/address identities, 685 road segments, 42 named roads and 54 mapped geography features are reused; displayed inventory counts must be checked against the source manifest before being presented as live totals.
- This enhancement adds no further geography schema, migration or seed. The separately approved BP02 operational geography release is already deployed; live player movement still requires authenticated runtime verification.
- No fabricated map coordinates, addresses, access points, route lengths, ETAs or live conditions.
- No gameplay mutations from search, inspection or route preview.
- The browser must remain usable without a graphical map; text search and location descriptions remain available.
- Completion is recorded only after implementation, Chromium tests and relevant acceptance evidence pass.



## 6. Road Navigation preview implementation (current)

The player-facing route preview is now wired through the authenticated command runtime. It reads the existing accepted BP02 operational graph, resolves exact road-node IDs or approved access-point IDs, and uses the existing deterministic route algorithm to produce ordered road legs and fictional distance. Car and walking modes are supported. It is a route preview only: no player position, vehicle, simulation tick, patrol state or persistent record is changed.

The operational geography package is already recorded as deployed in the BP02 production release history. This enhancement performs no production write. The graph reader checks the accepted release manifest and verifies that the segment count and graph version are consistent before planning. The access-point resolver continues to require the existing approved connector function; the 2,948 gameplay access-point locators are not treated as verified physical entrances merely because they exist.

The route form now supports selecting a named road from the atlas and resolving it to exact BP02 junction node IDs. The lookup uses the canonical road-name table joined to accepted road segments; it does not inspect or infer nodes from SVG coordinates. The road-name reader has its own accepted-release guard and does not change the existing BP10 patrol graph-reader contract. Focused tests cover the SQL lookup contract, canonical endpoint aggregation and fail-closed release state. Chromium coverage verifies atlas-label selection, unique junction choices, endpoint selection and route-preview submission. These checks use fixtures/mocked browser API responses. A direct read-only production lookup has since verified canonical segment `SWS-0010` between `SWN-10-01` and `SWN-11-01` (500 fictional metres, public, motor-vehicle enabled); a full authenticated route lookup through the deployed player runtime has not been exercised. Property-to-road routing remains gated on the approved BP10 physical/legal connector and is not inferred from a BP04 property record. No ETA, live traffic, closure status or physical accessibility is claimed. Actual vehicle movement remains Slice 3 and requires its own BP35/BP37 integration and verification.

## 7. Universal Location Search

A single city-wide search panel is available in City Explorer. It searches the labels already present in the accepted SVG atlas and classifies matching results as districts, neighbourhoods, roads/junctions, landmarks, displayed street addresses, property parcel codes, building references or canonical geography IDs. District labels are classified from their canonical SW-D identifiers; address labels are distinguished from road names so an address is not accidentally sent to road routing. Selecting a result focuses the atlas. Road selections request exact canonical junction choices through the existing BP02 road-name lookup. Property parcel codes and displayed addresses open the corresponding existing read-only BP04 Property Explorer lookup. If no atlas label matches, the search can query the existing read-only BP04 address lookup, subject to an authenticated player session. Building references are identified and focused, but direct building inspection is not claimed because the current player lookup exposes address, property and business search rather than a building-specific command.

This is a unified interface over existing sources, not a new location database. It does not create spatial identities, infer coordinates, claim unlisted addresses, change property data, or start travel. The road-selection hand-off and canonical district classification have been corrected; expanded Chromium verification for road, parcel, address and fallback paths is pending and must pass before this slice is called verified.

## 8. Current verified starting point

- The website already has a Master City Atlas workspace with zoom controls.
- The atlas is a static SVG visualisation (SW-GEO-V1 / SW-PROPERTY-WORLD-V1), approximately 1.44 MB, showing map labels and parcel/building references.
- The website already has a read-only find property / find address / inspect property / inspect address path through the authenticated player API and BP04 lookup.
- The Property Explorer now provides read-only search and exact-ID inspection through the existing BP04 lookup.
- The City Explorer now searches and focuses atlas labels; selecting a named road also loads exact junction choices for route endpoints. Road Navigation provides a text-first route preview; it does not yet draw a route overlay on the atlas.
- The player route-preview service is separate from patrol execution and reuses the deterministic graph algorithm. The BP35/BP37 movement backend is implemented and automated verification passed; actual live player-session travel remains unverified.
- No implementation or live data change is implied by this scope document.

## City Explorer category index

A compact City Explorer directory is generated at Pages build time from `data/geography/saltwater-geography-v1.json`. It exposes the canonical 8 districts, 24 neighbourhoods, 42 named roads and 18 named landmarks, retaining stable IDs and useful source relationships (neighbourhood-to-district and road class). The generated JSON is a deployment artifact, not a second editable geography register; it is rebuilt whenever the canonical source changes.

The map workspace provides category filtering and text filtering across those four groups. Selecting an entry focuses and briefly highlights its matching SVG atlas text label. If no atlas label exists, the directory reports that the source record has no matching label and does not invent a coordinate. The directory is read-only and does not change BP02 completion, property records, simulation time or player state.

Focused Python index-builder tests and Chromium category/filter/focus checks are included in the Pages/smoke workflows. Verification remains pending until both workflows pass on the deployed commit.

## Clickable district and neighbourhood area profiles

The City Explorer now uses the existing atlas area geometry as read-only hit targets. Selecting a district heading or an unoccupied point inside its district map panel opens that district's profile. Selecting a neighbourhood label or its dashed neighbourhood polygon opens the neighbourhood profile. Profiles show canonical IDs, the district description, and the district's neighbourhood list or the neighbourhood's parent district. The selected boundary is highlighted in the atlas.

Area profiles use the existing canonical geography index and SVG geometry; they do not create coordinates, alter source geometry, or write to BP02/BP04 records. This is a presentation and navigation enhancement only. Chromium verification is pending for the full click/profile flow and the earlier Universal Location Search browser assertion.
