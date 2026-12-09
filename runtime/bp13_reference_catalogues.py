"""Read-only access to imported external crime classification references.

These references are not Saltwater criminal law and are not selectable BP13
offence labels. They support comparison and future jurisdiction mapping.
"""
from __future__ import annotations

import json
from pathlib import Path

_CATALOGUE_PATH = (
    Path(__file__).resolve().parents[1]
    / "data"
    / "crime"
    / "reference_catalogues"
    / "unodc_iccs_v1_0.json"
)
with _CATALOGUE_PATH.open("r", encoding="utf-8") as _handle:
    _ICCS = json.load(_handle)

_SECTIONS = tuple(_ICCS["level_1_sections"])
_CODES = tuple(item["code"] for item in _SECTIONS)
if len(_SECTIONS) != 11 or len(set(_CODES)) != 11:
    raise ValueError("ICCS v1.0 reference catalogue must contain 11 unique Level 1 sections")


def iccs_level_1_sections() -> tuple[dict[str, str], ...]:
    """Return the imported UNODC ICCS Level 1 sections."""
    return _SECTIONS


def reference_catalogue_summary() -> dict[str, int | str]:
    """Return a compact summary of the imported reference catalogue."""
    return {
        "catalogue_id": _ICCS["catalogue_id"],
        "level_1_sections": len(_SECTIONS),
        "hierarchy_levels": _ICCS["hierarchy"]["levels"],
    }
