"""Pure deterministic mapping for the Saltwater opening police cohort.

This module intentionally has no database-driver dependency so the exact same
SHA-256 allocation contract can be tested in the lightweight fast-feedback job.
"""
from __future__ import annotations

import hashlib
from typing import Any


def sha(salt: str, candidate_ref: str) -> str:
    return hashlib.sha256(f"{salt}|{candidate_ref}".encode("ascii")).hexdigest()


def expected_mapping(category_data: dict[str, Any], salts: dict[str, str]) -> dict[str, dict[str, Any]]:
    categories = {row["candidate_ref"]: row["personnel_category"] for row in category_data["records"]}
    sworn = [ref for ref, category in categories.items() if category == "sworn_officer"]
    civilian = [ref for ref, category in categories.items() if category == "civilian_employee"]
    if (len(categories), len(sworn), len(civilian)) != (500, 418, 82):
        raise SystemExit("Category overlay does not reconcile to 500 (418 sworn, 82 civilian)")

    sworn_order = sorted(sworn, key=lambda ref: (sha(salts["sworn_posts"], ref), ref))
    civilian_order = sorted(civilian, key=lambda ref: (sha(salts["civilian_posts"], ref), ref))
    result: dict[str, dict[str, Any]] = {}

    def assign_posts(
        candidates: list[str],
        category: str,
        groups: list[tuple[str, str, int, str | None, str | None, str]],
    ) -> None:
        offset = 0
        for position_id, unit_id, count, classification_code, qualification_ref, salt_key in groups:
            for slot_no in range(1, count + 1):
                ref = candidates[offset]
                offset += 1
                result[ref] = {
                    "candidate_ref": ref,
                    "personnel_category": category,
                    "allocation_role": "unit_post",
                    "position_id": position_id,
                    "unit_id": unit_id,
                    "slot_no": slot_no,
                    "classification_code": classification_code,
                    "opening_qualification_ref": qualification_ref,
                    "allocation_salt_key": salt_key,
                }
        if offset != len(candidates):
            raise SystemExit("Allocation quota does not consume the candidate group exactly")

    assign_posts(
        sworn_order[:200],
        "sworn_officer",
        [
            ("SWPS-POS-PATROL", "SWPS-UNIT-PATROL", 150, None, "SWPS-QUAL-PATROL-OPERATIONS", "sworn_posts"),
            ("SWPS-POS-TRAFFIC", "SWPS-UNIT-TRAFFIC", 20, None, "SWPS-QUAL-TRAFFIC-OPERATIONS", "sworn_posts"),
            ("SWPS-POS-PORT", "SWPS-UNIT-PORT", 15, None, "SWPS-QUAL-PORT-OPERATIONS", "sworn_posts"),
            ("SWPS-POS-PUBLICORDER", "SWPS-UNIT-PUBLICORDER", 15, None, "SWPS-QUAL-PUBLIC-ORDER", "sworn_posts"),
        ],
    )

    remaining = sworn_order[200:]
    reserve_order = sorted(remaining, key=lambda ref: (sha(salts["sworn_reserve"], ref), ref))
    for ref in reserve_order[:20]:
        result[ref] = {
            "candidate_ref": ref, "personnel_category": "sworn_officer",
            "allocation_role": "reserve", "position_id": None, "unit_id": None,
            "slot_no": None, "classification_code": None,
            "allocation_salt_key": "sworn_reserve",
        }

    progression_order = sorted(
        reserve_order[20:],
        key=lambda ref: (sha(salts["sworn_qualification_posts"], ref), ref),
    )
    assign_posts(
        progression_order[:88],
        "sworn_officer",
        [
            ("SWPS-POS-INVESTIGATOR", "SWPS-UNIT-GENINV", 48, None, "SWPS-QUAL-INVESTIGATIVE-PRACTICE", "sworn_qualification_posts"),
            ("SWPS-POS-SAFEGUARD", "SWPS-UNIT-SAFE", 20, None, "SWPS-QUAL-SAFEGUARDING-PRACTICE", "sworn_qualification_posts"),
            ("SWPS-POS-TRAINING", "SWPS-UNIT-ACADEMY", 10, None, "SWPS-QUAL-TRAINING-DELIVERY", "sworn_qualification_posts"),
            ("SWPS-POS-CUSTODY", "SWPS-UNIT-CUSTODY", 10, None, "SWPS-QUAL-CUSTODY-PRACTICE", "sworn_qualification_posts"),
        ],
    )
    for ref in progression_order[88:]:
        result[ref] = {
            "candidate_ref": ref, "personnel_category": "sworn_officer",
            "allocation_role": "progression_pool", "position_id": None, "unit_id": None,
            "slot_no": None, "classification_code": None,
            "allocation_salt_key": "sworn_reserve",
        }

    assign_posts(
        civilian_order,
        "civilian_employee",
        [
            ("SWPS-POS-CALLHANDLER", "SWPS-UNIT-CALLTAKE", 20, "CALL_HANDLER", None, "civilian_posts"),
            ("SWPS-POS-DISPATCHER", "SWPS-UNIT-DISPATCH", 20, "DISPATCHER", None, "civilian_posts"),
            ("SWPS-POS-ANALYST", "SWPS-UNIT-CRIMEAN", 25, "INTELLIGENCE_ANALYST", None, "civilian_posts"),
            ("SWPS-POS-RECRUIT", "SWPS-UNIT-RECRUIT", 5, "RECRUITMENT_OFFICER", None, "civilian_posts"),
            ("SWPS-POS-RESOURCE", "SWPS-UNIT-FLEET", 7, "RESOURCE_OFFICER", None, "civilian_posts"),
            ("SWPS-POS-RECORDS", "SWPS-UNIT-RECORDS", 5, "RECORDS_OFFICER", None, "civilian_posts"),
        ],
    )
    return result


def require_academy_staffing_reconciled(academy_data: dict[str, Any], allocation_data: dict[str, Any]) -> None:
    """Fail closed while the pre-Academy staffing lottery conflicts with BP05's 34 civilian Academy incumbents."""
    if academy_data.get("crosswalk_count") == 34 and allocation_data.get("academy_staffing_reconciled") is not True:
        raise SystemExit(
            "BP08 staffing allocation blocked: 34 Academy civilian identities are mapped into the 500-person cohort, "
            "but Academy posts and civilian classification slots are not reconciled. Do not assign these candidates "
            "to the six non-Academy civilian classifications or allocate the 10 Training Officer posts to sworn staff."
        )
