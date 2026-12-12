import unittest

from runtime.bp10_access_point_review import (
    AUTO_APPROVAL_READY,
    REVIEW_REQUIRED,
    review_access_point,
    review_batch,
    review_summary,
)


def eligible_candidate():
    return {
        "source_id": "SWA-TEST-ACCESS-01",
        "operational_status": "ACTIVE_IN_GAME",
        "record": {
            "canonical": True,
            "building_id": "SWB-TEST-BUILDING-01",
            "point_status": "VERIFIED_ACCESS_POINT",
            "road_link_status": "VERIFIED_TRAVERSABLE_CONNECTION",
            "access_type": "public_entrance",
            "access_modes": ["pedestrian", "vehicle"],
            "control_type": "uncontrolled_public",
            "availability_state": "available",
            "accessibility_state": "assessed",
            "emergency_egress_state": "assessed",
        },
    }


def eligible_evidence():
    return {
        "physical_inspection_ref": "inspection:SW-TEST-001",
        "legal_access_instrument_ref": "legal:SW-TEST-001",
        "traversable_route_ref": "route:SW-TEST-001",
        "source_record_ref": "bp04:SW-TEST-001",
        "physical_access_state": "verified_pass",
        "legal_access_state": "authorised",
        "route_state": "verified_traversable",
        "effective_from_tick": 0,
        "effective_to_tick": None,
        "conflict_detected": False,
        "restricted_or_emergency_only": False,
        "blocked": False,
    }


def eligible_delegation():
    return {
        "active": True,
        "permitted_action": "approve_patrol_access_node_connector",
        "scope_kind": "geography_release",
        "scope_ref": "SW-BP02-OPERATIONAL-GEOGRAPHY-V1",
        "effective_from_tick": 0,
        "effective_to_tick": None,
        "suspended": False,
        "revoked": False,
    }


class BP10AccessPointReviewTests(unittest.TestCase):
    def test_fully_evidenced_candidate_is_ready_for_automatic_approval(self):
        result = review_access_point(
            eligible_candidate(),
            evidence=eligible_evidence(),
            bp30_delegation=eligible_delegation(),
            effective_tick=1,
        )
        self.assertEqual(result.outcome, AUTO_APPROVAL_READY)
        self.assertEqual(result.reason_codes, ())

    def test_generated_proximity_candidate_is_exception_not_approved(self):
        candidate = {
            "source_id": "SWA-GENERATED-01",
            "operational_status": "ACTIVE_IN_GAME",
            "record": {
                "canonical": True,
                "building_id": "SWB-01",
                "point_status": "UNREVIEWED_BUILDING_BOUNDARY_CANDIDATE",
                "road_link_status": "UNREVIEWED_PROXIMITY_ONLY_NOT_A_CONFIRMED_ROUTE",
                "access_type": "unknown",
                "access_modes": [],
                "control_type": "unknown",
                "availability_state": "not_assessed",
                "accessibility_state": "not_assessed",
                "emergency_egress_state": "not_assessed",
            },
        }
        result = review_access_point(
            candidate, evidence=eligible_evidence(),
            bp30_delegation=eligible_delegation(), effective_tick=1,
        )
        self.assertEqual(result.outcome, REVIEW_REQUIRED)
        self.assertIn("PHYSICAL_ACCESS_POINT_NOT_VERIFIED", result.reason_codes)
        self.assertIn("ROAD_CONNECTION_NOT_VERIFIED", result.reason_codes)

    def test_missing_delegation_prevents_automatic_approval(self):
        result = review_access_point(
            eligible_candidate(), evidence=eligible_evidence(),
            bp30_delegation=None, effective_tick=1,
        )
        self.assertEqual(result.outcome, REVIEW_REQUIRED)
        self.assertIn("BP30_STANDING_DELEGATION_MISSING_OR_INACTIVE", result.reason_codes)

    def test_expired_or_conflicting_evidence_is_exception(self):
        evidence = eligible_evidence()
        evidence["effective_to_tick"] = 1
        evidence["conflict_detected"] = True
        result = review_access_point(
            eligible_candidate(), evidence=evidence,
            bp30_delegation=eligible_delegation(), effective_tick=1,
        )
        self.assertEqual(result.outcome, REVIEW_REQUIRED)
        self.assertIn("EVIDENCE_EXPIRED", result.reason_codes)
        self.assertIn("CONFLICTING_SOURCE_EVIDENCE", result.reason_codes)

    def test_batch_reviews_every_candidate_and_is_stably_sorted(self):
        first = eligible_candidate()
        second = eligible_candidate()
        first["source_id"] = "SWA-Z"
        second["source_id"] = "SWA-A"
        results = review_batch([first, second], effective_tick=1)
        self.assertEqual([r.access_point_source_id for r in results], ["SWA-A", "SWA-Z"])
        summary = review_summary(results)
        self.assertEqual(summary["reviewed"], 2)
        self.assertEqual(summary["npc_review_required"], 2)
        self.assertEqual(summary["auto_approval_ready"], 0)

    def test_duplicate_ids_are_rejected(self):
        candidate = eligible_candidate()
        with self.assertRaisesRegex(ValueError, "duplicate"):
            review_batch([candidate, candidate], effective_tick=1)

    def test_invalid_tick_is_rejected(self):
        with self.assertRaises(ValueError):
            review_access_point(eligible_candidate(), effective_tick=-1)


if __name__ == "__main__":
    unittest.main()
