"""Build a data-backed, labelled Saltwater city/property atlas (SVG).

Reads the canonical BP02 geography and BP04 property-world source. No geometry,
names, parcels or buildings are invented by this renderer.
"""
from __future__ import annotations
import argparse, gzip, html, json
from pathlib import Path
from collections import defaultdict

ROOT = Path(__file__).resolve().parents[1]
COLOURS = {
    "primary_arterial": "#c64b3d", "orbital_distributor": "#8f4a35",
    "district_connector": "#d28a32", "local_street": "#fffdf7",
    "bridge": "#377f9b",
}
USES = {
    "residential": "#d9e7d1", "dwelling": "#d9e7d1",
    "mixed_use": "#e9d7b2", "commercial": "#f0c98d",
    "civic": "#c9d8eb", "education": "#c9c3e5",
    "industrial": "#c8c8c4", "freight_logistics": "#b8c5cb",
    "port_maritime": "#a9cbd8", "waterfront": "#b6d6d2",
    "utility": "#d8c6b9", "open_space": "#cfe3c9",
    "plant_space": "#cfe3c9",
}

def load_json(path: Path):
    opener = gzip.open if path.suffix == ".gz" else open
    with opener(path, "rt", encoding="utf-8") as stream:
        return json.load(stream)

def collections(doc):
    if "tables" not in doc:
        return doc
    out = dict(doc.get("metadata", {}))
    for name, table in doc["tables"].items():
        cols = table["columns"]
        out[name] = [dict(zip(cols, row)) for row in table["rows"]]
    return out

def esc(value):
    return html.escape(str(value if value is not None else ""), quote=True)

def path_for_rings(rings, project):
    chunks = []
    for ring in rings or []:
        if not ring:
            continue
        pts = [project(x, y) for x, y in ring]
        chunks.append("M " + " L ".join(f"{x:.2f},{y:.2f}" for x, y in pts) + " Z")
    return " ".join(chunks)

def path_for_line(coords, project):
    if not coords:
        return ""
    pts = [project(x, y) for x, y in coords]
    return "M " + " L ".join(f"{x:.2f},{y:.2f}" for x, y in pts)

def write_text(x, y, value, size=11, fill="#243b46", weight="normal",
               anchor="start", cls=""):
    return (f'<text x="{x:.2f}" y="{y:.2f}" font-family="Arial,sans-serif" '
            f'font-size="{size}" fill="{fill}" font-weight="{weight}" '
            f'text-anchor="{anchor}" class="{cls}">{esc(value)}</text>')

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--geography", default=str(ROOT / "data/geography/saltwater-geography-v1.json"))
    ap.add_argument("--property-world", default=str(ROOT / "data/property/saltwater-property-world-v1.json"))
    ap.add_argument("--output", default=str(ROOT / "docs/maps/saltwater-master-map-v2-atlas.svg"))
    args = ap.parse_args()
    geo = load_json(Path(args.geography))
    prop = collections(load_json(Path(args.property_world)))
    properties = prop.get("properties", [])
    buildings = prop.get("buildings", [])
    addresses = {a["property_id"]: a for a in prop.get("addresses", [])}
    if len(geo.get("roads", [])) != 42 or len(geo.get("network", {}).get("segments", [])) != 685:
        raise ValueError("BP02 road inventory does not match the accepted 42-road/685-segment baseline")
    if len(properties) != 420 or len(addresses) != 420:
        raise ValueError(f"Expected 420 canonical properties/addresses; got {len(properties)}/{len(addresses)}")
    if not buildings:
        raise ValueError("Property-world building inventory is empty")
    property_names = [p["display_name"] for p in properties]
    building_names = [b["display_name"] for b in buildings]
    if len(set(property_names)) != len(property_names) or len(set(building_names)) != len(building_names):
        raise ValueError("Property/building display names are not unique")

    districts = sorted(geo["districts"], key=lambda d: d["id"])
    hoods = geo["neighbourhoods"]
    features = geo["features"]
    roads = {r["id"]: r for r in geo["roads"]}
    segments = geo["network"]["segments"]
    prop_by_district = defaultdict(list)
    bld_by_property = defaultdict(list)
    for b in buildings:
        bld_by_property[b["property_id"]].append(b)
    for p in properties:
        prop_by_district[p["source_district_id"]].append(p)

    # Four columns by two rows: each panel preserves its district's 2:3 geography.
    panel_w, panel_h, gap = 1880, 2180, 36
    margin, title_h, legend_h = 90, 190, 340
    width = margin * 2 + 4 * panel_w + 3 * gap
    height = margin * 2 + title_h + 2 * panel_h + gap + legend_h
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">']
    out.append("""<defs>
      <pattern id="water" width="28" height="28" patternUnits="userSpaceOnUse"><path d="M0 14 Q7 7 14 14 T28 14" fill="none" stroke="#79aabd" stroke-width="1.5" opacity=".55"/></pattern>
      <pattern id="ridge" width="22" height="22" patternUnits="userSpaceOnUse"><path d="M0 22 L22 0 M-6 6 L6 -6 M16 28 L28 16" stroke="#8b806a" stroke-width="1" opacity=".45"/></pattern>
      <style>.halo{paint-order:stroke;stroke:#fffdf7;stroke-width:4px;stroke-linejoin:round}.smallhalo{paint-order:stroke;stroke:#fffdf7;stroke-width:2.5px;stroke-linejoin:round}</style>
    </defs>""")
    out.append(f'<rect width="{width}" height="{height}" fill="#e9e5d9"/>')
    out.append(f'<rect x="28" y="28" width="{width-56}" height="{height-56}" rx="20" fill="#fffdf7" stroke="#263f4a" stroke-width="4"/>')
    out.append(write_text(margin+10, 95, "SALTWATER", 58, "#1f3946", "bold"))
    out.append(write_text(margin+12, 139, "MASTER CITY ATLAS  ·  ROADS, PARCELS, BUILDINGS & NAMED PROPERTY REGISTER", 23, "#496875", "bold"))
    out.append(write_text(width-margin-8, 92, "SW-GEO-V1  /  SW-PROPERTY-WORLD-V1", 17, "#496875", "bold", "end"))
    out.append(write_text(width-margin-8, 125, "FICTIONAL LOCAL GRID · SW-LOCAL-01 · 12,000 m × 9,000 m", 14, "#496875", "normal", "end"))
    out.append(write_text(margin+12, 177, f"Canonical inventory: {len(roads)} named roads · {len(segments)} connected road segments · 420 properties/addresses · {len(buildings)} named buildings · {len(geo['features'])} mapped geography features", 15, "#344f5a"))

    # Full named landmark/water/terrain geometry is included in each relevant district panel.
    for idx, district in enumerate(districts):
        col, row = idx % 4, idx // 4
        px = margin + col * (panel_w + gap)
        py = margin + title_h + row * (panel_h + gap)
        map_x, map_y = px + 24, py + 100
        map_w, map_h = 1110, 1665
        index_x, index_y, index_w = px + 1155, py + 104, 700
        x0, x1, y0, y1 = district["x0"], district["x1"], district["y0"], district["y1"]
        def project(x, y):
            return map_x + (x-x0)/(x1-x0)*map_w, map_y + (y1-y)/(y1-y0)*map_h
        out.append(f'<rect x="{px}" y="{py}" width="{panel_w}" height="{panel_h}" rx="12" fill="#fbfaf5" stroke="#9aa9a5" stroke-width="2"/>')
        out.append(write_text(px+26, py+42, f'{district["id"]}  ·  {district["name"]}', 27, "#203d49", "bold"))
        out.append(write_text(px+26, py+72, district.get("role",""), 13, "#526b73"))
        out.append(f'<rect x="{map_x}" y="{map_y}" width="{map_w}" height="{map_h}" fill="#edf1e9" stroke="#657d83" stroke-width="2"/>')

        # Neighbourhood boundaries and names.
        for hood in hoods:
            if hood["district_id"] != district["id"]:
                continue
            d = path_for_rings(hood["geometry"]["coordinates"], project)
            out.append(f'<path d="{d}" fill="#f4f1e7" fill-opacity=".22" stroke="#879b9a" stroke-width="2" stroke-dasharray="8 6"/>')
            ring = hood["geometry"]["coordinates"][0]
            cx = sum(p[0] for p in ring[:-1])/max(1,len(ring)-1)
            cy = sum(p[1] for p in ring[:-1])/max(1,len(ring)-1)
            tx, ty = project(cx,cy)
            out.append(write_text(tx, ty, hood["name"], 16, "#61777b", "bold", "middle", "halo"))

        # Water and terrain feature polygons.
        for f in features:
            typ = f.get("properties",{}).get("entity_type")
            if typ not in ("harbour_water","constructed_water","terrain_feature"):
                continue
            coords = f.get("geometry",{}).get("coordinates",[])
            if not coords or not isinstance(coords[0][0], (list,tuple)):
                continue
            # Skip polygons outside this district's bounding box.
            flat = [pt for ring in coords for pt in ring]
            if not any(x0 <= p[0] <= x1 and y0 <= p[1] <= y1 for p in flat):
                continue
            d = path_for_rings(coords, project)
            fill = "url(#water)" if typ in ("harbour_water","constructed_water") else "url(#ridge)"
            out.append(f'<path d="{d}" fill="{fill}" stroke="#71919a" stroke-width="2"/>')
            name = f.get("properties",{}).get("name","")
            if name:
                cx = sum(p[0] for p in flat)/len(flat); cy = sum(p[1] for p in flat)/len(flat)
                tx,ty=project(cx,cy)
                out.append(write_text(tx,ty,name,13,"#3d6978","bold","middle","halo"))

        # Parcel boundaries, colour keyed by land use; P-codes link to full register.
        district_props = sorted(prop_by_district[district["id"]], key=lambda p:(p.get("display_name",""),p["property_id"]))
        p_codes = {}
        for n,p in enumerate(district_props,1):
            p_codes[p["property_id"]] = f'P{n:03d}'
            d = path_for_rings(p.get("geometry",[]), project)
            fill = USES.get(p.get("primary_use"), "#e1ded4")
            out.append(f'<path d="{d}" fill="{fill}" fill-opacity=".72" stroke="#7e8985" stroke-width="1.4"><title>{esc(p["display_name"])} · {esc(p["property_id"])}</title></path>')
            cx,cy = p.get("centroid_m", [0,0]); tx,ty=project(cx,cy)
            out.append(write_text(tx,ty,p_codes[p["property_id"]],9,"#2d4148","bold","middle","smallhalo"))

        # Building footprints, numbered independently, over parcel fill.
        district_buildings = []
        for p in district_props:
            district_buildings.extend(bld_by_property[p["property_id"]])
        district_buildings.sort(key=lambda b:(b.get("display_name",""),b["building_id"]))
        b_codes={}
        for n,b in enumerate(district_buildings,1):
            b_codes[b["building_id"]]=f'B{n:03d}'
            d=path_for_rings(b.get("geometry",[]),project)
            use=b.get("building_use","")
            fill=USES.get(use,"#b9c3c2")
            out.append(f'<path d="{d}" fill="{fill}" stroke="#263f49" stroke-width="2"><title>{esc(b["display_name"])} · {esc(b["building_id"])}</title></path>')
            rings=b.get("geometry",[])
            if rings and rings[0]:
                pts=rings[0]
                cx=sum(p[0] for p in pts[:-1])/max(1,len(pts)-1)
                cy=sum(p[1] for p in pts[:-1])/max(1,len(pts)-1)
                tx,ty=project(cx,cy)
                out.append(write_text(tx,ty,b_codes[b["building_id"]],8,"#182f39","bold","middle","smallhalo"))

        # Road centreline segments, coloured by their canonical road class.
        road_midpoints=defaultdict(list)
        for seg in segments:
            rid=seg.get("road_id")
            road=roads.get(rid)
            if not road:
                continue
            coords=seg.get("geometry",[])
            if len(coords)<2:
                continue
            mid=coords[len(coords)//2]
            if x0 <= mid[0] <= x1 and y0 <= mid[1] <= y1:
                road_midpoints[rid].append((mid, coords))
            d=path_for_line(coords,project)
            if not d:
                continue
            cls=road.get("class","local_street")
            colour=COLOURS.get(cls,"#fffdf7")
            sw=7 if cls in ("primary_arterial","orbital_distributor") else 5 if cls in ("district_connector","bridge") else 3.2
            if any(x0 <= q[0] <= x1 and y0 <= q[1] <= y1 for q in coords):
                out.append(f'<path d="{d}" fill="none" stroke="#6d7775" stroke-width="{sw+3}" stroke-linecap="round" stroke-linejoin="round" opacity=".55"/>')
                out.append(f'<path d="{d}" fill="none" stroke="{colour}" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round"/>')
        for rid, vals in road_midpoints.items():
            # Place each road label on the longest in-district segment, not an invented coordinate.
            _,coords=max(vals,key=lambda item:len(item[1]))
            mid=coords[len(coords)//2]
            tx,ty=project(mid[0],mid[1])
            out.append(write_text(tx,ty-7,roads[rid]["name"],12,"#344c56","bold","middle","halo"))

        # Named POIs whose canonical points fall inside this district.
        for f in features:
            if f.get("properties",{}).get("entity_type") != "landmark":
                continue
            coords=f.get("geometry",{}).get("coordinates",[])
            if not coords or not (x0<=coords[0]<=x1 and y0<=coords[1]<=y1):
                continue
            tx,ty=project(coords[0],coords[1])
            out.append(f'<circle cx="{tx:.2f}" cy="{ty:.2f}" r="8" fill="#8d3d55" stroke="#fff" stroke-width="2"/>')
            out.append(write_text(tx+10,ty-9,f.get("properties",{}).get("name",""),11,"#6b3044","bold","start","halo"))

        # Full canonical registers are split into parallel columns so every name fits.
        col_gap = 18
        col_w = (index_w-col_gap)/2
        bx = index_x+col_w+col_gap
        out.append(write_text(index_x,index_y+18,"PROPERTY REGISTER",13,"#284650","bold"))
        out.append(write_text(index_x+col_w,index_y+18,f'{len(district_props)} sites',9,"#65777a","normal","end"))
        out.append(write_text(bx,index_y+18,"BUILDING REGISTER",13,"#284650","bold"))
        out.append(write_text(index_x+index_w,index_y+18,f'{len(district_buildings)} structures',9,"#65777a","normal","end"))
        py_list=by_list=index_y+42
        for p in district_props:
            code=p_codes[p["property_id"]]
            addr=addresses.get(p["property_id"],{})
            name=p.get("display_name","Unnamed property")
            out.append(write_text(index_x,py_list,f'{code}  {name}',9,"#263f49","bold"))
            py_list+=11
            out.append(write_text(index_x+7,py_list,f'{addr.get("address_label","Address not recorded")} · {p["property_id"]}',6.6,"#637276"))
            py_list+=13
        for b in district_buildings:
            parent=b.get("property_id","")
            out.append(write_text(bx,by_list,f'{b_codes[b["building_id"]]}  {b.get("display_name","Unnamed building")}',8.5,"#263f49","bold"))
            by_list+=11
            out.append(write_text(bx+7,by_list,f'{b.get("building_use","")} · {b.get("storeys_above",0)} storeys',6.6,"#637276"))
            by_list+=11
            out.append(write_text(bx+7,by_list,f'{b["building_id"]} · {parent}',6.2,"#637276"))
            by_list+=11
        if max(py_list,by_list) > py + panel_h - 16:
            raise ValueError(f"District {district['name']} registers exceed panel height ({max(py_list,by_list)-py}px)")
        # North arrow and scale.
        ax, ay = map_x+map_w-48, map_y+40
        out.append(f'<path d="M{ax} {ay+42} L{ax} {ay} L{ax-10} {ay+16} M{ax} {ay} L{ax+10} {ay+16}" fill="none" stroke="#263f49" stroke-width="3"/>')
        out.append(write_text(ax,ay-8,"N",13,"#263f49","bold","middle"))
        sx,sy=map_x+30,map_y+map_h-30
        out.append(f'<path d="M{sx} {sy} h{map_w/3} M{sx} {sy-7} v14 M{sx+map_w/3} {sy-7} v14" stroke="#263f49" stroke-width="3" fill="none"/>')
        out.append(write_text(sx,sy-12,"0",10,"#263f49"))
        out.append(write_text(sx+map_w/3,sy-12,"1 km",10,"#263f49","normal","end"))

    # Comprehensive, explicit legend and source/limitations panel.
    ly=margin+title_h+2*panel_h+gap+30
    out.append(write_text(margin+18,ly,"MAP LEGEND & DATA KEY",23,"#203d49","bold"))
    ly+=40
    legend_items=[
      ("#c64b3d","Primary arterial / orbital distributor"),("#d28a32","District connector"),
      ("#fffdf7","Local street (dark casing)"),("#377f9b","Harbour bridge"),
      ("#7e8985","Canonical parcel boundary"),("#b9c3c2","Building footprint"),
      ("#8d3d55","Named landmark / civic facility"),("#79aabd","Harbour / constructed water"),
      ("#8b806a","Terrain / ridge hatch"),("#d9e7d1","Residential / dwelling use"),
      ("#e9d7b2","Mixed-use"),("#f0c98d","Commercial"),("#c9d8eb","Civic / institutional"),
      ("#c8c8c4","Industrial"),("#b8c5cb","Freight / port logistics"),("#cfe3c9","Open space / utility land"),
    ]
    colw=(width-2*margin-40)/4
    for i,(colour,label) in enumerate(legend_items):
        col=i%4; row=i//4
        x=margin+20+col*colw; y=ly+row*34
        if label.startswith("Primary") or label.startswith("District") or label.startswith("Local") or label.startswith("Harbour bridge"):
            out.append(f'<path d="M{x} {y-5} h44" stroke="{colour}" stroke-width="6" stroke-linecap="round"/>')
            if colour=="#fffdf7":
                out.append(f'<path d="M{x} {y-5} h44" stroke="#6d7775" stroke-width="9" stroke-linecap="round"/>')
                out.append(f'<path d="M{x} {y-5} h44" stroke="#fffdf7" stroke-width="5" stroke-linecap="round"/>')
        else:
            out.append(f'<rect x="{x}" y="{y-17}" width="34" height="18" rx="2" fill="{colour}" stroke="#566c70" stroke-width="1"/>')
        out.append(write_text(x+54,y,label,12,"#344f5a"))
    foot=ly+5*34+16
    out.append(write_text(margin+20,foot,"P-codes identify properties; B-codes identify buildings. The adjacent registers provide every canonical display name, stable ID, street address and parent-property link.",12,"#344f5a"))
    out.append(write_text(margin+20,foot+25,"Roads are drawn from the accepted BP02 685-segment connected network. Property and building footprints/names are sourced from the BP04 canonical property-world dataset.",11,"#526a70"))
    out.append(write_text(margin+20,foot+48,"All coordinates and entities are fictional Saltwater game canon in SW-LOCAL-01. Geometry is generated design geometry, not real-world survey data. No traffic speeds, live closures or real-world access conditions are implied.",11,"#526a70"))
    out.append("</svg>")
    output=Path(args.output)
    output.parent.mkdir(parents=True,exist_ok=True)
    output.write_text("\n".join(out)+"\n",encoding="utf-8")
    print(json.dumps({"output":str(output),"bytes":output.stat().st_size,"districts":len(districts),
      "neighbourhoods":len(hoods),"named_roads":len(roads),"road_segments":len(segments),
      "properties":len(properties),"buildings":len(buildings),"landmarks":sum(1 for f in features if f.get("properties",{}).get("entity_type")=="landmark"),
      "property_names":len(set(property_names)),"building_names":len(set(building_names))},indent=2))

if __name__ == "__main__":
    main()
