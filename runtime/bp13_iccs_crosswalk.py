"""Read-only Saltwater-to-ICCS candidate crosswalk for BP13."""
from __future__ import annotations
import json
from pathlib import Path

_ROOT = Path(__file__).resolve().parents[1]
_CROSSWALK_PATH = _ROOT / "data" / "crime" / "reference_catalogues" / "saltwater_iccs_crosswalk_v1.json"
_ICCS_PATH = _ROOT / "data" / "crime" / "reference_catalogues" / "unodc_iccs_v1_0.json"
with _CROSSWALK_PATH.open("r", encoding="utf-8") as handle:
    _CROSSWALK = json.load(handle)
with _ICCS_PATH.open("r", encoding="utf-8") as handle:
    _ICCS = json.load(handle)
_CATALOGUE = json.loads((_ROOT / "data" / "crime" / "classification_catalogue_v1.json").read_text(encoding="utf-8"))
_VALID_SALTWATER_CODES = {item["code"] for item in _CATALOGUE["crime_categories"]}
_VALID_ICCS_DIVISIONS = {item["code"] for item in _ICCS["level_2_divisions"]}
_MAPPINGS = {item["saltwater_code"]: item for item in _CROSSWALK["mappings"]}

if len(_MAPPINGS) != len(_CROSSWALK["mappings"]) or set(_MAPPINGS) != _VALID_SALTWATER_CODES:
    raise ValueError("Crosswalk must contain exactly one entry for every Saltwater crime category")
if any(code not in _VALID_ICCS_DIVISIONS for item in _MAPPINGS.values() for code in item["candidate_iccs_division_codes"]):
    raise ValueError("Crosswalk references an unknown ICCS Level 2 division")
if any(item["mapping_status"] not in {"candidate", "context_dependent"} for item in _MAPPINGS.values()):
    raise ValueError("Unsupported crosswalk mapping status")


def saltwater_iccs_crosswalk() -> tuple[dict[str, object], ...]:
    """Return all candidate correspondences in stable source order."""
    return tuple(_CROSSWALK["mappings"])


def crosswalk_for_category(category_code: str) -> dict[str, object]:
    """Return candidate ICCS division correspondences for one Saltwater crime label."""
    try:
        return _MAPPINGS[category_code]
    except KeyError as exc:
        raise ValueError("unknown Saltwater crime category") from exc


def crosswalk_summary() -> dict[str, int | str]:
    """Return counts without implying that candidate mappings are legal equivalences."""
    return {
        "crosswalk_id": _CROSSWALK["crosswalk_id"],
        "saltwater_crime_categories": len(_MAPPINGS),
        "candidate_mappings": sum(item["mapping_status"] == "candidate" for item in _MAPPINGS.values()),
        "context_dependent_mappings": sum(item["mapping_status"] == "context_dependent" for item in _MAPPINGS.values()),
        "non_crime_categories_mapped": 0,
    }
