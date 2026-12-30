"""Deterministic fictional-canon civilian sleep-routine source.

This source creates plans only for caller-supplied existing civilian person IDs
and their authoritative BP02 residence location references. It creates no
people, households, employment, demographics, movement or activity outcomes.
Callers must persist plans through BP03's owner-scoped routine writer under
NPC Director authority.
"""
from __future__ import annotations

from hashlib import sha256
from typing import Mapping


SOURCE_DATASET_ID = "SW-CIVILIAN-FICTIONAL-CANON-ROUTINES-V1"
SOURCE_VERSION = 1
SOURCE_SEED = "saltwater-civilian-sleep-routines-2026-12-30-v1"
APPROVED_ROUTINE_POLICY_REF = (
    "CHAT-AUTHORIZATION-2026-12-30-FICTIONAL-CANON-PROFILES"
)
RECORDED_BY = "npc-director:main"
WEEKDAYS = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")


def _digest(person_id: int, purpose: str) -> bytes:
    return sha256(
        f"{SOURCE_SEED}|{SOURCE_VERSION}|{person_id}|{purpose}".encode("utf-8")
    ).digest()


def _bounded(person_id: int, purpose: str, upper_exclusive: int) -> int:
    return int.from_bytes(_digest(person_id, purpose)[:8], "big") % upper_exclusive


def build_civilian_sleep_routine_plans(
    eligible_civilian_location_refs: Mapping[int, str],
    *,
    player_person_id: int,
    effective_tick: int,
    eligibility_source_ref: str,
    policy_approval_ref: str = APPROVED_ROUTINE_POLICY_REF,
    excluded_person_ids: tuple[int, ...] = (),
) -> tuple[dict, ...]:
    """Build idempotently sourced BP03 routine-writer payloads.

    The caller must supply only existing, living civilian IDs joined to their
    current BP02-resolved residence locations. The player is always excluded.
    The source intentionally assigns no age, household, relationship,
    occupation, employment or demographic attributes.
    """
    if policy_approval_ref != APPROVED_ROUTINE_POLICY_REF:
        raise PermissionError("civilian sleep routines require the approved fictional-canon policy")
    if not isinstance(eligible_civilian_location_refs, Mapping):
        raise TypeError("authoritative civilian person-to-residence mapping is required")
    if type(player_person_id) is not int or player_person_id <= 0:
        raise ValueError("the authoritative player person ID is required")
    if type(effective_tick) is not int or effective_tick < 0:
        raise ValueError("routine effective tick must be a non-negative integer")
    if (not isinstance(eligibility_source_ref, str)
            or not eligibility_source_ref.strip()
            or len(eligibility_source_ref) > 64):
        raise ValueError("eligibility_source_ref must be non-empty and at most 64 characters")

    excluded = set(excluded_person_ids)
    if any(type(value) is not int or value <= 0 for value in excluded):
        raise ValueError("excluded person IDs must be positive canonical integers")
    excluded.add(player_person_id)

    supplied = dict(eligible_civilian_location_refs)
    if any(type(person_id) is not int or person_id <= 0 for person_id in supplied):
        raise ValueError("civilian person IDs must be positive canonical integers")
    if any(not isinstance(location_ref, str)
           or not location_ref.strip()
           or len(location_ref.strip()) > 200
           for location_ref in supplied.values()):
        raise ValueError("every civilian must have a valid BP02 residence location reference")

    plans = []
    for person_id in sorted(set(supplied) - excluded):
        start_minute = _bounded(person_id, "sleep-start", 240)
        duration_minutes = 420 + _bounded(person_id, "sleep-duration", 121)
        end_minute = start_minute + duration_minutes
        if end_minute >= 1440:
            raise AssertionError("generated sleep routine must end within the same simulation day")
        start = f"{start_minute // 60:02d}:{start_minute % 60:02d}"
        end = f"{end_minute // 60:02d}:{end_minute % 60:02d}"
        source_digest = sha256(
            f"{SOURCE_DATASET_ID}|v{SOURCE_VERSION}|{policy_approval_ref}|"
            f"{eligibility_source_ref}|{person_id}".encode("utf-8")
        ).hexdigest()[:32]
        source_ref = f"{SOURCE_DATASET_ID}:v{SOURCE_VERSION}:{source_digest}"
        plans.append({
            "person_id": person_id,
            "routine_kind": "sleep_period",
            "location_ref": supplied[person_id].strip(),
            "schedule": {
                "timezone": "simulation",
                "days": list(WEEKDAYS),
                "start": start,
                "end": end,
            },
            "effective_tick": effective_tick,
            "end_tick": None,
            "supersedes_routine_id": None,
            "source_ref": source_ref,
            "actor_ref": RECORDED_BY,
            "reason": (
                "Deterministic fictional-canon sleep plan under policy "
                f"{policy_approval_ref}; eligible civilian residence source "
                f"{eligibility_source_ref}; plan only, not proof of attendance or activity."
            ),
        })
    return tuple(plans)
