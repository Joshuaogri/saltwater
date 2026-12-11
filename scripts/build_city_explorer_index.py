#!/usr/bin/env python3
"""Build the read-only City Explorer index from the canonical BP02 geography source."""
from __future__ import annotations
import argparse
import json
from pathlib import Path

def build_index(source: dict) -> dict:
    features = source.get("features", [])
    landmarks = []
    for feature in features:
        props = feature.get("properties") or {}
        if props.get("entity_type") != "landmark":
            continue
        landmarks.append({
            "id": feature.get("id"),
            "name": props.get("name"),
            "category": props.get("category") or props.get("facility_type") or "Landmark",
        })
    districts = [
        {"id": item["id"], "name": item["name"], "description": item.get("role", "")}
        for item in source.get("districts", [])
    ]
    district_names = {item["id"]: item["name"] for item in districts}
    neighbourhoods = [
        {"id": item["id"], "name": item["name"], "district_id": item.get("district_id"),
         "district_name": district_names.get(item.get("district_id"), "")}
        for item in source.get("neighbourhoods", [])
    ]
    roads = [
        {"id": item["id"], "name": item["name"], "road_class": item.get("class", ""),
         "axis": item.get("axis", "")}
        for item in source.get("roads", [])
    ]
    return {
        "schema_version": 1,
        "dataset_id": source.get("dataset_id"),
        "operational_release": source.get("operational_release"),
        "source": "data/geography/saltwater-geography-v1.json",
        "categories": {
            "districts": districts,
            "neighbourhoods": neighbourhoods,
            "roads": roads,
            "landmarks": landmarks,
        },
        "counts": {
            "districts": len(districts), "neighbourhoods": len(neighbourhoods),
            "roads": len(roads), "landmarks": len(landmarks),
        },
    }

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default="data/geography/saltwater-geography-v1.json")
    parser.add_argument("--output", default="website/assets/city-explorer-index.json")
    args = parser.parse_args()
    source = json.loads(Path(args.source).read_text(encoding="utf-8"))
    result = build_index(source)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, separators=(",", ":")) + "\\n", encoding="utf-8")
    print("Built City Explorer index: " + ", ".join(f"{k}={v}" for k, v in result["counts"].items()))

if __name__ == "__main__":
    main()
