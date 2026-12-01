# Saltwater master map atlas — SW-GEO-V1 / SW-PROPERTY-WORLD-V1

**Current map:** [Saltwater Master City Atlas v2](saltwater-master-map-v2-atlas.svg)  
**Build:** [GitHub Actions run 46671142596](https://github.com/Joshuaogri/saltwater/actions/runs/46671142596) — passed  
**Published commit:** generated map commit `99d4d0b` on `main`  
**Coordinate system:** `SW-LOCAL-01`, fictional metres, X east / Y north, extent 12,000 × 9,000 m.

## What the atlas contains

The 1.44 MB SVG is a large-format, eight-district atlas. Each district has a detailed map panel and adjacent canonical property/building name registers. Map codes identify each site/building on the drawing; the registers show the full display names and stable IDs. The map is generated directly from the accepted BP02 geography and compressed BP04 property-world source—not manually invented or decorative geometry.

| Layer | Canonical inventory |
|---|---:|
| Administrative districts | 8 |
| Neighbourhoods | 24 |
| Named roads | 42 |
| Connected road/bridge segments | 685 |
| Canonical properties and addresses | 420 |
| Named building footprints | 1,474 |
| Named landmarks | 18 |

Included layers:
- named road network with primary arterials, district connectors, local streets and harbour bridges;
- district and neighbourhood boundaries and labels;
- canonical property/parcel outlines, use-based colouring and P-codes;
- building footprints, B-codes and complete building-name registers;
- full property-name register with canonical street address and property ID;
- civic/transport/health/port landmarks, harbour and constructed freight basin, central-western ridge;
- north arrows, scale bars, coordinate reference, and comprehensive map legend.

## Legend and map reading

- **Red:** primary arterial / orbital distributor.
- **Amber:** district connector.
- **White with dark casing:** local street.
- **Blue:** harbour bridge.
- **Grey parcel outline:** canonical property/parcel boundary.
- **Filled footprint with dark outline:** building; colour indicates the broad use class.
- **Bordeaux point:** named landmark / civic facility.
- **Blue hatch:** harbour or constructed water.
- **Earth hatch:** terrain/ridge.
- **P001…:** property index code; use the adjacent Property Register for the full property name, address and stable ID.
- **B001…:** building index code; use the adjacent Building Register for the full building name. The building footprint tooltip retains the canonical building ID.

Use the district panels for detailed site lookup. The property and building registers are deliberately adjacent to each panel so the city-wide view remains readable despite the 1,474 named building footprints.

## Authority and limitations

- BP02 remains authoritative for roads, geography, neighbourhoods and spatial references; BP04 remains authoritative for properties and buildings.
- The map is a visual presentation of canonical fictional data. The stable source IDs and source datasets—not the drawing—remain authoritative.
- Geometry is generated fictional design geometry, not real-world survey data.
- No live traffic, travel-time calibration, closures, real-world access conditions or legal title claims are implied.
- The atlas is a read-only presentation build. It does not write to production Neon or change game-world records.

## Previous map baseline

[saltwater-master-map-v1.svg](saltwater-master-map-v1.svg) is retained as the earlier geography/road-network-only map. It is superseded for presentation by v2, which adds all available canonical property and building footprints and their names.


## Website map presentation

The private workstation serves the 1.44 MB SVG atlas from `website/assets/saltwater-master-map-v2-atlas.svg` on the same Vercel origin, avoiding a cross-origin raw-GitHub image dependency. The dedicated BP02 map workspace displays the atlas at large size with zoom/reset controls and a visible load state, cartographic legend, coordinate reference, inventory counts and direct source links. The property workspace links back to this atlas for spatial context. This is a presentation layer only: BP02/BP04 source records remain authoritative, and the viewer does not modify world data or advance simulation time.
