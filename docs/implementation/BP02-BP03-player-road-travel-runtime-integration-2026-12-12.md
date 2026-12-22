# BP02–BP03 Player Road Travel Runtime Integration — 2026-12-12

**Repository:** `Joshuaogri/saltwater`, `main` only  
**Neon project:** `misty-breeze-20463094`  
**Target branch:** `saltwater-game-runtime` (`br-small-frog-bdu9xqr9`)  
**Database:** `neondb`  
**Default branch:** `saltwater` (`br-still-cloud-bdvaw8u4`) — not modified

## Result

The BP02 map travel service is connected to the BP03 canonical movement ledger on the runtime branch. The player can select Point A and Point B on the map, preview a BP02 route, then use Travel, Continue or Stop. Each committed road segment advances the shared clock once and writes the corresponding BP03 movement event in the same database transaction.

This is backend/database integration evidence, not a claim that a live player journey has already been performed.

## Runtime migrations applied

| Migration | Runtime-branch result |
|---|---|
| 0048 — SW-UNS universal name registry | Applied. Registered 4,916 geography names. Fuzzy matching excludes structured `SW[A-Z]-` source IDs and numbered address labels; exact normalized uniqueness remains global. |
| 0049 — BP03 population qualification union | Applied with evidence-based reconciliation of the three existing living personnel records. All three are active personnel and are represented as `active_police_service`; the population counter now reconciles at 3. Three qualification-history rows were recorded. Two complete personal names were reserved. The provisional recruit identity with no family name was preserved without inventing one. |
| 0050 — BP03 person residence | Applied. The canonical BP02 address linkage and residence relations/functions exist; no residence assignment was fabricated. |
| 0051 — BP03 household membership | **Deferred.** The runtime branch does not yet contain the BP04 property relations `sw_property.property_site`, `street_address`, `unit_space` and `premises` required by its preflight. Candidate dwelling allocations were not converted into household occupancy. This does not block road movement. |
| 0052 — BP03 individual simulation promotion | Applied with initial low-detail state/history backfilled from each existing person's original creation event. Three initial simulation states now exist. |
| 0053 — BP03 routines and movement | Applied. `person_routine`, `person_movement_event`, and the sourced record functions/views exist. No movement rows were created during deployment. |
| 0057 — BP03 runtime movement API permissions | Applied. The runtime application can read the movement ledger and execute `record_person_movement`; direct INSERT/UPDATE/DELETE on the movement table are revoked from `saltwater_runtime_app`. |

Migrations were applied only to `saltwater-game-runtime`. The default `saltwater` branch was left untouched.

## Runtime implementation

- `runtime/bp02_player_road_travel.py` reads the latest player position from `sw_people.person_movement_event`, not a duplicate position table.
- `runtime/kernel.py` records the BP03 movement event in the same transaction as `CLOCK_ADVANCE`. A movement-write failure rolls back the clock tick and the road movement together.
- Movement records use the authenticated player's canonical person ID and a trusted actor reference supplied by the server-side player profile. Browser payloads do not select a person identity.
- Walking maps to BP03 `walking`; car travel maps to BP03 `driving`. Player travel is recorded as an `estimated` movement with sourced provenance.
- The existing map interface provides click-to-select endpoints and Travel, Continue and Stop actions.

## Verification evidence

- GitHub Actions BP02 player road travel verification: run [48980534702](https://github.com/Joshuaogri/saltwater/actions/runs/48980534702) — **passed**.
- GitHub Actions BP35 focused verification: run [48980534733](https://github.com/Joshuaogri/saltwater/actions/runs/48980534733) — **passed**.
- Neon read-only post-migration check: 3 people, 3 population qualification-history rows, 3 initial simulation states, 4,916 geography name reservations, 2 complete person-name reservations, movement table present with 0 rows, population counter 3.
- Runtime application permissions: SELECT movement ledger = allowed; execute movement writer = allowed; direct INSERT/UPDATE/DELETE = denied.
- Runtime singleton at final inspection: running, player present, bootstrap closed, `world_tick=0`. No in-game movement was performed and no game time was advanced.

## Remaining live-session check

A live journey must be initiated by the player because it changes the player's in-game location and advances the shared world clock. The authenticated start/continue/stop path is implemented and focused tests pass, but a real session journey has not yet been executed. The BP03 household/property integration in migration 0051 also remains deferred until the BP04 property relations are available.
