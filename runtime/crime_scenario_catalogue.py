"""Deterministic builder/loader for Saltwater's scenario-archetype catalogue.

The 1,600 entries are gameplay templates, not 1,600 legal offence definitions.
"""
from __future__ import annotations

import csv
import json
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "data" / "crime" / "scenario_catalogue_families_v1.json"
OUTPUT = ROOT / "data" / "crime" / "scenario_catalogue_v1.csv"
FIELDS = (
    "scenario_type_id", "catalogue_version", "offence_family_code",
    "offence_concept_code", "method_pattern_code", "context_pattern_code",
    "scenario_title", "motive_options", "evidence_channels",
    "minimum_independent_evidence_paths", "requires_exculpatory_lead",
    "npc_knowledge_policy", "solution_fixed_before_investigation",
)


def build_catalogue(source_path: Path = SOURCE) -> list[dict[str, str]]:
    source: dict[str, Any] = json.loads(source_path.read_text(encoding="utf-8"))
    records: list[dict[str, str]] = []
    sequence = 0
    for family in source["families"]:
        for method in family["methods"]:
            for context in family["contexts"]:
                sequence += 1
                records.append({
                    "scenario_type_id": f"SWCR-{sequence:04d}",
                    "catalogue_version": source["catalogue_version"],
                    "offence_family_code": family["code"],
                    "offence_concept_code": family["offence"],
                    "method_pattern_code": method[0],
                    "context_pattern_code": context[0],
                    "scenario_title": f'{family["label"]}: {method[1]} — {context[1]}',
                    "motive_options": ";".join(family["motives"]),
                    "evidence_channels": ";".join(family["evidence"]),
                    "minimum_independent_evidence_paths": "3",
                    "requires_exculpatory_lead": "true",
                    "npc_knowledge_policy": "source_bounded",
                    "solution_fixed_before_investigation": "true",
                })
    return records


def load_catalogue(path: Path = OUTPUT) -> list[dict[str, str]]:
    with path.open("r", encoding="utf-8", newline="") as handle:
        return list(csv.DictReader(handle))


def write_catalogue(path: Path = OUTPUT) -> int:
    records = build_catalogue()
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(records)
    return len(records)


if __name__ == "__main__":
    count = write_catalogue()
    print(f"Generated {count} crime scenario archetypes at {OUTPUT.relative_to(ROOT)}")
