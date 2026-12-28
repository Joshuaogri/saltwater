import unittest

from runtime.bp26_custody_detention import receive_handover
from runtime.bp26_justice_bridge import (
    BP26JusticeBridgeError, release_under_court_order, validate_detention_authority,
    create_healthcare_emergency_incident, notify_custody_access_arrangement,
    create_custody_incident_report,
)
from runtime.bp28_courts_outcomes import (
    receive_filing, list_hearing, record_hearing, issue_order,
)


def custody():
    return receive_handover(
        custody_id="CU-COURT", case_ref="CASE-COURT", arrest_ref="AR-COURT",
        person_ref="PERSON-COURT", facility_ref="FAC-1", cell_ref="CELL-1",
        receiving_npc_ref="npc-director:detention-officer",
        arrest_status="COMPLETED", actor_ref="npc-director:booking-officer",
        tick=1, event_id="CU-E1",
    )


def court_order(*, person_ref="PERSON-COURT", order_type="RELEASE"):
    proceeding = receive_filing(
        proceeding_id="COURT-1", court_ref="COURT-A",
        legal_filing_ref="FILING-1", legal_status="FILED",
        charge_ref="CHARGE-1", case_ref="CASE-COURT",
        person_ref=person_ref, actor_ref="npc-director:court-clerk",
        tick=2, event_id="COURT-E1", reason="Filed charge received",
    )
    proceeding = list_hearing(
        proceeding, hearing_ref="HEARING-1", actor_ref="npc-director:court-clerk",
        tick=3, event_id="COURT-E2", reason="Hearing listed",
    )
    proceeding = record_hearing(
        proceeding, outcome="HELD", actor_ref="npc-director:judge",
        tick=4, event_id="COURT-E3", reason="Hearing completed",
    )
    return issue_order(
        proceeding, order_ref="ORDER-1", order_type=order_type,
        actor_ref="npc-director:judge", tick=5, event_id="COURT-E4",
        reason="Court order issued",
    )


class BP26CourtOrderBridgeTests(unittest.TestCase):
    def test_matching_bp28_release_order_releases_bp26_episode(self):
        released = release_under_court_order(
            custody(), court_order(), order_ref="ORDER-1",
            actor_ref="npc-director:release-supervisor", tick=6,
            event_id="CU-E2", reason="Executed court release",
        )
        self.assertEqual(released.status, "RELEASED")
        self.assertIn("ORDER-1", released.events[-1].reason)

    def test_bail_order_is_accepted_as_release_authority(self):
        released = release_under_court_order(
            custody(), court_order(order_type="BAIL"), order_ref="ORDER-1",
            actor_ref="npc-director:release-supervisor", tick=6,
            event_id="CU-E2", reason="Bail conditions satisfied",
        )
        self.assertEqual(released.status, "RELEASED")

    def test_order_for_another_person_or_case_is_rejected(self):
        with self.assertRaisesRegex(BP26JusticeBridgeError, "does not match"):
            release_under_court_order(
                custody(), court_order(person_ref="PERSON-OTHER"),
                order_ref="ORDER-1", actor_ref="npc-director:release-supervisor",
                tick=6, event_id="CU-E2", reason="Wrong person",
            )

    def test_non_release_order_is_not_release_authority(self):
        with self.assertRaisesRegex(BP26JusticeBridgeError, "not a unique bail or release"):
            release_under_court_order(
                custody(), court_order(order_type="OTHER"),
                order_ref="ORDER-1", actor_ref="npc-director:release-supervisor",
                tick=6, event_id="CU-E2", reason="Wrong order type",
            )

    def test_release_cannot_predate_court_order(self):
        with self.assertRaisesRegex(BP26JusticeBridgeError, "before it was issued"):
            release_under_court_order(
                custody(), court_order(), order_ref="ORDER-1",
                actor_ref="npc-director:release-supervisor", tick=4,
                event_id="CU-E2", reason="Premature release",
            )


    def test_detention_authority_requires_effective_bp30_grant(self):
        from runtime.bp26_custody_controls import DetentionAuthority
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        authority = DetentionAuthority(
            authority_ref="DET-AUTH-1",
            decision_maker_ref="npc-director:command-authority",
            scope="custody:CU-COURT", conditions=("review-regularly",),
            start_tick=1, review_due_tick=10, expiry_tick=20,
        )
        register = grant_authority(
            AuthorityRegister(), authority_ref="DET-AUTH-1",
            holder_ref="npc-director:command-authority",
            action="custody_detention", scope_ref="custody:CU-COURT",
            effective_from_tick=1, expires_at_tick=20,
            actor_ref="npc-director:governance-registrar", tick=1,
            event_id="GOV-E1", reason="Detention decision authority granted",
        )
        validated = validate_detention_authority(
            "CU-COURT", authority, register, tick=5,
        )
        self.assertEqual(validated, authority)

    def test_detention_authority_rejects_wrong_scope_and_expiry(self):
        from runtime.bp26_custody_controls import DetentionAuthority
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        authority = DetentionAuthority(
            authority_ref="DET-AUTH-2",
            decision_maker_ref="npc-director:command-authority",
            scope="custody:CU-COURT", conditions=(),
            start_tick=1, review_due_tick=10, expiry_tick=20,
        )
        wrong_scope = grant_authority(
            AuthorityRegister(), authority_ref="DET-AUTH-2",
            holder_ref="npc-director:command-authority",
            action="custody_detention", scope_ref="custody:CU-OTHER",
            effective_from_tick=1, expires_at_tick=20,
            actor_ref="npc-director:governance-registrar", tick=1,
            event_id="GOV-E2", reason="Wrong custody scope",
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "BP30 has no effective grant"):
            validate_detention_authority("CU-COURT", authority, wrong_scope, tick=5)
        correct_scope = grant_authority(
            AuthorityRegister(), authority_ref="DET-AUTH-2",
            holder_ref="npc-director:command-authority",
            action="custody_detention", scope_ref="custody:CU-COURT",
            effective_from_tick=1, expires_at_tick=20,
            actor_ref="npc-director:governance-registrar", tick=1,
            event_id="GOV-E3", reason="Correct custody scope",
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "expired"):
            validate_detention_authority("CU-COURT", authority, correct_scope, tick=20)

    def test_detention_authority_rejects_revoked_bp30_grant(self):
        from runtime.bp26_custody_controls import DetentionAuthority
        from runtime.bp30_governance import (
            AuthorityRegister, grant_authority, revoke_authority,
        )
        authority = DetentionAuthority(
            authority_ref="DET-AUTH-3",
            decision_maker_ref="npc-director:command-authority",
            scope="custody:CU-COURT", conditions=(),
            start_tick=1, review_due_tick=10,
        )
        register = grant_authority(
            AuthorityRegister(), authority_ref="DET-AUTH-3",
            holder_ref="npc-director:command-authority",
            action="custody_detention", scope_ref="custody:CU-COURT",
            effective_from_tick=1, expires_at_tick=None,
            actor_ref="npc-director:governance-registrar", tick=1,
            event_id="GOV-E4", reason="Detention decision authority granted",
        )
        register = revoke_authority(
            register, authority_ref="DET-AUTH-3",
            actor_ref="npc-director:governance-registrar", tick=4,
            event_id="GOV-E5", reason="Authority withdrawn",
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "BP30 has no effective grant"):
            validate_detention_authority("CU-COURT", authority, register, tick=5)


    def test_detention_authority_requires_review_at_deadline(self):
        from runtime.bp26_custody_controls import DetentionAuthority
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        authority = DetentionAuthority(
            authority_ref="DET-AUTH-4",
            decision_maker_ref="npc-director:command-authority",
            scope="custody:CU-COURT", conditions=(),
            start_tick=1, review_due_tick=10,
        )
        register = grant_authority(
            AuthorityRegister(), authority_ref="DET-AUTH-4",
            holder_ref="npc-director:command-authority",
            action="custody_detention", scope_ref="custody:CU-COURT",
            effective_from_tick=1, expires_at_tick=None,
            actor_ref="npc-director:governance-registrar", tick=1,
            event_id="GOV-E6", reason="Detention decision authority granted",
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "review is due"):
            validate_detention_authority("CU-COURT", authority, register, tick=10)
        due_authority = DetentionAuthority(
            authority_ref="DET-AUTH-4",
            decision_maker_ref="npc-director:command-authority",
            scope="custody:CU-COURT", conditions=(),
            start_tick=1, review_due_tick=10, status="REVIEW_DUE",
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "before its deadline"):
            validate_detention_authority("CU-COURT", due_authority, register, tick=9)


    def test_emergency_healthcare_event_routes_reference_only_to_bp12(self):
        from runtime.bp26_custody_controls import HealthcareEvent
        class IncidentService:
            def __init__(self):
                self.call = None
            def create(self, credential, **kwargs):
                self.call = (credential, kwargs)
                return 812
        service = IncidentService()
        event = HealthcareEvent(
            event_ref="HEALTH-1", concern_ref="CONCERN-1",
            actor_ref="npc-director:healthcare-officer", tick=7,
            response="urgent assessment required",
            referral_ref="REFERRAL-1", emergency=True,
        )
        incident_id = create_healthcare_emergency_incident(
            service, "bp12-test-credential", "CU-HEALTH-1", event,
        )
        self.assertEqual(incident_id, 812)
        credential, args = service.call
        self.assertEqual(credential, "bp12-test-credential")
        self.assertEqual(args["source_type"], "system")
        self.assertEqual(args["source_record_id"], "bp26:CU-HEALTH-1:HEALTH-1")
        self.assertEqual(args["severity_code"], "high")
        self.assertNotIn("urgent assessment required", args["narrative"])
        self.assertIn("referral_ref=REFERRAL-1", args["narrative"])

    def test_non_emergency_healthcare_event_cannot_create_bp12_incident(self):
        from runtime.bp26_custody_controls import HealthcareEvent
        event = HealthcareEvent(
            event_ref="HEALTH-2", concern_ref="CONCERN-2",
            actor_ref="npc-director:healthcare-officer", tick=8,
            response="routine referral", emergency=False,
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "only an emergency"):
            create_healthcare_emergency_incident(
                object(), "credential", "CU-HEALTH-2", event,
            )


    def test_access_arrangement_sends_reference_only_bp41_notice(self):
        from types import SimpleNamespace
        from uuid import uuid4
        from runtime.bp26_custody_controls import AccessArrangement
        class Mailbox:
            def __init__(self):
                self.call = None
            def send(self, recipient_ref, subject, body, *, actor_ref):
                self.call = (recipient_ref, subject, body, actor_ref)
                return SimpleNamespace(message_id=uuid4())
        mailbox = Mailbox()
        arrangement = AccessArrangement(
            arrangement_ref="ACCESS-1", kind="LEGAL",
            authority_ref="ACCESS-AUTH-1", status="APPROVED",
            effective_from_tick=10, effective_until_tick=20,
            restriction_ref="RESTRICTION-1", recipient_ref="person:legal-representative",
        )
        message_id = notify_custody_access_arrangement(
            mailbox, arrangement, actor_ref="player:primary",
        )
        recipient, subject, body, actor = mailbox.call
        self.assertEqual(recipient, "person:legal-representative")
        self.assertIn("approved", subject)
        self.assertIn("ACCESS-1", body)
        self.assertIn("ACCESS-AUTH-1", body)
        self.assertNotIn("detainee", body.lower())
        self.assertEqual(actor, "player:primary")
        self.assertTrue(message_id)

    def test_access_arrangement_requires_bp41_recipient_and_mailbox(self):
        from runtime.bp26_custody_controls import AccessArrangement
        arrangement = AccessArrangement(
            arrangement_ref="ACCESS-2", kind="VISIT",
            authority_ref="ACCESS-AUTH-2", status="APPROVED",
            effective_from_tick=10,
        )
        with self.assertRaisesRegex(BP26JusticeBridgeError, "notification recipient"):
            notify_custody_access_arrangement(object(), arrangement, actor_ref="player:primary")


    def test_custody_complaint_injury_and_force_reports_route_to_bp12(self):
        from runtime.bp26_custody_controls import CustodyIncident
        class IncidentService:
            def __init__(self):
                self.calls = []
            def create(self, credential, **kwargs):
                self.calls.append((credential, kwargs))
                return 900 + len(self.calls)
        service = IncidentService()
        for index, kind in enumerate(("COMPLAINT", "INJURY", "FORCE"), start=1):
            incident = CustodyIncident(
                event_ref=f"INC-{index}", kind=kind,
                actor_ref="npc-director:custody-supervisor", tick=index,
                source_ref=f"source-{index}", basis_ref=f"basis-{index}",
            )
            result = create_custody_incident_report(
                service, "bp12-test-credential", "CU-INCIDENT", incident,
            )
            self.assertEqual(result, 900 + index)
        priorities = [call[1]["priority"] for call in service.calls]
        severities = [call[1]["severity_code"] for call in service.calls]
        self.assertEqual(priorities, [3, 2, 1])
        self.assertEqual(severities, ["moderate", "high", "critical"])
        self.assertTrue(all("source_ref=source-" in call[1]["narrative"] for call in service.calls))

if __name__ == "__main__":
    unittest.main()
