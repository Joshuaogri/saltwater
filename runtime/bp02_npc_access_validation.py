"""NPC Director's conservative, game-only access-point validation pass.

This is a geometric evidence triage, not a claim that a real door, driveway,
legal right of way, traversable route or vehicle entrance exists. Candidates
must remain unverified until game-specific access evidence is available.
"""
from __future__ import annotations

from collections import Counter


NPC_DIRECTOR = "NPC_DIRECTOR"
GEOMETRY_PASS = "GEOMETRY_REVIEW_PASSED_FRONTAGE_CANDIDATE"
REVIEW_REQUIRED = "NPC_REVIEW_REQUIRED"
NOT_VERIFIED = "NOT_VERIFIED_NO_PHYSICAL_OR_GAMEPLAY_ACCESS_EVIDENCE"


def review_access_points(
    inventory: dict,
    direct_connector_audit: dict,
    topology_audit: dict,
    route_corridor_audit: dict,
) -> dict:
    """Review every generated access locator and preserve uncertainty.

    A geometry pass requires: valid parent/road topology checks, a feasible
    direct connector, a generated route-centreline candidate with no mapped
    building/water intersection, and a frontage (not proximity-only) contact.
    Even a pass is only a frontage candidate for later gameplay routing.
    """
    if inventory.get("operational_approval") is not False:
        raise ValueError("NPC geometric review accepts only non-operational inventory")
    if direct_connector_audit.get("database_write_performed") is not False:
        raise ValueError("NPC geometric review must be read-only")
    if topology_audit.get("database_write_performed") is not False:
        raise ValueError("NPC geometric review must be read-only")
    if route_corridor_audit.get("operational_approval") is not False:
        raise ValueError("NPC geometric review accepts only candidate corridors")

    topology_pass = not topology_audit.get("failed_checks")
    direct_by_access = {
        row["candidate_access_point_id"]: row
        for row in direct_connector_audit.get("connector_candidates", [])
    }
    corridor_by_access = {
        row["candidate_access_point_id"]: row
        for row in route_corridor_audit.get("route_corridors", [])
    }

    results = []
    counts = Counter()
    seen = set()
    for access in sorted(
        inventory.get("access_points", []),
        key=lambda row: row["candidate_access_point_id"],
    ):
        access_id = access["candidate_access_point_id"]
        if access_id in seen:
            raise ValueError(f"Duplicate access-point identity: {access_id}")
        seen.add(access_id)
        direct = direct_by_access.get(access_id)
        corridor = corridor_by_access.get(access_id)

        frontage = bool(
            direct
            and direct.get("geometry_status") == "DIRECT_GEOMETRY_FEASIBLE_UNREVIEWED"
            and direct.get("road_connection_type") == "unclassified_access_location"
            # The direct audit reports the nearest source location, not the
            # frontage-contact classification. That authoritative contact
            # type is carried by the independently checked corridor candidate.
            and direct.get("property_contains_connector") is True
            and direct.get("crosses_origin_building") is False
            and direct.get("crosses_other_building") is False
            and direct.get("crosses_water") is False
        )
        corridor_clear = bool(
            corridor
            and corridor.get("centreline_status") == "UNREVIEWED_GEOMETRIC_CANDIDATE"
            and corridor.get("mapped_obstacle_intersection_state")
                == "NO_INTERSECTION_WITH_MAPPED_BUILDINGS_OR_WATER"
            and not corridor.get("other_building_intersection_ids")
            and not corridor.get("mapped_water_intersection_ids")
            and float(corridor.get("origin_building_interior_intersection_length_m", 0)) <= 0.01
            and corridor.get("connector_type") == "BUILDING_TO_FRONTAGE_CANDIDATE"
            and corridor.get("contact_type") == "FRONTAGE_CANDIDATE"
        )
        passed = topology_pass and frontage and corridor_clear
        status = GEOMETRY_PASS if passed else REVIEW_REQUIRED
        counts[status] += 1
        results.append({
            "access_point_id": access_id,
            "building_id": access.get("building_id"),
            "road_id": access.get("road_link_road_id"),
            "npc_reviewer": NPC_DIRECTOR,
            "geometry_review_status": status,
            "entrance_verification_status": NOT_VERIFIED,
            "pedestrian_access_status": "NOT_ASSESSED",
            "vehicle_access_status": "NOT_ASSESSED",
            "legal_access_status": "NOT_ASSESSED",
            "emergency_egress_status": "NOT_ASSESSED",
            "reason": (
                "Property-contained frontage geometry passed candidate checks; "
                "this is not proof of a built or usable entrance."
                if passed else
                "Insufficient, blocked, proximity-only or incomplete evidence; "
                "retain as unverified and route for further NPC review."
            ),
            "source_point_status": access.get("point_status"),
            "road_link_basis": access.get("road_link_basis"),
            "road_link_status": access.get("road_link_status"),
            "candidate_route_corridor_id": (
                corridor.get("candidate_route_corridor_id") if corridor else None
            ),
        })

    total = len(inventory.get("access_points", []))
    if len(direct_by_access) != total or len(corridor_by_access) != total:
        raise ValueError("Every access point must have exactly one direct and corridor review")
    return {
        "review": "BP02-NPC-DIRECTOR-GEOMETRIC-ACCESS-PRECHECK",
        "review_version": "1.1",
        "reviewer": NPC_DIRECTOR,
        "scope": "fictional game-world geometric evidence only",
        "total_access_points_reviewed": total,
        "geometry_review_passed_frontage_candidates": counts[GEOMETRY_PASS],
        "npc_review_required": counts[REVIEW_REQUIRED],
        "entrances_verified": 0,
        "pedestrian_access_assessed": 0,
        "vehicle_access_assessed": 0,
        "legal_access_assessed": 0,
        "emergency_egress_assessed": 0,
        "topology_checks_passed": topology_pass,
        "records": results,
        "database_write_performed": False,
        "neon_write_performed": False,
        "interpretation": (
            "The NPC Director completed a deterministic geometric pre-screen. "
            "A passed frontage candidate is eligible for later game navigation "
            "review only; it is not a verified entrance or approved pedestrian/"
            "vehicle route. All physical/gameplay access facts remain unverified."
        ),
    }
