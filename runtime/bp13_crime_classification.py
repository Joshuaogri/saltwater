"""Simple BP13 classification rules for the fictional Saltwater game.

Classification uses an explicit catalogue code supplied by an authorised game
source. It never guesses from narrative and never reads BP14 hidden truth.
"""
from __future__ import annotations

from dataclasses import dataclass
import json
from pathlib import Path
from typing import Literal

from runtime.bp13_reference_catalogues import reference_catalogue_summary

_CATALOGUE_PATH = Path(__file__).resolve().parents[1] / "data" / "crime" / "classification_catalogue_v1.json"
with _CATALOGUE_PATH.open("r", encoding="utf-8") as _handle:
    _CATALOGUE = json.load(_handle)

CRIME_CATEGORIES = {item["code"]: item for item in _CATALOGUE["crime_categories"]}
NON_CRIME_CATEGORIES = {item["code"]: item for item in _CATALOGUE["non_crime_categories"]}
STATUSES = frozenset(_CATALOGUE["decision_statuses"])
ClassificationKind = Literal["crime", "non_crime", "unclassified"]


@dataclass(frozen=True, slots=True)
class ClassificationDecision:
    decision_id: str
    source_ref: str
    category_code: str | None
    category_label: str
    offence_concept_code: str | None
    kind: ClassificationKind
    status: str
    actor_ref: str
    reason: str
    supersedes_decision_id: str | None = None


def classify(
    *,
    decision_id: str,
    source_ref: str,
    actor_ref: str,
    reason: str,
    category_code: str | None = None,
    status: str = "PROVISIONAL",
    supersedes_decision_id: str | None = None,
) -> ClassificationDecision:
    """Create one clear, attributable decision; callers append it to history."""
    for name, value in (("decision_id", decision_id), ("source_ref", source_ref),
                        ("actor_ref", actor_ref), ("reason", reason)):
        if not isinstance(value, str) or not value.strip():
            raise ValueError(f"{name} is required")
    if not isinstance(status, str) or status not in STATUSES:
        raise ValueError("unsupported classification status")
    if supersedes_decision_id is not None and (
        not isinstance(supersedes_decision_id, str) or not supersedes_decision_id.strip()
    ):
        raise ValueError("superseded decision reference must be non-empty")
    if actor_ref != "player" and not (
        actor_ref.startswith("npc-director:") and actor_ref.removeprefix("npc-director:").strip()
    ):
        raise PermissionError("classification actor must be the player or NPC Director")
    if category_code is not None and not isinstance(category_code, str):
        raise ValueError("classification category must be a catalogue code")
    if category_code is None:
        return ClassificationDecision(
            decision_id, source_ref, None, "Unclassified", None,
            "unclassified", status, actor_ref, reason, supersedes_decision_id,
        )
    if category_code in CRIME_CATEGORIES:
        item = CRIME_CATEGORIES[category_code]
        return ClassificationDecision(
            decision_id, source_ref, category_code, item["label"],
            item["offence_concept_code"], "crime", status, actor_ref,
            reason, supersedes_decision_id,
        )
    if category_code in NON_CRIME_CATEGORIES:
        item = NON_CRIME_CATEGORIES[category_code]
        return ClassificationDecision(
            decision_id, source_ref, category_code, item["label"], None,
            "non_crime", status, actor_ref, reason, supersedes_decision_id,
        )
    raise ValueError("unknown BP13 classification category")


def catalogue_summary() -> dict[str, int | str]:
    """Small read-only summary for game menus and NPC Director prompts."""
    return {
        "version": _CATALOGUE["catalogue_version"],
        "crime_categories": len(CRIME_CATEGORIES),
        "non_crime_categories": len(NON_CRIME_CATEGORIES),
        "reference_catalogues": 1,
        "iccs_level_1_sections": reference_catalogue_summary()["level_1_sections"],
        "iccs_level_2_divisions": reference_catalogue_summary()["level_2_divisions"],
    }
