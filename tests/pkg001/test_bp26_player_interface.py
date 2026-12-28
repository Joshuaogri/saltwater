import json
import unittest

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel, RuntimeState
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP26PlayerCommandTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(self.kernel, PlayerProfile("player-1", "Saltwater Player"))
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def _completed_arrest(self, arrest_id):
        self.assertTrue(self.interface.execute(
            f'arrest consider {arrest_id} CASE-1 PERSON-1 SOURCE-1 AUTH-1 "Fictional grounds"'
        ).ok)
        self.assertTrue(self.interface.execute(
            f'arrest decide {arrest_id} AUTHORISED DEC-{arrest_id} "NPC decision"'
        ).ok)
        self.assertTrue(self.interface.execute(
            f'arrest execute {arrest_id} COMPLETED "NPC completed arrest"'
        ).ok)

    def test_custody_intake_and_show_require_arrest_case_person_and_record_grants(self):
        self._completed_arrest("AR-SECURE")
        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: action == "bp26.custody.intake"
        )
        denied = self.interface.execute("custody intake CU-DENIED AR-SECURE FAC-1 CELL-1")
        self.assertFalse(denied.ok)
        self.assertIn("BP42 access denied", denied.message)
        self.assertNotIn("CU-DENIED", self.interface._custody_records)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        created = self.interface.execute("custody intake CU-SECURE AR-SECURE FAC-1 CELL-1")
        self.assertTrue(created.ok, created.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource == "custody:CU-SECURE"
            )
        )
        denied_person = self.interface.execute("custody show CU-SECURE")
        self.assertFalse(denied_person.ok)
        self.assertIn("BP42 access denied", denied_person.message)

        self.interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "read" and resource in {
                    "custody:CU-SECURE", "case:CASE-1", "arrest:AR-SECURE"
                }
            )
        )
        denied_person = self.interface.execute("custody show CU-SECURE")
        self.assertFalse(denied_person.ok)
        self.assertIn("BP42 access denied", denied_person.message)

        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        shown = self.interface.execute("custody show CU-SECURE")
        self.assertTrue(shown.ok, shown.message)

    def test_bp25_handover_welfare_contact_transfer_and_release(self):
        self._completed_arrest("AR-CU-1")
        intake = self.interface.execute("custody intake CU-1 AR-CU-1 FAC-1 CELL-1")
        self.assertTrue(intake.ok, intake.message)
        handover = [
            item["value"]["status"] for item in self.interface._bp26_get("CU-1").control_records
            if item["kind"] == "HANDOVER" and item["reference"] == "CU-1:handover"
        ]
        self.assertEqual(handover, ["OFFERED", "ARRIVED", "ACCEPTED"])
        self.assertTrue(self.interface.execute('custody check CU-1 CHECK-1 COMPLETED "Routine welfare check"').ok)
        self.assertTrue(self.interface.execute("custody contact CU-1 CONTACT-1 ALLOWED").ok)
        self.assertTrue(self.interface.execute('custody transfer CU-1 FAC-2 TRANSFER-AUTH "Move to receiving facility"').ok)
        self.assertTrue(self.interface.execute('custody resolve CU-1 ACCEPTED FAC-2 CELL-2 TRANSFER-AUTH "Receiving NPC accepted"').ok)
        shown = self.interface.execute("custody show CU-1")
        self.assertIn("TRANSFERRED", shown.message)
        self.assertIn("CHECK-1:COMPLETED", shown.message)
        self.assertIn("CONTACT-1", shown.message)
        self.assertIn("npc-director:detention-officer", shown.message)

        self._completed_arrest("AR-CU-2")
        self.assertTrue(self.interface.execute("custody intake CU-2 AR-CU-2 FAC-1 CELL-3").ok)
        from runtime.bp28_courts_outcomes import (
            receive_filing, list_hearing, record_hearing, record_verdict, issue_order,
        )
        base_tick = self.kernel.status().world_tick
        proceeding = receive_filing(
            proceeding_id="COURT-CU-2", court_ref="COURT-1",
            legal_filing_ref="FILING-CU-2", legal_status="FILED",
            charge_ref="CHARGE-CU-2", case_ref="CASE-1", person_ref="PERSON-1",
            actor_ref="npc-director:court-clerk", tick=base_tick,
            event_id="COURT-CU-2:received", reason="Fictional BP27 filing received",
        )
        proceeding = list_hearing(
            proceeding, hearing_ref="HEARING-CU-2",
            actor_ref="npc-director:court-clerk", tick=base_tick,
            event_id="COURT-CU-2:hearing-listed", reason="Court listed hearing",
        )
        proceeding = record_hearing(
            proceeding, outcome="HELD", actor_ref="npc-director:judge",
            tick=base_tick, event_id="COURT-CU-2:hearing-held",
            reason="Hearing completed",
        )
        from runtime.bp28_court_store import PostgresBP28CourtStore
        from runtime.bp38_record_store import InMemoryRecordStore
        court_records = InMemoryRecordStore()
        self.interface.court_store = PostgresBP28CourtStore(
            court_records, actor_ref="npc-director:main",
        )
        self.interface._court_save(proceeding)
        class FakeAuthorityRegister:
            def require_authority(self, **kwargs):
                return True
        self.interface.bp30_authority_register_resolver = lambda: FakeAuthorityRegister()
        authority_tick = self.kernel.status().world_tick + 1
        authority_payload = {
            "authority_ref": "AUTH-CU-2",
            "decision_maker_ref": "npc-director:main",
            "scope": "custody:CU-2",
            "conditions": [],
            "start_tick": 0,
            "review_due_tick": authority_tick + 100,
            "expiry_tick": None,
            "status": "ACTIVE",
        }
        authority_result = self.interface.execute(
            "custody control CU-2 AUTHORITY " + json.dumps(json.dumps(authority_payload))
        )
        self.assertTrue(authority_result.ok, authority_result.message)
        attendance = self.interface.execute(
            "custody control CU-2 ATTENDANCE " + json.dumps(json.dumps({
                "attendance_ref": "ATT-COURT-CU-2",
                "attendance_kind": "COURT",
                "source_ref": "COURT-CU-2",
                "hearing_ref": "HEARING-CU-2",
                "authority_ref": "AUTH-CU-2",
            }))
        )
        self.assertTrue(attendance.ok, attendance.message)
        self.assertIn("IN_ATTENDANCE", self.interface.execute("custody show CU-2").message)
        proceeding = record_verdict(
            proceeding, verdict="NOT_GUILTY", judicial_decision_ref="JUDGMENT-CU-2",
            actor_ref="npc-director:judge", tick=base_tick,
            event_id="COURT-CU-2:verdict", reason="Court recorded acquittal",
        )
        proceeding = issue_order(
            proceeding, order_ref="RELEASE-AUTH", order_type="RELEASE",
            actor_ref="npc-director:judge", tick=base_tick,
            event_id="COURT-CU-2:release-order", reason="Court ordered release",
        )
        self.interface._court_save(proceeding)
        self.interface._court_proceedings.clear()
        return_tick = self.kernel.status().world_tick + 1
        from runtime.bp26_custody_controls import CustodyCellProfile
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility_ref=facility, cell_ref=cell, capacity=2, occupied=0,
            staffing_count=1, accessible=True, separation_groups=(),
            unavailable=False, source_ref="BP04:CELL:" + cell,
            verified_tick=return_tick,
        )
        self.interface.bp26_placement_requirements_resolver = lambda person: {
            "required_accessibility": False,
            "prohibited_separation_groups": (),
            "source_refs": ("BP03:PERSON:PERSON-1",),
            "verified_tick": return_tick,
        }
        returned = self.interface.execute(
            "custody control CU-2 ATTENDANCE_RETURN " + json.dumps(json.dumps({
                "attendance_ref": "ATT-COURT-CU-2",
                "return_cell_ref": "CELL-3",
            }))
        )
        self.assertTrue(returned.ok, returned.message)
        self.assertIn("HELD", self.interface.execute("custody show CU-2").message)
        released = self.interface.execute(
            'custody release CU-2 RELEASE-AUTH "Court order received"'
        )
        self.assertTrue(released.ok, released.message)
        self.assertIn("RELEASED", self.interface.execute("custody show CU-2").message)
        listing = self.interface.execute("custody list")
        self.assertIn("CU-1", listing.message)
        self.assertIn("CU-2", listing.message)


    def test_custody_release_rejects_arbitrary_authority_reference(self):
        self._completed_arrest("AR-RELEASE-ORDER")
        self.assertTrue(self.interface.execute(
            "custody intake CU-RELEASE-ORDER AR-RELEASE-ORDER FAC-1 CELL-1"
        ).ok)
        denied = self.interface.execute(
            'custody release CU-RELEASE-ORDER RELEASE-AUTH "Unverified release authority"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("BP28 issued bail or release order is required", denied.message)
        self.assertIn("HELD", self.interface.execute(
            "custody show CU-RELEASE-ORDER"
        ).message)


    def test_bp12_dispatch_acknowledgement_and_healthcare_outcome_are_source_resolved(self):
        class FakeBP12IncidentService:
            status = "RECEIVED"
            resolution_code = None
            closure_reason = None

            def create(self, credential, **kwargs):
                self.asserted_credential = credential
                return 42

            def inspect(self, credential, incident_id):
                if credential != "bp12-test-credential" or incident_id != 42:
                    raise PermissionError("BP12 test access denied")
                return {
                    "incident_id": incident_id,
                    "status": self.status,
                    "resolution_code": self.resolution_code,
                    "closure_reason": self.closure_reason,
                }

        self._completed_arrest("AR-BP12")
        self.assertTrue(self.interface.execute(
            "custody intake CU-BP12 AR-BP12 FAC-1 CELL-1"
        ).ok)
        service = FakeBP12IncidentService()
        self.interface.bp12_incident_service = service
        self.interface.bp12_credential_provider = lambda actor: "bp12-test-credential"
        incident_tick = self.kernel.status().world_tick + 1
        incident = {
            "event_ref": "BP12-EVENT-1",
            "kind": "INJURY",
            "actor_ref": "npc-director:custody-controller",
            "tick": incident_tick,
            "source_ref": "BP25:ARREST:AR-BP12",
            "basis_ref": "BP26:WELFARE:BP12-EVENT-1",
        }
        created = self.interface.execute(
            "custody control CU-BP12 CUSTODY_INCIDENT " + json.dumps(json.dumps(incident))
        )
        self.assertTrue(created.ok, created.message)
        linked = self.interface._bp26_get("CU-BP12")
        self.assertTrue(any(
            item.get("kind") == "BP12_INCIDENT_LINK"
            and item.get("value", {}).get("incident_id") == 42
            for item in linked.control_records
        ))

        service.status = "ALLOCATED"
        early_ack = self.interface.execute(
            'custody control CU-BP12 BP12_ACK "{\\"event_ref\\":\\"BP12-EVENT-1\\"}"'
        )
        self.assertFalse(early_ack.ok)
        self.assertIn("dispatch acknowledgement", early_ack.message.lower())

        service.status = "DISPATCHED"
        ack = self.interface.execute(
            'custody control CU-BP12 BP12_ACK "{\\"event_ref\\":\\"BP12-EVENT-1\\"}"'
        )
        self.assertTrue(ack.ok, ack.message)
        service.status = "RESOLVED"
        service.resolution_code = "MEDICAL_COMPLETE"
        service.closure_reason = "Responder completed healthcare referral"
        outcome = self.interface.execute(
            'custody control CU-BP12 BP12_OUTCOME "{\\"event_ref\\":\\"BP12-EVENT-1\\"}"'
        )
        self.assertTrue(outcome.ok, outcome.message)
        final = self.interface._bp26_get("CU-BP12")
        kinds = [item.get("kind") for item in final.control_records]
        self.assertIn("BP12_INCIDENT_ACK", kinds)
        self.assertIn("BP12_INCIDENT_OUTCOME", kinds)


    def test_healthcare_emergency_requires_bp12_dispatch_and_closed_outcome(self):
        class FakeBP12IncidentService:
            status = "RECEIVED"
            resolution_code = None
            closure_reason = None

            def create(self, credential, **kwargs):
                return 73

            def inspect(self, credential, incident_id):
                self.asserted = (credential, incident_id)
                return {
                    "incident_id": incident_id,
                    "status": self.status,
                    "resolution_code": self.resolution_code,
                    "closure_reason": self.closure_reason,
                    "incident_owner_personnel_id": "OFFICER-HEALTHCARE-1",
                }

        class FakeAuthorityRegister:
            def require_authority(self, **kwargs):
                return True

        self._completed_arrest("AR-HEALTHCARE")
        self.assertTrue(self.interface.execute(
            "custody intake CU-HEALTHCARE AR-HEALTHCARE FAC-1 CELL-1"
        ).ok)
        self.interface.bp30_authority_register_resolver = lambda: FakeAuthorityRegister()
        authority_tick = self.kernel.status().world_tick + 1
        authority_payload = {
            "authority_ref": "AUTH-HEALTHCARE",
            "decision_maker_ref": "npc-director:main",
            "scope": "custody:CU-HEALTHCARE",
            "conditions": [],
            "start_tick": 0,
            "review_due_tick": authority_tick + 100,
            "expiry_tick": None,
            "status": "ACTIVE",
        }
        authority_result = self.interface.execute(
            "custody control CU-HEALTHCARE AUTHORITY "
            + json.dumps(json.dumps(authority_payload))
        )
        self.assertTrue(authority_result.ok, authority_result.message)
        service = FakeBP12IncidentService()
        self.interface.bp12_incident_service = service
        self.interface.bp12_credential_provider = lambda actor: "bp12-healthcare-credential"
        event_tick = self.kernel.status().world_tick + 1
        event = {
            "event_ref": "HEALTHCARE-EVENT-1",
            "concern_ref": "BP03:PERSON:PERSON-1",
            "actor_ref": "npc-director:custody-controller",
            "tick": event_tick,
            "response": "Emergency healthcare response requested",
            "referral_ref": "BP12:REFERRAL:HEALTHCARE-1",
            "outcome_ref": None,
            "emergency": True,
        }
        created = self.interface.execute(
            "custody control CU-HEALTHCARE HEALTHCARE " + json.dumps(json.dumps(event))
        )
        self.assertTrue(created.ok, created.message)
        service.status = "RESPONDING"
        ack = self.interface.execute(
            'custody control CU-HEALTHCARE BP12_ACK "{\\"event_ref\\":\\"HEALTHCARE-EVENT-1\\"}"'
        )
        self.assertTrue(ack.ok, ack.message)
        service.status = "CLOSED"
        service.resolution_code = "HEALTHCARE_COMPLETE"
        service.closure_reason = "Healthcare referral completed"
        outcome = self.interface.execute(
            'custody control CU-HEALTHCARE BP12_OUTCOME "{\\"event_ref\\":\\"HEALTHCARE-EVENT-1\\"}"'
        )
        self.assertTrue(outcome.ok, outcome.message)
        stored = self.interface._bp26_get("CU-HEALTHCARE")
        self.assertTrue(any(
            item.get("kind") == "BP12_INCIDENT_OUTCOME"
            and item.get("value", {}).get("resolution_code") == "HEALTHCARE_COMPLETE"
            for item in stored.control_records
        ))
        attendance_tick = self.kernel.status().world_tick + 1
        attendance = self.interface.execute(
            "custody control CU-HEALTHCARE ATTENDANCE "
            + json.dumps(json.dumps({
                "attendance_ref": "ATT-HOSPITAL-1",
                "attendance_kind": "HOSPITAL",
                "source_ref": "HEALTHCARE-EVENT-1",
                "authority_ref": "AUTH-HEALTHCARE",
            }))
        )
        self.assertTrue(attendance.ok, attendance.message)
        self.assertIn("IN_ATTENDANCE", self.interface.execute(
            "custody show CU-HEALTHCARE"
        ).message)
        profile_tick = self.kernel.status().world_tick + 1
        from runtime.bp26_custody_controls import CustodyCellProfile
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility_ref=facility, cell_ref=cell, capacity=2, occupied=0,
            staffing_count=1, accessible=True, separation_groups=(),
            unavailable=False, source_ref="BP04:CELL:" + cell,
            verified_tick=profile_tick,
        )
        self.interface.bp26_placement_requirements_resolver = lambda person: {
            "required_accessibility": False,
            "prohibited_separation_groups": (),
            "source_refs": ("BP03:PERSON:PERSON-1",),
            "verified_tick": profile_tick,
        }
        returned = self.interface.execute(
            "custody control CU-HEALTHCARE ATTENDANCE_RETURN "
            + json.dumps(json.dumps({
                "attendance_ref": "ATT-HOSPITAL-1",
                "return_cell_ref": "CELL-1",
            }))
        )
        self.assertTrue(returned.ok, returned.message)
        self.assertIn("HELD", self.interface.execute(
            "custody show CU-HEALTHCARE"
        ).message)


    def test_access_visit_lifecycle_respects_approved_arrangement_and_restriction(self):
        self._completed_arrest("AR-VISIT")
        self.assertTrue(self.interface.execute(
            "custody intake CU-VISIT AR-VISIT FAC-1 CELL-1"
        ).ok)
        self.interface._bp42_authorize_context.set(
            lambda action, resource, purpose: True
        )
        arrangement = {
            "arrangement_ref": "ACCESS-VISIT-1",
            "kind": "VISIT",
            "authority_ref": "ACCESS-AUTH-1",
            "status": "APPROVED",
            "effective_from_tick": 0,
            "effective_until_tick": None,
            "restriction_ref": None,
            "recipient_ref": None,
        }
        access_result = self.interface.execute(
            "custody control CU-VISIT ACCESS " + json.dumps(json.dumps(arrangement))
        )
        self.assertTrue(access_result.ok, access_result.message)
        visit_tick = self.kernel.status().world_tick + 1
        visit = {
            "visit_ref": "VISIT-1",
            "arrangement_ref": "ACCESS-VISIT-1",
            "visitor_ref": "PERSON-VISITOR-1",
            "status": "ARRIVED",
            "tick": visit_tick,
            "actor_ref": "npc-director:custody-controller",
            "outcome_ref": "BP41:MAIL:VISIT-NOTICE-1",
        }
        arrived = self.interface.execute(
            "custody control CU-VISIT VISIT " + json.dumps(json.dumps(visit))
        )
        self.assertTrue(arrived.ok, arrived.message)
        visit["status"] = "COMPLETED"
        visit["tick"] = self.kernel.status().world_tick + 1
        completed = self.interface.execute(
            "custody control CU-VISIT VISIT " + json.dumps(json.dumps(visit))
        )
        self.assertTrue(completed.ok, completed.message)

        restricted = dict(arrangement)
        restricted["status"] = "RESTRICTED"
        restricted["restriction_ref"] = "BP42:ACCESS-RESTRICTION-1"
        changed = self.interface.execute(
            "custody control CU-VISIT ACCESS " + json.dumps(json.dumps(restricted))
        )
        self.assertTrue(changed.ok, changed.message)
        blocked_visit = dict(visit)
        blocked_visit.update({
            "visit_ref": "VISIT-2",
            "status": "ARRIVED",
            "tick": self.kernel.status().world_tick + 1,
            "outcome_ref": "BP41:MAIL:VISIT-NOTICE-2",
        })
        denied = self.interface.execute(
            "custody control CU-VISIT VISIT " + json.dumps(json.dumps(blocked_visit))
        )
        self.assertFalse(denied.ok)
        self.assertIn("restriction", denied.message.lower())


    def test_custody_personal_property_must_resolve_to_originating_bp25_arrest(self):
        from runtime.bp25_arrests_warrants import record_personal_property

        self._completed_arrest("AR-PROPERTY")
        arrest = self.interface._bp25_get("arrest", "AR-PROPERTY")
        arrest = record_personal_property(
            arrest, property_ref="BP25-PROPERTY-1",
            actor_ref="npc-director:arrest-officer",
            tick=self.kernel.status().world_tick,
            event_id="AR-PROPERTY:property-1",
            reason="Property inventoried at arrest",
        )
        self.interface._bp25_save("arrest", arrest)
        self.assertTrue(self.interface.execute(
            "custody intake CU-PROPERTY AR-PROPERTY FAC-1 CELL-1"
        ).ok)
        received_tick = self.kernel.status().world_tick + 1
        result = self.interface.execute(
            "custody control CU-PROPERTY PROPERTY "
            + json.dumps(json.dumps({
                "property_ref": "BP25-PROPERTY-1",
                "kind": "PERSONAL",
                "description_ref": "BP25-PROPERTY-1",
                "received_tick": received_tick,
            }))
        )
        self.assertTrue(result.ok, result.message)
        shown = self.interface.execute("custody show CU-PROPERTY")
        self.assertIn("CONTROL PROPERTY | BP25-PROPERTY-1", shown.message)

    def test_custody_exhibit_property_fails_closed_without_bp23_owner(self):
        self._completed_arrest("AR-EXHIBIT")
        self.assertTrue(self.interface.execute(
            "custody intake CU-EXHIBIT AR-EXHIBIT FAC-1 CELL-1"
        ).ok)
        received_tick = self.kernel.status().world_tick + 1
        result = self.interface.execute(
            "custody control CU-EXHIBIT PROPERTY "
            + json.dumps(json.dumps({
                "property_ref": "BP23-EXHIBIT-1",
                "kind": "EXHIBIT_REFERENCE",
                "description_ref": "BP23:EXHIBIT-EXHIBIT-1",
                "received_tick": received_tick,
                "sealed_or_exhibit_ref": "BP23-SHA256:unverified",
            }))
        )
        self.assertFalse(result.ok)
        self.assertIn("BP23-owned exhibit", result.message)

    def test_custody_exhibit_property_persists_exact_bp23_source_version(self):
        from runtime.bp23_evidence_management import register_exhibit, source_version_for_ref

        self._completed_arrest("AR-EXHIBIT-VALID")
        self.assertTrue(self.interface.execute(
            "custody intake CU-EXHIBIT-VALID AR-EXHIBIT-VALID FAC-1 CELL-1"
        ).ok)
        exhibit = register_exhibit(
            exhibit_id="EXHIBIT-VALID-1",
            description="Fictional exhibit reference",
            category="DOCUMENT",
            source_refs=("BP25:ARREST:AR-EXHIBIT-VALID",),
            actor_ref="npc-director:scene-technician",
            tick=self.kernel.status().world_tick,
            event_id="EXHIBIT-VALID-1:received",
            case_refs=("CASE-1",),
        )
        class FakeEvidenceStore:
            def get_exhibit(self, exhibit_id, *, actor_ref):
                return exhibit if exhibit_id == exhibit.exhibit_id else None

        self.interface.evidence_store = FakeEvidenceStore()
        self.interface._bp42_authorize_context.set(
            lambda action, resource, purpose: True
        )
        description_ref = "BP23:EXHIBIT-EXHIBIT-VALID-1"
        exact_version = source_version_for_ref(
            description_ref,
            exhibit_lookup=lambda candidate: exhibit if candidate == exhibit.exhibit_id else None,
        )
        received_tick = self.kernel.status().world_tick + 1
        result = self.interface.execute(
            "custody control CU-EXHIBIT-VALID PROPERTY "
            + json.dumps(json.dumps({
                "property_ref": "BP23-EXHIBIT-VALID-1",
                "kind": "EXHIBIT_REFERENCE",
                "description_ref": description_ref,
                "received_tick": received_tick,
                "sealed_or_exhibit_ref": exact_version,
            }))
        )
        self.assertTrue(result.ok, result.message)
        stored = self.interface._bp26_get("CU-EXHIBIT-VALID")
        exhibit_control = next(
            item for item in stored.control_records
            if item.get("kind") == "PROPERTY"
            and item.get("reference") == "BP23-EXHIBIT-VALID-1"
        )
        self.assertEqual(exhibit_control["value"]["sealed_or_exhibit_ref"], exact_version)

    def test_custody_movement_requires_active_authority_and_authoritative_destination(self):
        from runtime.bp26_custody_controls import CustodyCellProfile
        class FakeAuthorityRegister:
            def require_authority(self, **kwargs):
                return True

        self._completed_arrest("AR-MOVEMENT")
        self.assertTrue(self.interface.execute(
            "custody intake CU-MOVEMENT AR-MOVEMENT FAC-1 CELL-1"
        ).ok)
        self.interface.bp30_authority_register_resolver = lambda: FakeAuthorityRegister()
        authority_tick = self.kernel.status().world_tick + 1
        authority_payload = {
            "authority_ref": "AUTH-MOVEMENT",
            "decision_maker_ref": "npc-director:main",
            "scope": "custody:CU-MOVEMENT",
            "conditions": [],
            "start_tick": 0,
            "review_due_tick": authority_tick + 100,
            "expiry_tick": None,
            "status": "ACTIVE",
        }
        authority = self.interface.execute(
            "custody control CU-MOVEMENT AUTHORITY " + json.dumps(json.dumps(authority_payload))
        )
        self.assertTrue(authority.ok, authority.message)
        movement_tick = self.kernel.status().world_tick + 1
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility_ref=facility, cell_ref=cell, capacity=2, occupied=0,
            staffing_count=1, accessible=True, separation_groups=(),
            unavailable=False, source_ref="BP04:CELL:" + cell,
            verified_tick=movement_tick,
        )
        self.interface.bp26_placement_requirements_resolver = lambda person: {
            "required_accessibility": False,
            "prohibited_separation_groups": (),
            "source_refs": ("BP03:PERSON:PERSON-1",),
            "verified_tick": movement_tick,
        }
        movement = {
            "movement_ref": "MOVE-1",
            "from_facility_ref": "FAC-1",
            "from_cell_ref": "CELL-1",
            "to_facility_ref": "FAC-1",
            "to_cell_ref": "CELL-2",
            "authority_ref": "AUTH-MOVEMENT",
            "actor_ref": "npc-director:custody-controller",
            "tick": movement_tick,
        }
        moved = self.interface.execute(
            "custody control CU-MOVEMENT MOVEMENT " + json.dumps(json.dumps(movement))
        )
        self.assertTrue(moved.ok, moved.message)
        shown = self.interface.execute("custody show CU-MOVEMENT")
        self.assertIn("FAC-1 / CELL-2", shown.message)
        self.assertIn("CONTROL MOVEMENT | MOVE-1", shown.message)

    def test_structured_custody_controls_are_validated_and_persisted(self):
        self._completed_arrest("AR-CONTROL")
        self.assertTrue(self.interface.execute(
            "custody intake CU-CONTROL AR-CONTROL FAC-1 CELL-1"
        ).ok)
        offered = """custody control CU-CONTROL HANDOVER '{"offer_ref":"OFFER-1","arrest_ref":"AR-CONTROL","status":"OFFERED","offered_tick":2}'"""
        first = self.interface.execute(offered)
        self.assertTrue(first.ok, first.message)
        arrived = """custody control CU-CONTROL HANDOVER '{"offer_ref":"OFFER-1","arrest_ref":"AR-CONTROL","status":"ARRIVED","offered_tick":2,"arrived_tick":3}'"""
        second = self.interface.execute(arrived)
        self.assertTrue(second.ok, second.message)
        accepted = """custody control CU-CONTROL HANDOVER '{"offer_ref":"OFFER-1","arrest_ref":"AR-CONTROL","status":"ACCEPTED","offered_tick":2,"arrived_tick":3,"resolved_tick":4,"receiving_officer_ref":"npc-director:receiving","reason":"Accepted"}'"""
        third = self.interface.execute(accepted)
        self.assertTrue(third.ok, third.message)
        invalid = """custody control CU-CONTROL HANDOVER '{"offer_ref":"OFFER-1","arrest_ref":"AR-CONTROL","status":"REJECTED","offered_tick":2,"arrived_tick":3,"resolved_tick":5,"receiving_officer_ref":"npc-director:receiving","reason":"Late duplicate"}'"""
        rejected = self.interface.execute(invalid)
        self.assertFalse(rejected.ok)
        shown = self.interface.execute("custody show CU-CONTROL")
        self.assertIn("Structured control records: 8", shown.message)
        self.assertIn("CONTROL HANDOVER | OFFER-1", shown.message)
        self.assertIn("CONTROL CLOCK | custody-clock", shown.message)



    def test_canonical_tick_schedules_detention_review_due_and_expiry(self):
        from dataclasses import asdict
        from runtime.bp26_custody_controls import DetentionAuthority
        from runtime.bp26_custody_detention import receive_handover, record_control
        from runtime.bp26_custody_store import PostgresBP26CustodyStore
        from runtime.bp38_record_store import InMemoryRecordStore

        class FakeMailbox:
            def __init__(self):
                self.calls = []
            def notify_completed_event(self, work, world_tick, *, actor_ref):
                self.calls.append((work.event_code, work.event_id, work.due_tick, world_tick, actor_ref))

        fake_mailbox = FakeMailbox()
        self.interface.bp41_mailbox = fake_mailbox
        records = InMemoryRecordStore()
        store = PostgresBP26CustodyStore(records)
        self.interface.bp26_store = store
        custody = receive_handover(
            custody_id="CU-AUTH-SCHEDULE", case_ref="CASE-1",
            arrest_ref="AR-AUTH-SCHEDULE", person_ref="PERSON-1",
            facility_ref="FAC-1", cell_ref="CELL-1",
            receiving_npc_ref="npc-director:detention-officer",
            arrest_status="COMPLETED",
            actor_ref="npc-director:booking-officer", tick=1,
            event_id="CU-AUTH-SCHEDULE:received",
        )
        authority = DetentionAuthority(
            authority_ref="AUTH-SCHEDULE-1",
            decision_maker_ref="npc-director:custody-supervisor",
            scope="custody:CU-AUTH-SCHEDULE",
            conditions=("routine review",),
            start_tick=1, review_due_tick=5, expiry_tick=10,
        )
        custody = record_control(
            custody, control_kind="AUTHORITY", payload=asdict(authority),
            actor_ref="npc-director:custody-supervisor", tick=2,
            event_id="CU-AUTH-SCHEDULE:authority",
        )
        store.save(custody, actor_ref="player:player-1")

        self.interface._process_bp26_safeguarding_escalations(4)
        current = store.get("CU-AUTH-SCHEDULE", actor_ref="player:player-1")
        statuses = [
            item["value"]["status"] for item in current.control_records
            if item["kind"] == "AUTHORITY"
        ]
        self.assertEqual(statuses, ["ACTIVE"])

        self.interface._process_bp26_safeguarding_escalations(5)
        self.interface._process_bp26_safeguarding_escalations(5)
        current = store.get("CU-AUTH-SCHEDULE", actor_ref="player:player-1")
        statuses = [
            item["value"]["status"] for item in current.control_records
            if item["kind"] == "AUTHORITY"
        ]
        self.assertEqual(statuses, ["ACTIVE", "REVIEW_DUE"])
        review_notices = [call for call in fake_mailbox.calls if call[0] == "CUSTODY_AUTHORITY_REVIEW_DUE"]
        self.assertEqual(len(review_notices), 2)
        self.assertEqual(review_notices[0][1], review_notices[1][1])
        self.assertEqual(review_notices[0][4], "npc-director:main")

        self.interface._process_bp26_safeguarding_escalations(10)
        current = store.get("CU-AUTH-SCHEDULE", actor_ref="player:player-1")
        statuses = [
            item["value"]["status"] for item in current.control_records
            if item["kind"] == "AUTHORITY"
        ]
        self.assertEqual(statuses, ["ACTIVE", "REVIEW_DUE", "EXPIRED"])
        expiry_notices = [call for call in fake_mailbox.calls if call[0] == "CUSTODY_AUTHORITY_EXPIRED"]
        self.assertEqual(len(expiry_notices), 1)
        self.assertEqual(expiry_notices[0][2], 10)

    def test_safeguarding_review_deadline_is_visible_and_review_advances_it(self):
        self._completed_arrest("AR-SAFEGUARD")
        self.assertTrue(self.interface.execute(
            "custody intake CU-SAFEGUARD AR-SAFEGUARD FAC-1 CELL-1"
        ).ok)
        start_tick = self.kernel.status().world_tick
        event = (
            "custody control CU-SAFEGUARD SAFEGUARDING "
            f"'{{\"event_ref\":\"RISK-1\",\"kind\":\"OBSERVATION\","
            f"\"actor_ref\":\"npc-director:custody-controller\","
            f"\"tick\":{start_tick + 1},\"basis_ref\":\"basis-1\","
            f"\"action_ref\":\"measure-1\","
            f"\"review_due_tick\":{start_tick + 2}}}'"
        )
        self.assertTrue(self.interface.execute(event).ok)
        scheduled = self.interface.execute("custody show CU-SAFEGUARD")
        self.assertIn("Safeguarding RISK-1: SCHEDULED | UNREVIEWED", scheduled.message)

        self.assertTrue(self.interface.execute(
            'custody check CU-SAFEGUARD CHECK-SAFETY-1 COMPLETED "Review deadline reached"'
        ).ok)
        due = self.interface.execute("custody show CU-SAFEGUARD")
        self.assertIn("Safeguarding RISK-1: ESCALATED | UNREVIEWED", due.message)
        self.assertIn(
            f"CONTROL SAFEGUARDING_ESCALATION | RISK-1:{start_tick + 2}",
            due.message,
        )

        review = (
            "custody control CU-SAFEGUARD SAFEGUARDING_REVIEW "
            f"'{{\"review_ref\":\"REVIEW-1\",\"event_ref\":\"RISK-1\","
            f"\"decision\":\"MITIGATE\","
            f"\"actor_ref\":\"npc-director:safeguarding-supervisor\","
            f"\"basis_ref\":\"review-basis-1\","
            f"\"action_ref\":\"mitigation-1\","
            f"\"next_review_due_tick\":{start_tick + 5}}}'"
        )
        result = self.interface.execute(review)
        self.assertTrue(result.ok, result.message)
        updated = self.interface.execute("custody show CU-SAFEGUARD")
        self.assertIn(
            f"Safeguarding RISK-1: SCHEDULED | MITIGATE | next review tick {start_tick + 5}",
            updated.message,
        )

    def test_custody_incident_control_creates_bp12_incident(self):
        import json
        class IncidentService:
            def __init__(self):
                self.call = None
            def create(self, credential, **kwargs):
                self.call = (credential, kwargs)
                return 913
        service = IncidentService()
        self.interface.bp12_incident_service = service
        self.interface.bp12_credential_provider = lambda actor: f"credential:{actor}"
        self._completed_arrest("AR-INCIDENT")
        self.assertTrue(self.interface.execute(
            "custody intake CU-INCIDENT AR-INCIDENT FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        payload = json.dumps({
            "event_ref": "INCIDENT-1", "kind": "INJURY",
            "actor_ref": "npc-director:custody-controller", "tick": tick,
            "source_ref": "source-incident-1", "basis_ref": "basis-incident-1",
        })
        result = self.interface.execute(
            f"custody control CU-INCIDENT CUSTODY_INCIDENT '{payload}'"
        )
        self.assertTrue(result.ok, result.message)
        credential, args = service.call
        self.assertEqual(credential, "credential:npc-director:custody-controller")
        self.assertEqual(args["source_record_id"], "bp26:CU-INCIDENT:INCIDENT-1")
        self.assertEqual(args["severity_code"], "high")
        self.assertIn("BP12 incident 913", result.message)

    def test_emergency_healthcare_control_creates_bp12_incident(self):
        import json
        class IncidentService:
            def __init__(self):
                self.call = None
            def create(self, credential, **kwargs):
                self.call = (credential, kwargs)
                return 914
        service = IncidentService()
        self.interface.bp12_incident_service = service
        self.interface.bp12_credential_provider = lambda actor: f"credential:{actor}"
        self._completed_arrest("AR-HEALTH")
        self.assertTrue(self.interface.execute(
            "custody intake CU-HEALTH AR-HEALTH FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        payload = json.dumps({
            "event_ref": "HEALTH-EMERGENCY", "concern_ref": "CONCERN-1",
            "actor_ref": "npc-director:custody-controller", "tick": tick,
            "response": "urgent assessment required", "referral_ref": "REF-1",
            "emergency": True,
        })
        result = self.interface.execute(
            f"custody control CU-HEALTH HEALTHCARE '{payload}'"
        )
        self.assertTrue(result.ok, result.message)
        _, args = service.call
        self.assertEqual(args["source_record_id"], "bp26:CU-HEALTH:HEALTH-EMERGENCY")
        self.assertNotIn("urgent assessment required", args["narrative"])
        self.assertIn("BP12 incident 914", result.message)


    def test_persistent_custody_intake_fails_closed_without_authoritative_placement_owners(self):
        self._completed_arrest("AR-PROD-CELL-GATE")
        self.interface.bp26_store = object()
        result = self.interface.execute(
            "custody intake CU-PROD-CELL-GATE AR-PROD-CELL-GATE FAC-1 CELL-1"
        )
        self.assertFalse(result.ok)
        self.assertIn("Production custody intake is blocked", result.message)

    def test_custody_intake_requires_authoritative_cell_profile_when_configured(self):
        from runtime.bp26_custody_controls import CustodyCellProfile
        self._completed_arrest("AR-CELL-PROFILE")
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: None
        rejected = self.interface.execute(
            "custody intake CU-CELL-PROFILE AR-CELL-PROFILE FAC-1 CELL-1"
        )
        self.assertFalse(rejected.ok)
        self.assertIn("authoritative BP26 cell profile", rejected.message)
        self.assertIsNone(self.interface._bp26_get("CU-CELL-PROFILE"))

        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility, cell, capacity=4, occupied=3, staffing_count=1,
            accessible=True, separation_groups=("GENERAL",),
            unavailable=False, source_ref="bp04-cell-register:rev-1",
            verified_tick=0,
        )
        self.interface.bp26_placement_requirements_resolver = lambda person_ref: {
            "required_accessibility": True,
            "prohibited_separation_groups": ("HIGH-RISK-SEPARATION",),
        }
        accepted = self.interface.execute(
            "custody intake CU-CELL-PROFILE AR-CELL-PROFILE FAC-1 CELL-1"
        )
        self.assertTrue(accepted.ok, accepted.message)
        self.assertIsNotNone(self.interface._bp26_get("CU-CELL-PROFILE"))

    def test_custody_intake_uses_trusted_npc_handover_decision(self):
        self._completed_arrest("AR-NPC-HANDOVER")
        self.interface.bp26_handover_decision_resolver = (
            lambda offer, facility, cell, tick: offer.arrive(tick).resolve(
                outcome="ACCEPTED", tick=tick,
                officer_ref="npc-director:shift-custody-officer",
                reason="Receiving shift verified and accepted handover",
            )
        )
        result = self.interface.execute(
            "custody intake CU-NPC-HANDOVER AR-NPC-HANDOVER FAC-1 CELL-1"
        )
        self.assertTrue(result.ok, result.message)
        handovers = [
            item["value"] for item in self.interface._bp26_get("CU-NPC-HANDOVER").control_records
            if item["kind"] == "HANDOVER"
        ]
        self.assertEqual([item["status"] for item in handovers], ["OFFERED", "ARRIVED", "ACCEPTED"])
        self.assertEqual(handovers[-1]["receiving_officer_ref"], "npc-director:shift-custody-officer")
        self.assertEqual(handovers[-1]["reason"], "Receiving shift verified and accepted handover")

    def test_custody_intake_rejected_by_npc_does_not_create_held_episode(self):
        self._completed_arrest("AR-NPC-REJECT")
        self.interface.bp26_handover_decision_resolver = (
            lambda offer, facility, cell, tick: offer.arrive(tick).resolve(
                outcome="REJECTED", tick=tick,
                officer_ref="npc-director:shift-custody-officer",
                reason="Receiving unit reports no available custody place",
            )
        )
        result = self.interface.execute(
            "custody intake CU-NPC-REJECT AR-NPC-REJECT FAC-1 CELL-1"
        )
        self.assertFalse(result.ok)
        self.assertIn("rejected custody handover", result.message)
        self.assertIsNone(self.interface._bp26_get("CU-NPC-REJECT"))

    def test_rejected_and_redirected_npc_handover_offers_are_persisted_without_held_episode(self):
        from runtime.bp26_custody_controls import CustodyCellProfile
        from runtime.bp26_custody_store import PostgresBP26CustodyStore
        from runtime.bp38_record_store import InMemoryRecordStore

        records = InMemoryRecordStore()
        store = PostgresBP26CustodyStore(records)
        self.interface.bp26_store = store
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility, cell, capacity=4, occupied=0, staffing_count=1,
            accessible=True, separation_groups=("STANDARD",),
            unavailable=False, source_ref="bp26-cell-register:test", verified_tick=0,
        )
        self.interface.bp26_placement_requirements_resolver = lambda person_ref: {
            "required_accessibility": False, "prohibited_separation_groups": (),
        }

        self._completed_arrest("AR-DURABLE-REJECT")
        self.interface.bp26_handover_decision_resolver = (
            lambda offer, facility, cell, tick: offer.arrive(tick).resolve(
                outcome="REJECTED", tick=tick,
                officer_ref="npc-director:shift-custody-officer",
                reason="Receiving officer declined the handover",
            )
        )
        rejected = self.interface.execute(
            "custody intake CU-DURABLE-REJECT AR-DURABLE-REJECT FAC-1 CELL-1"
        )
        self.assertFalse(rejected.ok)
        self.assertIsNone(store.get("CU-DURABLE-REJECT", actor_ref="player:player-1"))

        self._completed_arrest("AR-DURABLE-REDIRECT")
        self.interface.bp26_handover_decision_resolver = (
            lambda offer, facility, cell, tick: offer.arrive(tick).resolve(
                outcome="REDIRECTED", tick=tick,
                officer_ref="npc-director:shift-custody-officer",
                reason="Receiving officer selected another available cell",
                redirect_to_ref="FAC-2/CELL-2",
            )
        )
        redirected = self.interface.execute(
            "custody intake CU-DURABLE-REDIRECT AR-DURABLE-REDIRECT FAC-1 CELL-1"
        )
        self.assertFalse(redirected.ok)
        self.assertIn("redirected handover", redirected.message)
        self.assertIsNone(store.get("CU-DURABLE-REDIRECT", actor_ref="player:player-1"))

        offers = records.list_records(
            "custody", "custody.handover_offer", actor_ref="player:player-1",
        )
        self.assertEqual(
            {row.payload()["status"] for row in offers},
            {"REJECTED", "REDIRECTED"},
        )
        self.assertEqual(
            {row.payload()["offer_ref"] for row in offers},
            {"CU-DURABLE-REJECT:handover", "CU-DURABLE-REDIRECT:handover"},
        )
        self.assertEqual(store.list(actor_ref="player:player-1"), ())

    def test_custody_transfer_requires_available_receiving_cell_profile(self):
        from runtime.bp26_custody_controls import CustodyCellProfile
        self._completed_arrest("AR-TRANSFER-CELL")
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility, cell, capacity=3, occupied=0, staffing_count=1,
            accessible=True, separation_groups=("GENERAL",),
            unavailable=False, source_ref="bp04-cell-register:rev-3", verified_tick=0,
        )
        self.interface.bp26_placement_requirements_resolver = lambda person_ref: {
            "required_accessibility": False, "prohibited_separation_groups": (),
        }
        self.assertTrue(self.interface.execute(
            "custody intake CU-TRANSFER-CELL AR-TRANSFER-CELL FAC-1 CELL-1"
        ).ok)
        self.assertTrue(self.interface.execute(
            'custody transfer CU-TRANSFER-CELL FAC-2 AUTH-TRANSFER "Move to receiving cell"'
        ).ok)
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility, cell, capacity=1, occupied=1, staffing_count=1,
            accessible=True, separation_groups=("GENERAL",),
            unavailable=False, source_ref="bp04-cell-register:rev-4", verified_tick=0,
        )
        rejected = self.interface.execute(
            'custody resolve CU-TRANSFER-CELL ACCEPTED FAC-2 CELL-2 AUTH-TRANSFER "Receiver checked"'
        )
        self.assertFalse(rejected.ok)
        self.assertIn("no remaining capacity", rejected.message)
        self.assertIn("TRANSFER_PENDING", self.interface.execute(
            "custody show CU-TRANSFER-CELL"
        ).message)

    def test_custody_intake_rejects_full_or_unstaffed_authoritative_cell(self):
        from runtime.bp26_custody_controls import CustodyCellProfile
        self._completed_arrest("AR-CELL-UNAVAILABLE")
        self.interface.bp26_cell_profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility, cell, capacity=2, occupied=2, staffing_count=1,
            accessible=True, separation_groups=(),
            unavailable=False, source_ref="bp04-cell-register:rev-2",
            verified_tick=0,
        )
        rejected = self.interface.execute(
            "custody intake CU-CELL-UNAVAILABLE AR-CELL-UNAVAILABLE FAC-1 CELL-1"
        )
        self.assertFalse(rejected.ok)
        self.assertIn("no remaining capacity", rejected.message)
        self.assertIsNone(self.interface._bp26_get("CU-CELL-UNAVAILABLE"))

    def test_booking_identity_correction_requires_bp03_and_bp30_owners(self):
        import json
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        self.interface.bp03_person_exists = lambda person_ref: person_ref == "PERSON-1"
        self._completed_arrest("AR-BOOKING-CORR")
        self.assertTrue(self.interface.execute(
            "custody intake CU-BOOKING-CORR AR-BOOKING-CORR FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        register = grant_authority(
            AuthorityRegister(), authority_ref="BOOKING-AUTH-1",
            holder_ref="npc-director:booking-supervisor",
            action="custody_booking_identity_correction",
            scope_ref="custody:CU-BOOKING-CORR",
            effective_from_tick=tick, expires_at_tick=tick + 10,
            actor_ref="npc-director:governance-registrar", tick=tick,
            event_id="GOV-BOOKING-1", reason="Booking correction authority granted",
        )
        self.interface.bp30_authority_register_resolver = lambda: register
        payload = json.dumps({
            "booking_ref": "CU-BOOKING-CORR:booking",
            "correction_ref": "BOOKING-CORR-1",
            "corrected_person_ref": "PERSON-1",
            "corrected_belief": "Verified canonical person identity",
            "authority_ref": "BOOKING-AUTH-1",
            "reason_ref": "BP03:PERSON:PERSON-1",
        })
        result = self.interface.execute(
            f"custody control CU-BOOKING-CORR BOOKING_CORRECTION '{payload}'"
        )
        self.assertTrue(result.ok, result.message)
        self.assertIn("BOOKING-CORR-1", result.message)
        corrected = self.interface._bp26_get("CU-BOOKING-CORR")
        booking_snapshots = [
            item for item in corrected.control_records
            if item.get("kind") == "BOOKING"
            and item.get("reference") == "CU-BOOKING-CORR:booking"
        ]
        self.assertEqual(len(booking_snapshots), 2)
        latest_booking = booking_snapshots[-1]["value"]
        self.assertEqual(latest_booking["original_belief"], "PERSON-1")
        self.assertEqual(latest_booking["current_belief"], "Verified canonical person identity")
        self.assertEqual(tuple(tuple(item) for item in latest_booking["corrections"]), (
            ("BOOKING-CORR-1", "BP03:PERSON:PERSON-1", tick),
        ))
        self.assertEqual(corrected.person_ref, "PERSON-1")

    def test_booking_identity_correction_requires_exact_bp03_source_reference(self):
        import json
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        self.interface.bp03_person_exists = lambda person_ref: person_ref == "PERSON-1"
        self._completed_arrest("AR-BOOKING-SOURCE")
        self.assertTrue(self.interface.execute(
            "custody intake CU-BOOKING-SOURCE AR-BOOKING-SOURCE FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        register = grant_authority(
            AuthorityRegister(), authority_ref="BOOKING-AUTH-SOURCE",
            holder_ref="npc-director:booking-supervisor",
            action="custody_booking_identity_correction",
            scope_ref="custody:CU-BOOKING-SOURCE",
            effective_from_tick=tick, expires_at_tick=tick + 10,
            actor_ref="npc-director:governance-registrar", tick=tick,
            event_id="GOV-BOOKING-SOURCE", reason="Booking correction authority granted",
        )
        self.interface.bp30_authority_register_resolver = lambda: register
        payload = json.dumps({
            "booking_ref": "CU-BOOKING-SOURCE:booking",
            "correction_ref": "BOOKING-CORR-SOURCE",
            "corrected_person_ref": "PERSON-1",
            "corrected_belief": "Verified canonical person identity",
            "authority_ref": "BOOKING-AUTH-SOURCE",
            "reason_ref": "unverified-free-text-source",
        })
        result = self.interface.execute(
            f"custody control CU-BOOKING-SOURCE BOOKING_CORRECTION '{payload}'"
        )
        self.assertFalse(result.ok)
        self.assertIn("exact BP03 canonical-person source reference", result.message)


    def test_booking_identity_correction_cannot_change_canonical_person(self):
        import json
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        self.interface.bp03_person_exists = lambda person_ref: True
        self._completed_arrest("AR-BOOKING-WRONG")
        self.assertTrue(self.interface.execute(
            "custody intake CU-BOOKING-WRONG AR-BOOKING-WRONG FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        register = grant_authority(
            AuthorityRegister(), authority_ref="BOOKING-AUTH-2",
            holder_ref="npc-director:booking-supervisor",
            action="custody_booking_identity_correction",
            scope_ref="custody:CU-BOOKING-WRONG",
            effective_from_tick=tick, expires_at_tick=tick + 10,
            actor_ref="npc-director:governance-registrar", tick=tick,
            event_id="GOV-BOOKING-2", reason="Booking correction authority granted",
        )
        self.interface.bp30_authority_register_resolver = lambda: register
        payload = json.dumps({
            "booking_ref": "CU-BOOKING-WRONG:booking",
            "correction_ref": "BOOKING-CORR-2",
            "corrected_person_ref": "PERSON-OTHER",
            "corrected_belief": "Different person",
            "authority_ref": "BOOKING-AUTH-2",
            "reason_ref": "attempted-person-substitution",
        })
        result = self.interface.execute(
            f"custody control CU-BOOKING-WRONG BOOKING_CORRECTION '{payload}'"
        )
        self.assertFalse(result.ok)
        self.assertIn("cannot change the canonical", result.message)


    def test_detention_authority_control_requires_bp30_register(self):
        import json
        from runtime.bp30_governance import AuthorityRegister, grant_authority
        self._completed_arrest("AR-AUTHORITY")
        self.assertTrue(self.interface.execute(
            "custody intake CU-AUTHORITY AR-AUTHORITY FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        register = grant_authority(
            AuthorityRegister(), authority_ref="DET-AUTH-PLAYER",
            holder_ref="npc-director:command-authority",
            action="custody_detention", scope_ref="custody:CU-AUTHORITY",
            effective_from_tick=tick, expires_at_tick=tick + 10,
            actor_ref="npc-director:governance-registrar", tick=tick,
            event_id="GOV-PLAYER-AUTH", reason="Custody authority granted",
        )
        self.interface.bp30_authority_register_resolver = lambda: register
        payload = json.dumps({
            "authority_ref": "DET-AUTH-PLAYER",
            "decision_maker_ref": "npc-director:command-authority",
            "scope": "custody:CU-AUTHORITY", "conditions": ["review-regularly"],
            "start_tick": tick, "review_due_tick": tick + 5,
            "expiry_tick": tick + 10, "status": "ACTIVE",
        })
        result = self.interface.execute(
            f"custody control CU-AUTHORITY AUTHORITY '{payload}'"
        )
        self.assertTrue(result.ok, result.message)
        self.assertIn("AUTHORITY control recorded", result.message)

    def test_detention_authority_control_fails_closed_without_bp30_register(self):
        import json
        self._completed_arrest("AR-AUTHORITY-NO-REG")
        self.assertTrue(self.interface.execute(
            "custody intake CU-AUTHORITY-NO-REG AR-AUTHORITY-NO-REG FAC-1 CELL-1"
        ).ok)
        tick = self.kernel.status().world_tick + 1
        payload = json.dumps({
            "authority_ref": "DET-AUTH-NO-REG",
            "decision_maker_ref": "npc-director:command-authority",
            "scope": "custody:CU-AUTHORITY-NO-REG", "conditions": [],
            "start_tick": tick, "review_due_tick": tick + 5,
            "expiry_tick": tick + 10, "status": "ACTIVE",
        })
        result = self.interface.execute(
            f"custody control CU-AUTHORITY-NO-REG AUTHORITY '{payload}'"
        )
        self.assertFalse(result.ok)
        self.assertIn("BP30 authority registry is not connected", result.message)

    def test_bp42_custody_shift_handover_requires_incoming_acknowledgement(self):
        self._completed_arrest("AR-SHIFT-HANDOVER")
        self.assertTrue(self.interface.execute(
            "custody intake CU-SHIFT-HANDOVER AR-SHIFT-HANDOVER FAC-1 CELL-1"
        ).ok)
        before = self.interface._bp26_get("CU-SHIFT-HANDOVER").receiving_npc_ref
        offered = self.interface.execute(
            "custody handover CU-SHIFT-HANDOVER SHIFT-1 npc-director:incoming-custody-officer"
        )
        self.assertTrue(offered.ok, offered.message)
        accepted = self.interface.execute(
            "custody handover-ack CU-SHIFT-HANDOVER SHIFT-1 ACCEPTED -"
        )
        self.assertTrue(accepted.ok, accepted.message)
        record = self.interface._bp26_get("CU-SHIFT-HANDOVER")
        self.assertNotEqual(record.receiving_npc_ref, before)
        self.assertEqual(record.receiving_npc_ref, "npc-director:incoming-custody-officer")
        self.assertTrue(any(x.get("kind") == "SHIFT_HANDOVER_ACK" for x in record.control_records))

    def test_bp42_rejected_shift_handover_keeps_outgoing_custodian(self):
        self._completed_arrest("AR-SHIFT-REJECT")
        self.assertTrue(self.interface.execute(
            "custody intake CU-SHIFT-REJECT AR-SHIFT-REJECT FAC-1 CELL-1"
        ).ok)
        before = self.interface._bp26_get("CU-SHIFT-REJECT").receiving_npc_ref
        self.assertTrue(self.interface.execute(
            "custody handover CU-SHIFT-REJECT SHIFT-REJECT npc-director:incoming-custody-officer"
        ).ok)
        rejected = self.interface.execute(
            "custody handover-ack CU-SHIFT-REJECT SHIFT-REJECT REJECTED EXCEPTION-1"
        )
        self.assertTrue(rejected.ok, rejected.message)
        record = self.interface._bp26_get("CU-SHIFT-REJECT")
        self.assertEqual(record.receiving_npc_ref, before)
        self.assertTrue(any(
            x.get("kind") == "SHIFT_HANDOVER_ACK"
            and x["value"]["accepted"] is False
            for x in record.control_records
        ))

    def test_corrections_transfer_command_uses_trusted_bp29_admission(self):
        from runtime.bp29_corrections import receive_sentence, admit_custodial_sentence
        execution = receive_sentence(
            execution_id="EXEC-PLAYER-CORR", person_ref="PERSON-1",
            proceeding_ref="COURT-PLAYER-CORR", court_sentence_ref="SENTENCE-PLAYER-CORR",
            court_verdict="GUILTY", sentence_type="CUSTODIAL",
            institution_ref="CORR-PLAYER-FAC",
            actor_ref="npc-director:corrections-officer", tick=2,
            event_id="CORR-PLAYER-E1", reason="Custodial sentence received",
        )
        execution = admit_custodial_sentence(
            execution, admission_ref="ADMISSION-PLAYER-CORR",
            receiving_acknowledged=True,
            actor_ref="npc-director:corrections-officer", tick=3,
            event_id="CORR-PLAYER-E2", reason="Corrections institution accepted",
        )
        self.interface.bp29_execution_resolver = (
            lambda execution_ref: execution if execution_ref == execution.execution_id else None
        )
        self._completed_arrest("AR-PLAYER-CORR")
        self.assertTrue(self.interface.execute(
            "custody intake CU-PLAYER-CORR AR-PLAYER-CORR FAC-1 CELL-1"
        ).ok)
        result = self.interface.execute(
            "custody corrections-transfer CU-PLAYER-CORR EXEC-PLAYER-CORR"
        )
        self.assertTrue(result.ok, result.message)
        self.assertIn("CORR-PLAYER-FAC", result.message)
        shown = self.interface.execute("custody show CU-PLAYER-CORR")
        self.assertIn("TRANSFERRED", shown.message)
        self.assertIn("External corrections destination: CORR-PLAYER-FAC", shown.message)


    def test_access_arrangement_notifies_bp41_recipient(self):
        from types import SimpleNamespace
        from uuid import uuid4
        class Mailbox:
            def __init__(self):
                self.call = None
            def send(self, recipient_ref, subject, body, *, actor_ref):
                self.call = (recipient_ref, subject, body, actor_ref)
                return SimpleNamespace(message_id=uuid4())
        mailbox = Mailbox()
        self.interface.bp41_mailbox = mailbox
        self._completed_arrest("AR-ACCESS")
        self.assertTrue(self.interface.execute(
            "custody intake CU-ACCESS AR-ACCESS FAC-1 CELL-1"
        ).ok)
        import json
        payload = json.dumps({
            "arrangement_ref": "ACCESS-LEGAL-1", "kind": "LEGAL",
            "authority_ref": "ACCESS-AUTH-1", "status": "APPROVED",
            "effective_from_tick": 5, "effective_until_tick": 10,
            "recipient_ref": "person:legal-representative",
        })
        command = f"custody control CU-ACCESS ACCESS '{payload}'"
        result = self.interface.execute(command)
        self.assertTrue(result.ok, result.message)
        recipient, subject, body, actor = mailbox.call
        self.assertEqual(recipient, "person:legal-representative")
        self.assertIn("ACCESS-LEGAL-1", body)
        self.assertEqual(actor, "player:player-1")
        self.assertIn("BP41 notice", result.message)


    def test_closed_safeguarding_event_rejects_later_review(self):
        self._completed_arrest("AR-SAFEGUARD-CLOSED")
        self.assertTrue(self.interface.execute(
            "custody intake CU-SAFEGUARD-CLOSED AR-SAFEGUARD-CLOSED FAC-1 CELL-1"
        ).ok)
        start_tick = self.kernel.status().world_tick
        event = (
            "custody control CU-SAFEGUARD-CLOSED SAFEGUARDING "
            f"'{{\"event_ref\":\"RISK-CLOSED\",\"kind\":\"OBSERVATION\","
            f"\"actor_ref\":\"npc-director:custody-controller\","
            f"\"tick\":{start_tick + 1},\"basis_ref\":\"basis-1\","
            f"\"action_ref\":\"measure-1\",\"review_due_tick\":{start_tick + 4}}}'"
        )
        self.assertTrue(self.interface.execute(event).ok)
        close_review = (
            "custody control CU-SAFEGUARD-CLOSED SAFEGUARDING_REVIEW "
            f"'{{\"review_ref\":\"REVIEW-CLOSE\",\"event_ref\":\"RISK-CLOSED\","
            f"\"decision\":\"CLOSE\","
            f"\"actor_ref\":\"npc-director:custody-controller\","
            f"\"basis_ref\":\"review-basis\",\"action_ref\":\"close-action\"}}'"
        )
        closed = self.interface.execute(close_review)
        self.assertTrue(closed.ok, closed.message)
        later_review = (
            "custody control CU-SAFEGUARD-CLOSED SAFEGUARDING_REVIEW "
            f"'{{\"review_ref\":\"REVIEW-AFTER-CLOSE\",\"event_ref\":\"RISK-CLOSED\","
            f"\"decision\":\"MITIGATE\","
            f"\"actor_ref\":\"npc-director:custody-controller\","
            f"\"basis_ref\":\"review-basis-2\",\"action_ref\":\"mitigation\"}}'"
        )
        rejected = self.interface.execute(later_review)
        self.assertFalse(rejected.ok)
        self.assertIn("closed safeguarding event", rejected.message)

    def test_custody_intake_requires_bp03_person_and_matching_bp25_owner_links(self):
        self._completed_arrest("AR-BP03-VALID")
        self.interface.bp03_person_exists = lambda ref: False
        rejected = self.interface.execute(
            "custody intake CU-BP03-MISSING AR-BP03-VALID FAC-1 CELL-1"
        )
        self.assertFalse(rejected.ok)
        self.assertIn("BP03 canonical person reference does not resolve", rejected.message)

        self.interface.bp03_person_exists = lambda ref: ref == "PERSON-1"
        accepted = self.interface.execute(
            "custody intake CU-BP03-VALID AR-BP03-VALID FAC-1 CELL-1"
        )
        self.assertTrue(accepted.ok, accepted.message)

        from runtime.bp26_custody_controls import validate_owner_links, CustodyControlError
        from types import SimpleNamespace
        with self.assertRaisesRegex(CustodyControlError, "person/case relationship"):
            validate_owner_links(
                person_ref="PERSON-1", arrest_ref="AR-BP03-OTHER",
                case_ref="CASE-1", person_exists=lambda ref: True,
                arrest_lookup=lambda ref: SimpleNamespace(
                    status="COMPLETED", person_ref="PERSON-2", case_ref="CASE-1"
                ),
            )


    def test_custody_clock_uses_bp37_world_tick_and_freezes_while_paused(self):
        self._completed_arrest("AR-CLOCK")
        intake = self.interface.execute(
            "custody intake CU-CLOCK AR-CLOCK FAC-1 CELL-1"
        )
        self.assertTrue(intake.ok, intake.message)
        clock = next(
            item for item in self.interface._custody_records["CU-CLOCK"].control_records
            if item["kind"] == "CLOCK"
        )
        self.assertEqual(clock["value"]["start_tick"], self.kernel.status().world_tick)

        self.assertTrue(self.interface.execute(
            'custody check CU-CLOCK CHECK-CLOCK-1 COMPLETED "Tick advances"'
        ).ok)
        before_pause = self.interface.execute("custody show CU-CLOCK")
        self.assertIn("Custody clock: 1 simulation ticks elapsed", before_pause.message)

        self.assertTrue(self.interface.execute("pause").ok)
        paused_tick = self.kernel.status().world_tick
        paused_view = self.interface.execute("custody show CU-CLOCK")
        self.assertIn("Custody clock: 1 simulation ticks elapsed", paused_view.message)
        self.assertIn("paused", paused_view.message.lower())
        self.assertEqual(self.kernel.status().world_tick, paused_tick)
        blocked = self.interface.execute(
            'custody check CU-CLOCK CHECK-CLOCK-PAUSED COMPLETED "Must not advance while paused"'
        )
        self.assertFalse(blocked.ok)
        self.assertEqual(self.kernel.status().world_tick, paused_tick)

        self.assertTrue(self.interface.execute("resume").ok)
        self.assertTrue(self.interface.execute(
            'custody check CU-CLOCK CHECK-CLOCK-2 COMPLETED "Tick resumes"'
        ).ok)
        resumed_view = self.interface.execute("custody show CU-CLOCK")
        self.assertIn("Custody clock: 2 simulation ticks elapsed", resumed_view.message)

        forged = self.interface.execute(
            'custody control CU-CLOCK CLOCK \'{"start_tick":0}\''
        )
        self.assertFalse(forged.ok)
        self.assertIn("managed by the runtime", forged.message)

    def test_custody_intake_reads_bp25_arrest_restored_from_canonical_store(self):
        from runtime.bp25_arrests_store import PostgresBP25ArrestStore
        from runtime.bp38_record_store import InMemoryRecordStore

        store = PostgresBP25ArrestStore(InMemoryRecordStore())
        first_kernel = RuntimeKernel(InMemoryRuntimeStore())
        first = PlayerCommandInterface(first_kernel, PlayerProfile("player-cross-bp", "Saltwater Player"), bp25_store=store)
        first.set_bp42_authorizer(lambda action, resource, purpose: True)
        first_kernel.transition(Lifecycle.READY)
        first_kernel.close_bootstrap()
        self.assertTrue(first.execute("start").ok)
        self.assertTrue(first.execute('arrest consider AR-CROSS CASE-1 PERSON-1 SOURCE-1 AUTH-1 "Grounds"').ok)
        self.assertTrue(first.execute('arrest decide AR-CROSS AUTHORISED DEC-1 "Approved"').ok)
        self.assertTrue(first.execute('arrest execute AR-CROSS COMPLETED "Completed"').ok)

        second_kernel = RuntimeKernel(InMemoryRuntimeStore())
        second = PlayerCommandInterface(second_kernel, PlayerProfile("player-cross-bp", "Saltwater Player"), bp25_store=store)
        second.set_bp42_authorizer(lambda action, resource, purpose: True)
        second_kernel.transition(Lifecycle.READY)
        second_kernel.close_bootstrap()
        self.assertTrue(second.execute("start").ok)
        intake = second.execute("custody intake CU-CROSS AR-CROSS FAC-1 CELL-1")
        self.assertTrue(intake.ok, intake.message)
        self.assertIn("CU-CROSS", second.execute("custody list").message)

    def test_custody_intake_rejects_uncompleted_arrest_and_transfer_rejection(self):
        self.assertTrue(self.interface.execute(
            'arrest consider AR-PENDING CASE-1 PERSON-2 SOURCE-1 AUTH-1 "Grounds"'
        ).ok)
        failed = self.interface.execute("custody intake CU-PENDING AR-PENDING FAC-1 CELL-1")
        self.assertFalse(failed.ok)
        self._completed_arrest("AR-CU-3")
        self.assertTrue(self.interface.execute("custody intake CU-3 AR-CU-3 FAC-1 CELL-1").ok)
        self.assertTrue(self.interface.execute('custody transfer CU-3 FAC-2 AUTH-2 "Transfer"').ok)
        self.assertTrue(self.interface.execute('custody resolve CU-3 REJECTED - - AUTH-2 "Receiving NPC declined"').ok)
        shown = self.interface.execute("custody show CU-3")
        self.assertIn("HELD", shown.message)
        self.assertIn("FAC-1", shown.message)


    def test_custody_episode_restores_across_player_interface_restart(self):
        from runtime.bp25_arrests_store import PostgresBP25ArrestStore
        from runtime.bp26_custody_store import PostgresBP26CustodyStore
        from runtime.bp26_custody_controls import CustodyCellProfile
        from runtime.bp38_record_store import InMemoryRecordStore

        profile_resolver = lambda facility, cell: CustodyCellProfile(
            facility, cell, capacity=4, occupied=0, staffing_count=1,
            accessible=True, separation_groups=("GENERAL",),
            unavailable=False, source_ref="bp04-cell-register:test", verified_tick=0,
        )
        requirements_resolver = lambda person_ref: {
            "required_accessibility": False, "prohibited_separation_groups": (),
        }
        records = InMemoryRecordStore()
        arrest_store = PostgresBP25ArrestStore(records)
        custody_store = PostgresBP26CustodyStore(records)
        first_kernel = RuntimeKernel(InMemoryRuntimeStore())
        first = PlayerCommandInterface(
            first_kernel, PlayerProfile("player-bp26-restart", "Saltwater Player"),
            bp25_store=arrest_store, bp26_store=custody_store,
            bp26_cell_profile_resolver=profile_resolver,
            bp26_placement_requirements_resolver=requirements_resolver,
            bp26_handover_decision_resolver=lambda offer, facility, cell, tick: offer.arrive(tick).resolve(
                outcome="ACCEPTED", tick=tick,
                officer_ref="npc-director:detention-officer",
                reason="Receiving officer accepted test handover",
            ),
        )
        first.set_bp42_authorizer(lambda action, resource, purpose: True)
        first_kernel.transition(Lifecycle.READY)
        first_kernel.close_bootstrap()
        self.assertTrue(first.execute("start").ok)
        self.assertTrue(first.execute(
            'arrest consider AR-BP26-RESTORE CASE-1 PERSON-1 SOURCE-1 AUTH-1 "Grounds"'
        ).ok)
        self.assertTrue(first.execute(
            'arrest decide AR-BP26-RESTORE AUTHORISED DEC-1 "Approved"'
        ).ok)
        self.assertTrue(first.execute(
            'arrest execute AR-BP26-RESTORE COMPLETED "Completed"'
        ).ok)
        self.assertTrue(first.execute(
            "custody intake CU-BP26-RESTORE AR-BP26-RESTORE FAC-1 CELL-1"
        ).ok)
        self.assertTrue(first.execute(
            'custody check CU-BP26-RESTORE WC-1 COMPLETED "Routine check"'
        ).ok)

        # BP37's canonical runtime clock is restored independently from the
        # BP38 custody record; a fresh zero-tick kernel would be an invalid
        # simulation restart and must not be used for elapsed-time assertions.
        restored_runtime = RuntimeState(
            lifecycle=Lifecycle.READY, player_present=False,
            bootstrap_open=False, world_tick=first_kernel.status().world_tick,
        )
        second_kernel = RuntimeKernel(InMemoryRuntimeStore(state=restored_runtime))
        second = PlayerCommandInterface(
            second_kernel, PlayerProfile("player-bp26-restart", "Saltwater Player"),
            bp25_store=arrest_store, bp26_store=custody_store,
            bp26_cell_profile_resolver=profile_resolver,
            bp26_placement_requirements_resolver=requirements_resolver,
            bp26_handover_decision_resolver=lambda offer, facility, cell, tick: offer.arrive(tick).resolve(
                outcome="ACCEPTED", tick=tick,
                officer_ref="npc-director:detention-officer",
                reason="Receiving officer accepted test handover",
            ),
        )
        second.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(second.execute("start").ok)
        restored = second.execute("custody show CU-BP26-RESTORE")
        self.assertTrue(restored.ok, restored.message)
        self.assertIn("HELD", restored.message)
        self.assertIn("WC-1:COMPLETED", restored.message)
        self.assertIn("AR-BP26-RESTORE", restored.message)


if __name__ == "__main__":
    unittest.main()
