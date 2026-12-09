"""Read-only access to Saltwater's game-facing crime classification expansion."""
from __future__ import annotations
import json
from pathlib import Path

_PATH = Path(__file__).resolve().parents[1] / "data" / "crime" / "reference_catalogues" / "saltwater_game_crime_hierarchy_v1.json"
with _PATH.open("r", encoding="utf-8") as handle:
    _DATA = json.load(handle)
_CATEGORIES = tuple(_DATA["categories"])
_BY_CODE = {item["saltwater_code"]: item for item in _CATEGORIES}
if len(_BY_CODE) != 16:
    raise ValueError("Saltwater game crime hierarchy must cover exactly 16 operational crime categories")
_family_codes = [family["code"] for category in _CATEGORIES for family in category["families"]]
if len(_family_codes) != len(set(_family_codes)):
    raise ValueError("Saltwater game crime family codes must be unique")
if any(not category["families"] for category in _CATEGORIES):
    raise ValueError("Every operational crime category must have at least one gameplay family")

def game_crime_hierarchy() -> dict:
    """Return the complete game-facing crime hierarchy document."""
    return _DATA

def crime_families_for_category(category_code: str) -> tuple[dict, ...]:
    """Return gameplay families for an existing Saltwater crime category."""
    try:
        return tuple(_BY_CODE[category_code]["families"])
    except KeyError as exc:
        raise ValueError(f"Unknown Saltwater crime category: {category_code}") from exc

def game_crime_hierarchy_summary() -> dict[str, int | str]:
    return {
        "catalogue_id": _DATA["catalogue_id"],
        "categories": len(_CATEGORIES),
        "families": len(_family_codes),
        "status": _DATA["status"],
    }
