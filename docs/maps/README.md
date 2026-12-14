# Saltwater master map atlas — SW-GEO-V1 / SW-PROPERTY-WORLD-V1

**Current interactive map:** [Saltwater Connected City Map v1](../../website/assets/saltwater-connected-city-map-v1.svg)  
**Detailed district atlas:** [Saltwater Master City Atlas v2](saltwater-master-map-v2-atlas.svg)  
**Build:** [GitHub Actions run 46671142596](https://github.com/Joshuaogri/saltwater/actions/runs/46671142596) — passed  
**Published commit:** generated map commit `99d4d0b` on `main`  
**Coordinate system:** `SW-LOCAL-01`, fictional metres, X east / Y north, extent 12,000 × 9,000 m.

## Connected city map v1

The BP02 map workspace now defaults to one continuous city-wide view generated from the canonical BP02 production geography records. It uses the shared SW-LOCAL-01 coordinates directly rather than displaying eight isolated district sheets. The 685 road segments connect all 367 road nodes in one graph component; the visual map therefore preserves the existing road topology and does not draw invented connectors.

The connected view includes 8 district boundaries, 24 neighbourhood boundaries, 685 road/bridge segments, 367 junction nodes, 420 canonical BP02 parcels, 18 named landmarks, the recorded harbour/canal water features and the central-western ridge. It provides light/dark map themes, selectable map layers, zoom, full-screen viewing, clickable roads and parcels, district/neighbourhood profiles and landmark selection. Road selection loads exact BP02 junction choices; parcel selection opens the existing BP04 property lookup using the BP02 parcel ID.

The connected SVG is a read-only presentation asset generated from the canonical BP02 records. Its geometry is not written back to Neon. The road graph was checked from the current read-only source records: 367 nodes, 685 segments, one connected component, and no missing segment endpoints.

## Detailed district atlas v2

The 1.44 MB SVG remains available as a detailed eight-sheet reference. It includes the 42 named roads, 685 connected road/bridge segments, 420 canonical property/address records, 1,474 named building footprints and 18 named landmarks. Each district sheet has detailed property/building registers. This detailed atlas remains useful for building-footprint and full property-name lookup; it is no longer the default city-wide map view.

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

The private workstation serves `website/assets/saltwater-connected-city-map-v1.svg` as its default BP02 map, with `website/assets/saltwater-master-map-v2-atlas.svg` retained as the detailed district atlas. The map workspace provides zoom/reset, light/dark themes, selectable layers, full-screen view, clickable road segments/parcels/landmarks and direct links into the existing BP02/BP04 lookup interfaces. This is a presentation layer only: BP02/BP04 source records remain authoritative, and the viewer does not modify world data or advance simulation time.


### Isometric 3D-style presentation

The connected map workspace now includes an optional **Isometric 3D view** toggle. It projects the same canonical BP02 city geometry into an axonometric/isometric presentation, adds a visible city-base edge and stronger road, parcel, water and terrain depth styling, and keeps text labels and map markers upright and selectable. Switch back to 2D at any time. This is a 3D-style cartographic presentation, not a surveyed 3D terrain model or a verified building-height dataset: no building heights, elevation values or unrecorded structures are invented. The underlying 2D coordinates and stable BP02 IDs remain unchanged by the view toggle.


### Curved-road presentation

The connected map now draws the 683 non-bridge road segments with gentle cubic curves: local streets receive subtle bends, district connectors stronger bends, and primary arterials broader sweeps. Both ends of every segment remain at their original canonical BP02 junction coordinates, so all road IDs, from/to node references, intersections and the single connected road graph are preserved. The two bridge segments remain straight. This is a cartographic presentation treatment in the SVG; it does not rewrite BP02 source coordinates or Neon records. The 2D and isometric views use the same curved presentation paths.
