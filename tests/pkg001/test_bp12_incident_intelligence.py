import unittest

from runtime.bp12_incident_supervision import BP12IncidentSupervisor


class Writer:
    def __init__(self):
        self.calls = []

    def record(self, *args, **kwargs):
        self.calls.append(kwargs)
        return 700 + len(self.calls)


def make_service():
    assessments, decisions, handovers = Writer(), Writer(), Writer()
    selected = []
    def select_commander(*, exclude_ref, purpose):
        selected.append((exclude_ref, purpose))
        return "npc:independent-reviewer" if purpose == "post_incident_review" else "npc:partner-commander"
    service = BP12IncidentSupervisor(
        assessment_writer=assessments, decision_writer=decisions,
        handover_writer=handovers, select_commander=select_commander,
    )
    return service, decisions, selected


class BP12IncidentIntelligenceTests(unittest.TestCase):
    def test_related_incidents_require_strong_evidence_and_never_merge(self):
        service, decisions, _ = make_service()
        rows = [
            {"incident_id": 1, "status": "ACTIVE_MANAGEMENT", "location_ref": "road:7",
             "category_code": "collision", "received_tick": 10},
            {"incident_id": 2, "status": "ACTIVE_MANAGEMENT", "location_ref": "road:7",
             "category_code": "collision", "received_tick": 12},
        ]
        result = service.detect_related_incidents([{"incidents": rows}], tick=13)
        self.assertEqual(result[0]["incident_ids"], [1, 2])
        self.assertFalse(result[0]["automatic_merge"])
        self.assertEqual(decisions.calls[0]["decision_type"], "RELATED_INCIDENT_CANDIDATES_IDENTIFIED")

    def test_related_incidents_do_not_link_on_weak_similarity(self):
        service, decisions, _ = make_service()
        rows = [
            {"incident_id": 1, "status": "ACTIVE_MANAGEMENT", "location_ref": "road:7",
             "category_code": "collision", "received_tick": 10},
            {"incident_id": 2, "status": "ACTIVE_MANAGEMENT", "location_ref": "road:8",
             "category_code": "collision", "received_tick": 10},
        ]
        self.assertEqual(service.detect_related_incidents([{"incidents": rows}], tick=13), [])
        self.assertEqual(decisions.calls, [])

    def test_performance_monitor_records_only_explicit_overdue_signals(self):
        service, decisions, _ = make_service()
        result = service.monitor_performance([{
            "incident_id": 9, "status": "RECEIVED", "received_tick": 2,
            "updated_tick": 2,
        }], tick=7)
        self.assertEqual(result[0]["exceptions"], ["NO_DISPATCH_RECORDED", "STALE_INCIDENT_UPDATE"])
        self.assertEqual(decisions.calls[0]["decision_type"], "INCIDENT_PERFORMANCE_EXCEPTION_RECORDED")

    def test_performance_monitor_ignores_terminal_incidents(self):
        service, decisions, _ = make_service()
        self.assertEqual(service.monitor_performance([{
            "incident_id": 9, "status": "CLOSED", "received_tick": 0,
        }], tick=100), [])
        self.assertEqual(decisions.calls, [])

    def test_post_incident_review_requires_closed_case_and_independent_npc(self):
        service, decisions, selected = make_service()
        result = service.review_closed_incidents([{
            "incident": {"incident_id": 11, "status": "CLOSED",
                         "commander_ref": "npc:outgoing"},
            "outcome_summary": "Incident resolved; no further police action.",
            "source_refs": ["bp11:dispatch:2", "bp10:activity:8"],
            "findings": "Response was timely.",
            "lessons": "Retain current deployment approach.",
        }], tick=40)
        self.assertEqual(result[0]["reviewer_ref"], "npc:independent-reviewer")
        self.assertEqual(selected[0], ("npc:outgoing", "post_incident_review"))
        self.assertEqual(decisions.calls[0]["decision_type"], "POST_INCIDENT_REVIEW_RECORDED")

    def test_post_incident_review_rejects_open_incident(self):
        service, decisions, _ = make_service()
        with self.assertRaises(ValueError):
            service.review_closed_incidents([{
                "incident": {"incident_id": 11, "status": "ACTIVE_MANAGEMENT"},
                "outcome_summary": "Still active",
            }], tick=40)
        self.assertEqual(decisions.calls, [])

    def test_interagency_request_requires_available_canonical_partner(self):
        service, decisions, _ = make_service()
        result = service.coordinate_agencies([{
            "incident_id": 12,
            "agency": {"agency_ref": "agency:fire", "availability": "AVAILABLE",
                       "service_type": "fire_and_rescue"},
            "request_reason": "Rescue support required.",
        }], tick=50)
        self.assertEqual(result[0]["status"], "REQUESTED")
        self.assertEqual(decisions.calls[0]["decision_type"], "INTERAGENCY_ASSISTANCE_REQUESTED")

    def test_interagency_request_rejects_unavailable_partner(self):
        service, decisions, _ = make_service()
        with self.assertRaises(ValueError):
            service.coordinate_agencies([{
                "incident_id": 12,
                "agency": {"agency_ref": "agency:medical", "availability": "UNAVAILABLE",
                           "service_type": "ambulance"},
                "request_reason": "Medical support required.",
            }], tick=50)
        self.assertEqual(decisions.calls, [])

    def test_partner_updates_require_source_provenance(self):
        service, decisions, _ = make_service()
        result = service.record_agency_updates([{
            "incident_id": 12, "agency_ref": "agency:fire",
            "status": "ON_SCENE", "source_ref": "partner-feed:fire:123",
        }], tick=55)
        self.assertEqual(result[0]["status"], "ON_SCENE")
        self.assertEqual(decisions.calls[0]["decision_type"], "INTERAGENCY_ASSISTANCE_STATUS_UPDATED")
        with self.assertRaises(ValueError):
            service.record_agency_updates([{
                "incident_id": 12, "agency_ref": "agency:fire",
                "status": "COMPLETED",
            }], tick=56)


if __name__ == "__main__":
    unittest.main()
