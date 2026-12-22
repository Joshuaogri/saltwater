# BP02 access-point locator audit — 2026-12-07

**Status:** Read-only inventory audit completed; physical/in-game operational access remains unverified  
**Scope:** All rows in production `sw_geo.bp02_access_point`  
**Method:** Read-only PostgreSQL aggregate and sample-record inspection  
**Production writes:** None  
**Neon storage change:** 0 bytes

## Results

| Check | Result |
|---|---:|
| Access-point locator rows | 2,948 |
| Unique source IDs | 2,948 |
| Rows with building identity | 2,948 |
| Rows with point coordinates | 2,948 |
| Rows with a road-link candidate reference | 2,948 |
| Rows with a confirmed/verified road link | 0 |
| Rows retaining an unreviewed road-link status | 2,948 |
| Rows with unknown access type/modes or unassessed access conditions | 2,948 |

### Existing locator classifications

| Classification | Count |
|---|---:|
| Unreviewed building-boundary candidates, nearest frontage candidate | 1,753 |
| Unreviewed relocated building-boundary candidates, nearest frontage candidate | 1,191 |
| Unreviewed building-boundary candidates, point-contact/proximity candidate | 4 |
| **Total** | **2,948** |

## Decision

The inventory is structurally complete for its current locator purpose: every row has a unique source ID, building reference, point coordinate and road-link candidate reference.

It is **not valid to promote these 2,948 records to verified entrances or usable access routes**. Every record explicitly retains `UNREVIEWED_PROXIMITY_ONLY_NOT_A_CONFIRMED_ROUTE`; access modes are empty and access type, availability, accessibility, emergency egress and loading capability are unknown or unassessed. The four point-contact/proximity records are especially not frontage proof.

A nearest straight-line road candidate is not proof of a doorway, driveway, traversable connector, legal access or emergency egress. The sample candidate distances also show why a road-link reference alone cannot establish a usable route.

## Required lightweight follow-up

Keep all 2,948 locators unchanged and unverified until a separate fictional in-game NPC access review is implemented against the source building/parcel geometry and connector evidence. That review may validate geometric consistency and assign game-only pedestrian/vehicle access where supported; ambiguous cases must remain flagged. Do not claim real-world physical verification.

This audit does not reopen BP02's 37/37 completion result. It records the boundary between completed geography delivery and a later gameplay access-validation feature.
