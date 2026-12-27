import unittest
from uuid import uuid4

from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.player_case_selection import InMemoryPlayerCaseSelectionStore
from runtime.bp38_record_store import InMemoryRecordStore
from runtime.bp19_interviews import PostgresInterviewStore
from runtime.bp20_surveillance import PostgresSurveillanceStore
from runtime.bp23_evidence_management import (
    register_exhibit, accept_initial_custody, record_condition, submit_for_forensics,
)
from runtime.bp23_evidence_store import PostgresBP23EvidenceStore
from runtime.bp24_forensic_store import PostgresBP24ForensicStore



class FakeBP04Lookup:
    def search(self, kind, query, limit=20):
        if kind == "address":
            return [{"address_id": "SWADDR-1", "address_label": "10 Harbour Avenue", "property_id": "SWPROP-1", "source_ref": "BP04:ADDR-SOURCE-1"}]
        if kind == "business":
            return [{"business_id": "SWBIZ-1", "trading_name": "Harbour Bank", "sector": "finance", "status": "active", "provenance": {"source_ref": "BP04:BIZ-SOURCE-1", "uncertainty": "source archive assertion"}}]
        return [{"property_id": "SWPROP-1", "primary_use": "commercial", "source_district_id": "SW-D01", "source_neighbourhood_id": "SW-D01-N1", "canonical_status": "VERIFIED", "provenance": {"source_ref": "BP04:PROP-SOURCE-1", "uncertainty": "source map locator only"}}]

    def property_detail(self, identifier):
        if identifier != "SWPROP-1":
            return None
        return {
            "property": {"property_id": identifier, "primary_use": "commercial", "source_district_id": "SW-D01", "source_neighbourhood_id": "SW-D01-N1", "provenance": {"source_ref": "BP04:PROP-SOURCE-1", "uncertainty": "source map locator only"}},
            "address": {"address_label": "10 Harbour Avenue", "address_id": "SWADDR-1", "source_ref": "BP04:ADDR-SOURCE-1"},
            "buildings": [{"building_id": "SWBLD-1"}],
            "businesses": [{"business_id": "SWBIZ-1", "trading_name": "Harbour Bank"}],
            "occupancies": [{"occupancy_id": "OCC-PRIVATE", "unit_id": "UNIT-PRIVATE"}],
            "access_points": [{"access_point_id": "AP-PRIVATE", "access_modes": ["staff_only"]}],
            "security_doors": [{"door_id": "DOOR-PRIVATE"}],
            "security_locks": [{"lock_id": "LOCK-PRIVATE"}],
            "access_zones": [{"zone_id": "ZONE-PRIVATE"}],
            "utility_connections": [{"utility_type": "power", "provider_organisation_id": "ORG-PRIVATE"}],
            "geography_binding": "source_geography_reference_only",
        }

    def address_detail(self, identifier):
        if identifier != "SWADDR-1":
            return None
        return {"address": {"address_id": identifier, "address_label": "10 Harbour Avenue", "property_id": "SWPROP-1", "road_id": "SW-R01", "district_id": "SW-D01", "neighbourhood_id": "SW-D01-N1", "source_ref": "BP04:ADDR-SOURCE-1"}, "geography_binding": "source_geography_reference_only"}

    def business_detail(self, identifier):
        if identifier != "SWBIZ-1":
            return None
        return {"business": {"business_id": identifier, "trading_name": "Harbour Bank", "sector": "finance", "status": "active", "employee_band": "20-49", "provenance": {"source_ref": "BP04:BIZ-SOURCE-1", "uncertainty": "source archive assertion"}}, "establishments": [{"establishment_id": "SWEST-1", "establishment_name": "Harbour Bank HQ", "address": {"address_label": "10 Harbour Avenue"}, "property_id": "SWPROP-1"}], "occupancies": [{"occupancy_id": "OCC-PRIVATE"}], "access_groups": [{"group_id": "ACCESS-PRIVATE"}], "utility_responsibilities": [{"utility_type": "power"}]}

    def business_staff_detail(self, identifier):
        return {"source_status": "VERIFIED", "staff": [{"person_id": "PERSON-PRIVATE", "person_name": "Private Employee", "role_title": "Security Officer", "employment_status": "active"}]}

    def get(self, kind, identifier):
        if identifier != "SWBLD-1":
            return None
        return {"record_type": kind, "building_id": identifier, "property_id": "SWPROP-1", "building_use": "office"}


class PlayerCommandInterfaceTests(unittest.TestCase):
    def setUp(self):
        self.store = InMemoryRuntimeStore()
        self.kernel = RuntimeKernel(self.store)
        self.profile = PlayerProfile("player-1", "Saltwater Player")
        self.interface = PlayerCommandInterface(self.kernel, self.profile)
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()


    def test_bp21_intelligence_player_commands_receive_evaluate_link_and_disseminate(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute("start").ok)
        received = self.interface.execute(
            'intelligence receive ITEM-PLAY SOURCE-1 NPC_REPORT ORIGIN-1 RESTRICTED "A fictional witness report" "Single witness; visibility was poor"'
        )
        self.assertTrue(received.ok, received.message)
        source_grade = self.interface.execute(
            'intelligence evaluate ITEM-PLAY EV-1 SOURCE_RELIABILITY C GAME-1 "Limited source history"'
        )
        self.assertTrue(source_grade.ok, source_grade.message)
        information_grade = self.interface.execute(
            'intelligence evaluate ITEM-PLAY EV-2 INFORMATION_CREDIBILITY UNKNOWN GAME-1 "Not independently checked"'
        )
        self.assertTrue(information_grade.ok, information_grade.message)
        corrected = self.interface.execute(
            'intelligence correct ITEM-PLAY "A corrected fictional witness report" "Single witness; visibility was poor" "Corrected an overstatement after review"'
        )
        self.assertTrue(corrected.ok, corrected.message)
        self.assertIn("corrected", corrected.message)
        linked = self.interface.execute(
            'intelligence link ITEM-PLAY BP20:OBS-1 "Related surveillance observation"'
        )
        self.assertTrue(linked.ok, linked.message)
        product = self.interface.execute(
            'intelligence product PROD-PLAY "Situation summary" "Case area" 3 ITEM-PLAY UNKNOWN "H1|MODERATE|The report may be accurate|No independent confirmation;H2|LOW|The report may be mistaken|Source account is unverified" "See individual hypothesis caveats" "No second account" "Single-source information" "No independent confirmation; copies share one claim"'
        )
        self.assertTrue(product.ok, product.message)
        shown = self.interface.execute("intelligence show ITEM-PLAY")
        self.assertIn("SOURCE_RELIABILITY C", shown.message)
        self.assertIn("INFORMATION_CREDIBILITY UNKNOWN", shown.message)
        self.assertIn("BP20:OBS-1", shown.message)
        product_shown = self.interface.execute("intelligence show PROD-PLAY")
        self.assertIn("The report may be accurate", product_shown.message)
        self.assertIn("The report may be mistaken", product_shown.message)
        self.assertIn("Hypothesis H2", product_shown.message)
        dissemination = self.interface.execute(
            'intelligence disseminate PROD-PLAY DIST-PLAY UNIT-1 "Operational awareness" AUTH-21 "Case area" "Do not treat as established fact" DELIVERED'
        )
        self.assertTrue(dissemination.ok, dissemination.message)
        self.assertIn("ITEM-PLAY", self.interface.execute("intelligence list").message)

    def test_bp21_intelligence_items_can_be_withdrawn_without_erasing_history(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute(
            'intelligence receive ITEM-WITHDRAW SOURCE-1 NPC_REPORT - INTERNAL "A fictional report" "Single source; unverified"'
        ).ok)
        withdrawn = self.interface.execute('intelligence withdraw ITEM-WITHDRAW "Source retracted the report"')
        self.assertTrue(withdrawn.ok, withdrawn.message)
        shown = self.interface.execute("intelligence show ITEM-WITHDRAW")
        self.assertIn("WITHDRAWN", shown.message)
        self.assertIn("ITEM_WITHDRAWN", shown.message)

    def test_bp23_evidence_player_commands_cover_custody_and_forensic_return(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute("start").ok)
        registered = self.interface.execute(
            'evidence register EX-PLAY PHYSICAL BP22:REC-1 BP22:SC-PLAY CASE-1 "Metal fragment"'
        )
        self.assertTrue(registered.ok, registered.message)
        custody = self.interface.execute("evidence custody EX-PLAY OFFICER-1 STORE-1")
        self.assertTrue(custody.ok, custody.message)
        dispatched = self.interface.execute(
            'evidence transfer EX-PLAY T-PLAY LAB-1 "Forensic examination"'
        )
        self.assertTrue(dispatched.ok, dispatched.message)
        pending = self.interface.execute("evidence show EX-PLAY")
        self.assertIn("OFFICER-1 / STORE-1", pending.message)
        accepted = self.interface.execute(
            'evidence accept EX-PLAY T-PLAY LAB-STORE "Received by laboratory"'
        )
        self.assertTrue(accepted.ok, accepted.message)
        condition = self.interface.execute(
            'evidence condition EX-PLAY C-1 OFFICER-1 "Packaging intact" "Visual check only"'
        )
        self.assertTrue(condition.ok, condition.message)
        packaged = self.interface.execute(
            'evidence package EX-PLAY PKG-1 SEAL-1 "Secure storage"'
        )
        self.assertTrue(packaged.ok, packaged.message)
        submitted = self.interface.execute(
            'evidence forensic-submit EX-PLAY FS-1 LAB-1 BP27:AUTH-1 "Specialist examination"'
        )
        self.assertTrue(submitted.ok, submitted.message)
        returned = self.interface.execute(
            'evidence forensic-return EX-PLAY LAB-1 OFFICER-2 STORE-2 BP24:REPORT-PLAY "Examination complete"'
        )
        self.assertTrue(returned.ok, returned.message)
        quarantined = self.interface.execute(
            'evidence quarantine EX-PLAY "Seal discrepancy requires review"'
        )
        self.assertTrue(quarantined.ok, quarantined.message)
        shown = self.interface.execute("evidence show EX-PLAY")
        self.assertIn("QUARANTINED", shown.message)
        self.assertIn("OFFICER-2 / STORE-2", shown.message)
        self.assertIn("BP22:REC-1", shown.message)
        self.assertIn("SEAL-1", shown.message)
        self.assertIn("Visual check only", shown.message)
        self.assertIn("EX-PLAY", self.interface.execute("evidence list").message)

        self.assertTrue(self.interface.execute(
            'evidence register EX-REJECT PHYSICAL BP22:REC-2 - CASE-1 "Glass fragment"'
        ).ok)
        self.assertTrue(self.interface.execute(
            "evidence custody EX-REJECT OFFICER-3 STORE-3"
        ).ok)
        self.assertTrue(self.interface.execute(
            'evidence transfer EX-REJECT T-REJECT LAB-2 "Move for review"'
        ).ok)
        rejected = self.interface.execute(
            'evidence reject EX-REJECT T-REJECT "Manifest mismatch"'
        )
        self.assertTrue(rejected.ok, rejected.message)
        rejected_show = self.interface.execute("evidence show EX-REJECT")
        self.assertIn("OFFICER-3 / STORE-3", rejected_show.message)
        self.assertIn("TRANSFER_REJECTED", rejected_show.message)

    def test_bp22_scene_player_commands_cover_lifecycle_access_search_notes_and_bp23_link(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute("start").ok)
        created = self.interface.execute(
            'scene create SC-PLAY ROOM BP04:PREM-1 AUTH-1 "Examine reported location"'
        )
        self.assertTrue(created.ok, created.message)
        for state in ("DESIGNATED", "ASSESSED", "CONTROLLED"):
            changed = self.interface.execute(
                f'scene state SC-PLAY {state} "Progress scene"'
            )
            self.assertTrue(changed.ok, changed.message)
        access = self.interface.execute(
            "scene access SC-PLAY ACCESS-1 PERSON-1 FIRST_RESPONDER ENTER Initial_response ZONE-1 UNCERTAIN"
        )
        self.assertTrue(access.ok, access.message)
        area = self.interface.execute(
            'scene area SC-PLAY AREA-1 "North room" "Not yet assessed"'
        )
        self.assertTrue(area.ok, area.message)
        progress = self.interface.execute(
            'scene area-status SC-PLAY AREA-1 PARTIAL "Furniture blocks one corner" "Incomplete coverage"'
        )
        self.assertTrue(progress.ok, progress.message)
        note = self.interface.execute(
            'scene note SC-PLAY NOTE-1 "A mark is visible" BP20:OBS-1 DIRECT "Origin unknown"'
        )
        self.assertTrue(note.ok, note.message)
        recovery = self.interface.execute(
            'scene recovery SC-PLAY BP23:REC-1 "Refer possible recovered item"'
        )
        self.assertTrue(recovery.ok, recovery.message)
        shown = self.interface.execute("scene show SC-PLAY")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("CONTROLLED", shown.message)
        self.assertIn("ACCESS-1", shown.message)
        self.assertIn("PARTIAL", shown.message)
        self.assertIn("Origin unknown", shown.message)
        self.assertIn("BP23:REC-1", shown.message)
        self.assertIn("SC-PLAY", self.interface.execute("scene list").message)

    def test_bp20_surveillance_player_commands_create_observe_and_assess_coverage(self):
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute(
            'surveillance create OP-PLAY CASE-1 INV-1 AUTH-1 AREA-1 "Check a reported timeline"'
        ).ok)
        self.assertTrue(self.interface.execute(
            'surveillance source OP-PLAY SRC-1 FIXED_SOURCE AREA-1 "Fictional fixed source" "Partial view"'
        ).ok)
        self.assertTrue(self.interface.execute("surveillance start OP-PLAY").ok)
        observed = self.interface.execute(
            'surveillance observe OP-PLAY OBS-1 SRC-1 uncertain "A vehicle passed" "Partial view"'
        )
        self.assertTrue(observed.ok, observed.message)
        shown = self.interface.execute("surveillance show OP-PLAY")
        self.assertIn("A vehicle passed", shown.message)
        self.assertIn("AUTH-1", shown.message)
        status = self.interface.execute("surveillance source-status OP-PLAY SRC-1 DEGRADED")
        self.assertTrue(status.ok, status.message)
        link = self.interface.execute("surveillance link OP-PLAY BP21-REPORT-1")
        self.assertTrue(link.ok, link.message)
        summary = self.interface.execute(
            'surveillance summary OP-PLAY SUM-1 OBS-1 "Brief player summary"'
        )
        self.assertTrue(summary.ok, summary.message)
        shown = self.interface.execute("surveillance show OP-PLAY")
        self.assertIn("BP21-REPORT-1", shown.message)
        self.assertIn("Brief player summary", shown.message)
        coverage = self.interface.execute("surveillance coverage OP-PLAY")
        self.assertIn("NO_AVAILABLE_COVERAGE", coverage.message)

    def test_bp20_surveillance_commands_restore_from_bp38_store(self):
        records = InMemoryRecordStore()
        first = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        first.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(first.execute("start").ok)
        self.assertTrue(first.execute(
            'surveillance create OP-DURABLE CASE-1 INV-1 AUTH-1 AREA-1 "Preserve observations"'
        ).ok)
        self.assertTrue(first.execute(
            'surveillance source OP-DURABLE SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Narrow view"'
        ).ok)
        self.assertTrue(first.execute("surveillance start OP-DURABLE").ok)
        self.assertTrue(first.execute(
            'surveillance observe OP-DURABLE OBS-1 SRC-1 uncertain "A vehicle passed" "Partial view"'
        ).ok)
        new_kernel = RuntimeKernel(InMemoryRuntimeStore())
        new_kernel.transition(Lifecycle.READY)
        new_kernel.close_bootstrap()
        second = PlayerCommandInterface(
            new_kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        second.set_bp42_authorizer(lambda action, resource, purpose: True)
        listing = second.execute("surveillance list")
        self.assertIn("OP-DURABLE", listing.message)
        restored = second.execute("surveillance show OP-DURABLE")
        self.assertIn("A vehicle passed", restored.message)
        self.assertIn("ACTIVE", restored.message)

    def test_bp19_interview_commands_create_record_turn_and_complete(self):
        self.assertTrue(self.interface.execute("start").ok)
        created = self.interface.execute('interview create INT-1 CASE-1 PERSON-1 "Establish timeline"')
        self.assertTrue(created.ok, created.message)
        self.assertIn("PLANNED", created.message)
        started = self.interface.execute("interview start INT-1")
        self.assertTrue(started.ok, started.message)
        turn = self.interface.execute('interview turn INT-1 PERSON-1 QUESTION "Where were you?"')
        self.assertTrue(turn.ok, turn.message)
        shown = self.interface.execute("interview show INT-1")
        self.assertTrue(shown.ok)
        self.assertIn("Where were you?", shown.message)
        self.assertTrue(self.interface.execute("interview complete INT-1").ok)
        self.assertIn("COMPLETED", self.interface.execute("interview show INT-1").message)


    def test_bp19_interview_commands_restore_from_bp38_store_in_a_new_interface(self):
        records = InMemoryRecordStore()
        durable = PostgresInterviewStore(records, actor_ref="player:integration")
        first = PlayerCommandInterface(
            self.kernel, self.profile, interview_store=durable,
        )
        first.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(first.execute("start").ok)
        self.assertTrue(first.execute(
            'interview create INT-DURABLE CASE-1 PERSON-1 "Preserve account"'
        ).ok)
        self.assertTrue(first.execute("interview start INT-DURABLE").ok)
        self.assertTrue(first.execute(
            'interview turn INT-DURABLE PERSON-1 ANSWER "I arrived before noon."'
        ).ok)

        new_kernel = RuntimeKernel(InMemoryRuntimeStore())
        new_kernel.transition(Lifecycle.READY)
        new_kernel.close_bootstrap()
        second = PlayerCommandInterface(
            new_kernel, self.profile,
            interview_store=PostgresInterviewStore(records, actor_ref="player:integration"),
        )
        second.set_bp42_authorizer(lambda action, resource, purpose: True)
        listing = second.execute("interview list")
        self.assertTrue(listing.ok, listing.message)
        self.assertIn("INT-DURABLE", listing.message)
        restored = second.execute("interview show INT-DURABLE")
        self.assertTrue(restored.ok, restored.message)
        self.assertIn("I arrived before noon.", restored.message)
        self.assertIn("ACTIVE", restored.message)

    def test_bp19_interview_create_requires_case_and_participant_source_reads(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            interview_store=PostgresInterviewStore(records, actor_ref="player:integration"),
        )
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: not (
                action == "read" and resource == "source:CASE-RESTRICTED"
            )
        )
        self.assertTrue(interface.execute("start").ok)
        result = interface.execute(
            'interview create INT-CASE-DENIED CASE-RESTRICTED PERSON-1 "Protected account"'
        )
        self.assertFalse(result.ok)
        self.assertEqual(interface.interview_store.list(), ())
        self.assertNotIn("INT-CASE-DENIED", result.message)

    def test_bp19_interview_list_hides_case_when_case_source_read_is_denied(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            interview_store=PostgresInterviewStore(records, actor_ref="player:integration"),
        )
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-CASE-SCOPE CASE-RESTRICTED PERSON-1 "Protected account"'
        ).ok)
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: resource != "case:CASE-RESTRICTED"
        )
        result = interface.execute("interview list")
        self.assertTrue(result.ok, result.message)
        self.assertEqual(result.message, "No accessible interviews have been recorded.")
        self.assertNotIn("INT-CASE-SCOPE", result.message)
        self.assertNotIn("CASE-RESTRICTED", result.message)

    def test_bp19_persisted_interview_read_requires_bp42_and_filters_dialogue_fields(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            interview_store=PostgresInterviewStore(records, actor_ref="player:integration"),
        )
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-SEC CASE-1 PERSON-1 "Protected account"'
        ).ok)
        self.assertTrue(interface.execute("interview start INT-SEC").ok)
        self.assertTrue(interface.execute(
            'interview turn INT-SEC PERSON-1 ANSWER "Sensitive witness account"'
        ).ok)
        interface.set_bp42_authorizer(None)

        denied_list = interface.execute("interview list")
        denied_show = interface.execute("interview show INT-SEC")
        self.assertFalse(denied_list.ok)
        self.assertEqual(denied_list.message, "Access denied.")
        self.assertFalse(denied_show.ok)
        self.assertEqual(denied_show.message, "Access denied.")

        interface.set_bp42_authorizer(
            lambda action, resource, purpose: not (
                action == "interview.read_field"
                and resource.endswith("/field/turns")
            )
        )
        listing = interface.execute("interview list")
        shown = interface.execute("interview show INT-SEC")
        self.assertTrue(listing.ok, listing.message)
        self.assertIn("INT-SEC", listing.message)
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("Interview: INT-SEC", shown.message)
        self.assertNotIn("Sensitive witness account", shown.message)
        self.assertNotIn("Turns:", shown.message)

    def test_bp20_surveillance_show_requires_source_owner_person_read(self):
        from runtime.bp20_surveillance import create_operation, register_source
        records = InMemoryRecordStore()
        store = PostgresSurveillanceStore(records)
        operation = create_operation(
            operation_id="OP-OWNER", case_id="CASE-1", investigation_id="INV-1",
            authority_ref="AUTH-1", scope="AREA-1", purpose="Purpose",
            actor_ref="player", tick=1, event_id="OP-OWNER:created",
        )
        operation = register_source(
            operation, source_id="SRC-1", source_type="FIXED_SOURCE",
            description="Fixed source", location_ref="AREA-1",
            limitations="Narrow view", actor_ref="player", tick=2,
            event_id="OP-OWNER:source", owner_ref="person:99",
        )
        store.save(operation, actor_ref="player:primary")
        interface = PlayerCommandInterface(
            self.kernel, self.profile, surveillance_store=store,
        )
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: resource != "person:99"
        )
        self.assertTrue(interface.execute("start").ok)
        result = interface.execute("surveillance show OP-OWNER")
        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertNotIn("person:99", result.message)

    def test_bp20_surveillance_observation_requires_source_read(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'surveillance create OP-SOURCE-OBS CASE-1 INV-1 AUTH-1 AREA-1 "Purpose"'
        ).ok)
        self.assertTrue(interface.execute(
            'surveillance source OP-SOURCE-OBS SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Narrow view"'
        ).ok)
        self.assertTrue(interface.execute("surveillance start OP-SOURCE-OBS").ok)
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: not (
                action == "read" and resource == "source:SRC-1"
            )
        )
        result = interface.execute(
            'surveillance observe OP-SOURCE-OBS OBS-1 SRC-1 uncertain "Observation" "Partial view"'
        )
        self.assertFalse(result.ok)
        self.assertEqual(
            interface.surveillance_store.get("OP-SOURCE-OBS", actor_ref="player:primary").observations, ()
        )

    def test_bp20_surveillance_summary_requires_source_read(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'surveillance create OP-SOURCE-SUM CASE-1 INV-1 AUTH-1 AREA-1 "Purpose"'
        ).ok)
        self.assertTrue(interface.execute(
            'surveillance source OP-SOURCE-SUM SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Narrow view"'
        ).ok)
        self.assertTrue(interface.execute("surveillance start OP-SOURCE-SUM").ok)
        self.assertTrue(interface.execute(
            'surveillance observe OP-SOURCE-SUM OBS-1 SRC-1 uncertain "Observation" "Partial view"'
        ).ok)
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: not (
                action == "read" and resource == "source:SRC-1"
            )
        )
        result = interface.execute(
            'surveillance summary OP-SOURCE-SUM SUM-1 OBS-1 "Summary content"'
        )
        self.assertFalse(result.ok)
        self.assertEqual(
            interface.surveillance_store.get("OP-SOURCE-SUM", actor_ref="player:primary").derivatives, ()
        )

    def test_bp20_surveillance_list_hides_operation_when_linked_case_is_inaccessible(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'surveillance create OP-CASE-SCOPE CASE-RESTRICTED INV-1 AUTH-1 AREA-1 "Purpose"'
        ).ok)
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: resource != "source:CASE-RESTRICTED"
        )
        result = interface.execute("surveillance list")
        self.assertTrue(result.ok, result.message)
        self.assertEqual(
            result.message, "No accessible surveillance operations have been recorded."
        )
        self.assertNotIn("OP-CASE-SCOPE", result.message)
        self.assertNotIn("CASE-RESTRICTED", result.message)

    def test_bp20_surveillance_create_requires_case_investigation_and_authority_reads(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: not (
                action == "read" and resource == "source:CASE-RESTRICTED"
            )
        )
        self.assertTrue(interface.execute("start").ok)
        result = interface.execute(
            'surveillance create OP-CASE-DENIED CASE-RESTRICTED INV-1 AUTH-1 AREA-1 "Purpose"'
        )
        self.assertFalse(result.ok)
        self.assertEqual(interface.surveillance_store.list(actor_ref="player:primary"), ())
        self.assertNotIn("OP-CASE-DENIED", result.message)

    def test_bp20_persisted_surveillance_read_requires_bp42_sources_and_fields(self):
        records = InMemoryRecordStore()
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=PostgresSurveillanceStore(records),
        )
        interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'surveillance create OP-SEC CASE-1 INV-1 AUTH-1 AREA-1 "Protected observation"'
        ).ok)
        self.assertTrue(interface.execute(
            'surveillance source OP-SEC SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Narrow view"'
        ).ok)
        self.assertTrue(interface.execute("surveillance start OP-SEC").ok)
        self.assertTrue(interface.execute(
            'surveillance observe OP-SEC OBS-1 SRC-1 uncertain "Sensitive vehicle observation" "Partial view"'
        ).ok)
        interface.set_bp42_authorizer(None)

        denied = interface.execute("surveillance show OP-SEC")
        self.assertFalse(denied.ok)
        self.assertEqual(denied.message, "Access denied.")

        interface.set_bp42_authorizer(
            lambda action, resource, purpose: not (
                action == "surveillance.read_field"
                and resource.endswith("/field/observations")
            )
        )
        shown = interface.execute("surveillance show OP-SEC")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("Operation: OP-SEC", shown.message)
        self.assertNotIn("Sensitive vehicle observation", shown.message)
        self.assertNotIn("Observations:", shown.message)
        coverage = interface.execute("surveillance coverage OP-SEC")
        self.assertFalse(coverage.ok)
        self.assertEqual(coverage.message, "Access denied.")

    def test_bp19_persisted_interview_mutations_require_action_scoped_bp42_grants(self):
        records = InMemoryRecordStore()
        interview_store = PostgresInterviewStore(records, actor_ref="player:integration")
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            interview_store=interview_store,
        )
        denied_create = interface.execute(
            'interview create INT-WRITE CASE-1 PERSON-1 "Protected interview"'
        )
        self.assertFalse(denied_create.ok)
        self.assertEqual(denied_create.message, "Access denied.")
        self.assertEqual(interview_store.list(), ())

        interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action in {"bp19.interview.create", "bp19.interview.update_state"}
                or (action == "read" and resource in {
                    "source:CASE-1", "source:PERSON-1"
                })
            )
        )
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-WRITE CASE-1 PERSON-1 "Protected interview"'
        ).ok)
        self.assertTrue(interface.execute("interview start INT-WRITE").ok)
        denied_turn = interface.execute(
            'interview turn INT-WRITE PERSON-1 ANSWER "Restricted turn"'
        )
        self.assertFalse(denied_turn.ok)
        self.assertEqual(denied_turn.message, "Access denied.")
        self.assertEqual(interview_store.get("INT-WRITE").turns, ())

    def test_bp20_persisted_surveillance_mutations_require_action_scoped_bp42_grants(self):
        records = InMemoryRecordStore()
        surveillance_store = PostgresSurveillanceStore(records)
        interface = PlayerCommandInterface(
            self.kernel, self.profile,
            surveillance_store=surveillance_store,
        )
        denied_create = interface.execute(
            'surveillance create OP-WRITE CASE-1 INV-1 AUTH-1 AREA-1 "Protected operation"'
        )
        self.assertFalse(denied_create.ok)
        self.assertEqual(denied_create.message, "Access denied.")
        self.assertEqual(surveillance_store.list(actor_ref="player:primary"), ())

        interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action in {
                    "bp20.surveillance.create",
                    "bp20.surveillance.add_source",
                    "bp20.surveillance.update_state",
                }
                or (action == "read" and resource in {
                    "source:CASE-1", "source:INV-1", "source:AUTH-1"
                })
            )
        )
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'surveillance create OP-WRITE CASE-1 INV-1 AUTH-1 AREA-1 "Protected operation"'
        ).ok)
        self.assertTrue(interface.execute(
            'surveillance source OP-WRITE SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Narrow view"'
        ).ok)
        self.assertTrue(interface.execute("surveillance start OP-WRITE").ok)
        denied_observation = interface.execute(
            'surveillance observe OP-WRITE OBS-1 SRC-1 uncertain "Restricted observation" "Partial view"'
        )
        self.assertFalse(denied_observation.ok)
        self.assertEqual(denied_observation.message, "Access denied.")
        self.assertEqual(surveillance_store.get("OP-WRITE", actor_ref="player:primary").observations, ())

    def test_bp19_player_commands_cover_roles_notices_pause_derivatives_and_disputes(self):
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute(
            'interview create INT-FULL CASE-1 PERSON-1 "Record witness account"'
        ).ok)
        role = self.interface.execute(
            "interview role INT-FULL PERSON-1 INTERVIEWEE"
        )
        self.assertTrue(role.ok, role.message)
        self.assertTrue(self.interface.execute("interview start INT-FULL").ok)
        turn = self.interface.execute(
            'interview turn INT-FULL PERSON-1 ANSWER "I arrived before noon."'
        )
        self.assertTrue(turn.ok, turn.message)
        pause = self.interface.execute("interview pause INT-FULL")
        self.assertTrue(pause.ok, pause.message)
        blocked = self.interface.execute(
            'interview turn INT-FULL PERSON-1 ANSWER "This must not be recorded."'
        )
        self.assertFalse(blocked.ok)
        self.assertTrue(self.interface.execute("interview resume INT-FULL").ok)
        derivative = self.interface.execute(
            'interview derivative INT-FULL SUMMARY-1 SUMMARY INT-FULL:turn:1 "Witness says they arrived before noon."'
        )
        self.assertTrue(derivative.ok, derivative.message)
        notice = self.interface.execute(
            'interview notice INT-FULL PERSON-1 DELIVERED AUTH-REF-1 "Interview rights notice delivered."'
        )
        self.assertTrue(notice.ok, notice.message)
        dispute = self.interface.execute(
            'interview dispute INT-FULL DISPUTE-1 SUMMARY-1 OPEN "Participant disputes the summary."'
        )
        self.assertTrue(dispute.ok, dispute.message)
        shown = self.interface.execute("interview show INT-FULL")
        self.assertIn("INTERVIEWEE", shown.message)
        self.assertIn("SUMMARY-1", shown.message)
        self.assertIn("NOTICE_DELIVERED", shown.message)
        self.assertIn("RECORD_DISPUTE", shown.message)
        self.assertIn("I arrived before noon.", shown.message)
        self.assertTrue(self.interface.execute("interview complete INT-FULL").ok)

    def test_bp19_interview_turn_requires_active_play_and_registered_speaker(self):
        self.assertFalse(self.interface.execute('interview create INT-2 CASE-1 PERSON-1 "Purpose"').ok)
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute('interview create INT-2 CASE-1 PERSON-1 "Purpose"').ok)
        self.assertTrue(self.interface.execute("interview start INT-2").ok)
        rejected = self.interface.execute('interview turn INT-2 UNKNOWN QUESTION "Words"')
        self.assertFalse(rejected.ok)
        self.assertIn("registered participant", rejected.message)

    def test_bp19_npc_turn_uses_director_response_and_known_source_check(self):
        calls = []
        def responder(record, npc_ref, kind, question, tick):
            calls.append((record, npc_ref, kind, question, tick))
            return {
                "content": "I saw the delivery van outside.",
                "source_ref": "BP22:SCENE-1",
                "known_source_refs": ("BP22:SCENE-1",),
            }
        interface = PlayerCommandInterface(
            self.kernel, self.profile, npc_interview_responder=responder,
            npc_source_authorizer=lambda npc_ref, source_ref, tick: True,
        )
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-NPC CASE-1 npc:person-1 "Establish observations"'
        ).ok)
        self.assertTrue(interface.execute("interview start INT-NPC").ok)
        result = interface.execute(
            'interview npc-turn INT-NPC npc:person-1 ANSWER "What did you see?"'
        )
        self.assertTrue(result.ok, result.message)
        shown = interface.execute("interview show INT-NPC")
        self.assertIn("I saw the delivery van outside.", shown.message)
        self.assertIn("npc:person-1 | ANSWER | I saw the delivery van outside. | source: BP22:SCENE-1", shown.message)
        prompt = calls[0][0]
        self.assertEqual(
            (prompt.interview_id, calls[0][1], calls[0][2], calls[0][3]),
            ("INT-NPC", "npc:person-1", "ANSWER", "What did you see?"),
        )
        self.assertEqual(prompt.interview_id, "INT-NPC")
        self.assertEqual(prompt.state, "ACTIVE")
        self.assertFalse(hasattr(prompt, "turns"))
        self.assertFalse(hasattr(prompt, "case_id"))
        self.assertFalse(hasattr(prompt, "participants"))
        self.assertFalse(hasattr(prompt, "derivatives"))

    def test_bp19_npc_turn_requires_independent_npc_source_authorizer(self):
        called = []
        def responder(*args):
            called.append(True)
            return {
                "content": "I saw something.",
                "source_ref": "BP22:SCENE-1",
                "known_source_refs": ("BP22:SCENE-1",),
            }
        interface = PlayerCommandInterface(
            self.kernel, self.profile, npc_interview_responder=responder,
        )
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-NPC-AUTH CASE-1 npc:person-auth "Purpose"'
        ).ok)
        self.assertTrue(interface.execute("interview start INT-NPC-AUTH").ok)
        result = interface.execute(
            'interview npc-turn INT-NPC-AUTH npc:person-auth ANSWER "What happened?"'
        )
        self.assertFalse(result.ok)
        self.assertIn("source authorization is not connected", result.message)
        self.assertEqual(called, [])

    def test_bp19_npc_turn_fails_closed_without_director_or_known_source(self):
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute(
            'interview create INT-NPC2 CASE-1 npc:person-2 "Purpose"'
        ).ok)
        self.assertTrue(self.interface.execute("interview start INT-NPC2").ok)
        disconnected = self.interface.execute(
            'interview npc-turn INT-NPC2 npc:person-2 ANSWER "What happened?"'
        )
        self.assertFalse(disconnected.ok)
        self.assertIn("not connected", disconnected.message)

        def ungrounded(*args):
            return {
                "content": "I know what happened.",
                "source_ref": "BP14:HIDDEN-TRUTH",
                "known_source_refs": (),
            }
        guarded_store = InMemoryRuntimeStore()
        guarded_kernel = RuntimeKernel(guarded_store)
        guarded_kernel.transition(Lifecycle.READY)
        guarded_kernel.close_bootstrap()
        guarded = PlayerCommandInterface(
            guarded_kernel, self.profile, npc_interview_responder=ungrounded,
            npc_source_authorizer=lambda npc_ref, source_ref, tick: True,
        )
        self.assertTrue(guarded.execute("start").ok)
        self.assertTrue(guarded.execute(
            'interview create INT-NPC3 CASE-1 npc:person-3 "Purpose"'
        ).ok)
        self.assertTrue(guarded.execute("interview start INT-NPC3").ok)
        denied = guarded.execute(
            'interview npc-turn INT-NPC3 npc:person-3 ANSWER "What happened?"'
        )
        self.assertFalse(denied.ok)
        self.assertEqual(denied.message, "NPC response source knowledge could not be verified.")

    def test_bp19_npc_turn_rejects_central_hidden_truth_namespace_even_if_listed_as_known(self):
        def responder(*args):
            return {
                "content": "I know the hidden answer.",
                "source_ref": "source:hidden_truth:case-1",
                "known_source_refs": ("source:hidden_truth:case-1",),
            }
        interface = PlayerCommandInterface(
            self.kernel, self.profile, npc_interview_responder=responder,
            npc_source_authorizer=lambda npc_ref, source_ref, tick: True,
        )
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-NPC-HIDDEN2 CASE-1 npc:person-hidden "Test knowledge boundary"'
        ).ok)
        self.assertTrue(interface.execute("interview start INT-NPC-HIDDEN2").ok)
        denied = interface.execute(
            'interview npc-turn INT-NPC-HIDDEN2 npc:person-hidden ANSWER "What happened?"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("hidden occurrence truth", denied.message)

    def test_bp19_npc_turn_rejects_hidden_truth_even_if_listed_as_known(self):
        def responder(*args):
            return {
                "content": "I know the hidden answer.",
                "source_ref": "BP14:HIDDEN-TRUTH",
                "known_source_refs": ("BP14:HIDDEN-TRUTH",),
            }

        interface = PlayerCommandInterface(
            self.kernel, self.profile, npc_interview_responder=responder,
            npc_source_authorizer=lambda npc_ref, source_ref, tick: True,
        )
        self.assertTrue(interface.execute("start").ok)
        self.assertTrue(interface.execute(
            'interview create INT-NPC-HIDDEN CASE-1 npc:person-hidden "Test knowledge boundary"'
        ).ok)
        self.assertTrue(interface.execute("interview start INT-NPC-HIDDEN").ok)
        denied = interface.execute(
            'interview npc-turn INT-NPC-HIDDEN npc:person-hidden ANSWER "What happened?"'
        )
        self.assertFalse(denied.ok)
        self.assertIn("hidden occurrence truth", denied.message)

    def test_bp19_empty_interview_list_uses_non_disclosing_empty_state(self):
        result = self.interface.execute("interview list")
        self.assertTrue(result.ok)
        self.assertEqual(result.message, "No accessible interviews have been recorded.")

    def test_bp02_travel_command_uses_injected_travel_service_and_authorised_player(self):
        class FakeTravel:
            def __init__(self):
                self.calls = []
            def start(self, **kwargs):
                self.calls.append(("start", kwargs))
                return "ROAD TRAVEL\\nState: completed"
            def continue_journey(self, journey_id):
                self.calls.append(("continue", journey_id))
                return "ROAD TRAVEL\\nState: completed"
            def stop(self, journey_id):
                self.calls.append(("stop", journey_id))
                return "ROAD JOURNEY STOPPED"
            def status(self):
                self.calls.append(("status",))
                return "ROAD TRAVEL STATUS\\nCurrent position: NODE-A"

        fake = FakeTravel()
        interface = PlayerCommandInterface(self.kernel, self.profile, road_travel=fake)
        interface.set_bp42_authorizer(lambda action, resource, purpose: action == "player.command.travel")
        journey_id = "f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a"
        status = interface.execute("travel status")
        started = interface.execute(f"travel start car NODE-A NODE-B {journey_id}")
        continued = interface.execute(f"travel continue {journey_id}")
        stopped = interface.execute(f"travel stop {journey_id}")
        self.assertTrue(status.ok, status.message)
        self.assertTrue(started.ok, started.message)
        self.assertTrue(continued.ok, continued.message)
        self.assertTrue(stopped.ok, stopped.message)
        self.assertEqual([call[0] for call in fake.calls], ["status", "start", "continue", "stop"])
        self.assertEqual(fake.calls[1][1]["mode"], "car")
        self.assertEqual(fake.calls[1][1]["origin_ref"], "NODE-A")
        self.assertEqual(fake.calls[1][1]["destination_ref"], "NODE-B")
        self.assertEqual(str(fake.calls[1][1]["journey_id"]), journey_id)

    def test_bp02_travel_command_fails_honestly_without_travel_service(self):
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        result = self.interface.execute("travel status")
        self.assertFalse(result.ok)
        self.assertIn("not connected", result.message)

    def test_help_and_unknown_commands(self):
        self.assertIn("status", self.interface.execute("help").message)
        self.assertNotIn("bingo", self.interface.execute("help").message)
        result = self.interface.execute("launch")
        self.assertFalse(result.ok)
        self.assertIn("Unknown command", result.message)

    def test_read_only_queries_do_not_mutate_runtime_state_or_event_history(self):
        commands = (
            "help", "status", "profile", "career", "where", "workspaces",
            "find address Harbour Avenue", "inspect property SWPROP-1",
        )
        before = self.kernel.status()
        events_before = tuple(self.store.events)
        for command in commands:
            with self.subTest(command=command):
                self.interface.execute(command)
                self.assertEqual(self.kernel.status(), before)
                self.assertEqual(tuple(self.store.events), events_before)

    def test_bingo_requires_a_selected_case_and_passes_only_that_case_to_revealer(self):
        unavailable = self.interface.execute("bingo")
        self.assertFalse(unavailable.ok)
        self.assertIn("not connected", unavailable.message)

        calls = []
        class CasePort:
            def get_case(self, case_id):
                return {
                    "case_id": case_id, "title": "Test case", "case_state": "ACTIVE",
                    "owner_ref": "npc-director:case-owner", "last_event_tick": 1,
                }

        interface = PlayerCommandInterface(
            self.kernel, self.profile, case_port=CasePort(),
            hidden_truth_revealer=lambda player_id, case_id, session_id: (
                calls.append((player_id, case_id)) or "Hidden case truth."
            ),
        )
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                (
                    action == "bp15.case.read_field"
                    and resource.startswith("case:CASE-")
                    and purpose == "case_view"
                )
                or (
                    action == "reveal_hidden_truth"
                    and resource in {
                        "hidden_truth/case/CASE-001",
                        "hidden_truth/case/CASE-002",
                    }
                    and purpose == "player_requested_reveal"
                )
            )
        )
        interface.set_bp42_reveal_session(uuid4())
        no_selection = interface.execute("bingo")
        self.assertFalse(no_selection.ok)
        self.assertIn("case show", no_selection.message)
        self.assertEqual(calls, [])

        opened = interface.execute("case show CASE-001")
        self.assertTrue(opened.ok)
        result = interface.execute("bingo")
        self.assertTrue(result.ok)
        self.assertEqual(result.message, "Hidden case truth.")
        self.assertEqual(calls, [(self.profile.player_id, "CASE-001")])

        interface.execute("case show CASE-002")
        interface.execute("bingo")
        self.assertEqual(calls[-1], (self.profile.player_id, "CASE-002"))
    def test_bingo_requires_a_bp42_authorizer_even_with_a_selected_case(self):
        class CasePort:
            def get_case(self, case_id):
                return {
                    "case_id": case_id, "title": "Test case", "case_state": "ACTIVE",
                    "owner_ref": "npc-director:case-owner", "last_event_tick": 1,
                }

        calls = []
        interface = PlayerCommandInterface(
            self.kernel, self.profile, case_port=CasePort(),
            hidden_truth_revealer=lambda player_id, case_id, session_id: (
                calls.append((player_id, case_id)) or "Hidden case truth."
            ),
        )
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp15.case.read_field"
                and resource.startswith("case:CASE-003/field/")
                and purpose == "case_view"
            )
        )
        interface.set_bp42_reveal_session(uuid4())
        self.assertTrue(interface.execute("case show CASE-003").ok)
        interface.set_bp42_authorizer(None)
        denied = interface.execute("bingo")
        self.assertFalse(denied.ok)
        self.assertIn("Access denied", denied.message)
        self.assertEqual(calls, [])

    def test_case_selection_survives_fresh_command_interface_for_same_session(self):
        calls = []
        class CasePort:
            def get_case(self, case_id):
                return {
                    "case_id": case_id, "title": "Test case", "case_state": "ACTIVE",
                    "owner_ref": "npc-director:case-owner", "last_event_tick": 1,
                }

        selection_store = InMemoryPlayerCaseSelectionStore()
        first = PlayerCommandInterface(
            self.kernel, self.profile, case_port=CasePort(),
            case_selection_store=selection_store, case_selection_key="session-001",
        )
        first.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp15.case.read_field"
                and resource.startswith("case:CASE-")
                and purpose == "case_view"
            )
        )
        self.assertTrue(first.execute("case show CASE-001").ok)

        # The production runtime composes a new interface per command. The shared
        # session store must carry only the selected case into the next instance.
        second = PlayerCommandInterface(
            self.kernel, self.profile, case_port=CasePort(),
            case_selection_store=selection_store, case_selection_key="session-001",
            hidden_truth_revealer=lambda player_id, case_id, session_id: (
                calls.append((player_id, case_id)) or "Hidden case truth."
            ),
        )
        second.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "reveal_hidden_truth"
                and resource == "hidden_truth/case/CASE-001"
                and purpose == "player_requested_reveal"
            )
        )
        second.set_bp42_reveal_session(uuid4())
        result = second.execute("bingo")
        self.assertTrue(result.ok, result.message)
        self.assertEqual(calls, [(self.profile.player_id, "CASE-001")])

        # A separate session must not inherit the first session's selection.
        third = PlayerCommandInterface(
            self.kernel, self.profile, case_port=CasePort(),
            case_selection_store=selection_store, case_selection_key="session-002",
            hidden_truth_revealer=lambda player_id, case_id, session_id: "wrong session",
        )
        denied = third.execute("bingo")
        self.assertFalse(denied.ok)
        self.assertIn("case show", denied.message)

    def test_profile_is_game_native_and_does_not_invent_officer(self):
        result = self.interface.execute("profile")
        self.assertTrue(result.ok)
        self.assertIn("not assigned", result.message)
        self.assertIn("not started", result.message)

    def test_start_pause_resume_and_quit_freeze_world(self):
        self.assertTrue(self.interface.execute("start").ok)
        self.assertEqual(self.kernel.status().lifecycle, Lifecycle.RUNNING)
        self.kernel.advance_tick()
        self.assertTrue(self.interface.execute("pause").ok)
        self.assertEqual(self.kernel.status().world_tick, 1)
        self.assertTrue(self.interface.execute("resume").ok)
        self.assertTrue(self.interface.execute("quit").quit_requested)
        self.assertEqual(self.kernel.status().lifecycle, Lifecycle.STOPPED)
        self.assertFalse(self.kernel.status().player_present)
        with self.assertRaises(Exception):
            self.kernel.advance_tick()

    def test_recruit_and_career_commands_fail_honestly_without_domain_adapter(self):
        recruit = self.interface.execute("recruit")
        career = self.interface.execute("career")
        self.assertFalse(recruit.ok)
        self.assertIn("not connected", recruit.message)
        self.assertFalse(career.ok)
        self.assertIn("not connected", career.message)

    def test_start_cannot_bypass_bootstrap_gate(self):
        store = InMemoryRuntimeStore()
        kernel = RuntimeKernel(store)
        kernel.transition(Lifecycle.READY)
        interface = PlayerCommandInterface(kernel, self.profile)
        result = interface.execute("start")
        self.assertFalse(result.ok)
        self.assertEqual(kernel.status().lifecycle, Lifecycle.READY)

    def test_explicit_start_reenters_after_quit_without_advancing_time(self):
        self.assertTrue(self.interface.execute("start").ok)
        self.assertEqual(self.kernel.status().world_tick, 0)

        self.assertTrue(self.interface.execute("quit").quit_requested)
        stopped = self.kernel.status()
        self.assertEqual(stopped.lifecycle, Lifecycle.STOPPED)
        self.assertFalse(stopped.player_present)
        self.assertEqual(stopped.world_tick, 0)

        self.assertTrue(self.interface.execute("status").ok)
        self.assertEqual(self.kernel.status().lifecycle, Lifecycle.STOPPED)
        self.assertFalse(self.kernel.status().player_present)
        self.assertEqual(self.kernel.status().world_tick, 0)

        restarted = self.interface.execute("start")
        self.assertTrue(restarted.ok, restarted.message)
        self.assertEqual(self.kernel.status().lifecycle, Lifecycle.RUNNING)
        self.assertTrue(self.kernel.status().player_present)
        self.assertEqual(self.kernel.status().world_tick, 0)

    def test_start_does_not_implicitly_resume_a_paused_simulation(self):
        self.assertTrue(self.interface.execute("start").ok)
        self.assertTrue(self.interface.execute("pause").ok)
        result = self.interface.execute("start")
        self.assertFalse(result.ok)
        self.assertIn("Use resume", result.message)
        self.assertEqual(self.kernel.status().lifecycle, Lifecycle.PAUSED)

    def test_bp24_forensic_player_commands_request_examine_review_and_issue_report(self):
        self.records = InMemoryRecordStore()
        evidence_store = PostgresBP23EvidenceStore(self.records)
        forensic_store = PostgresBP24ForensicStore(self.records)
        actor_ref = "player:player-1"
        for exhibit_id, case_ref, submission_ref in (
            ("EX-PLAY", "CASE-1", "SUB-PLAY"),
            ("EX-2", "CASE-2", "SUB-2"),
        ):
            exhibit = register_exhibit(
                exhibit_id=exhibit_id, description="Submitted trace sample",
                category="TRACE", source_refs=("bp22:source-" + exhibit_id,),
                case_refs=(case_ref,), actor_ref="player", tick=0,
                event_id=f"{exhibit_id}:registered",
            )
            exhibit = accept_initial_custody(
                exhibit, custodian_ref="person:OFFICER-1",
                location_ref="location:STORE-1", actor_ref="npc-director:handler",
                tick=0, event_id=f"{exhibit_id}:custody",
            )
            exhibit = record_condition(
                exhibit, condition_id=f"{exhibit_id}:COND",
                description="Sealed and intact", assessor_ref="person:OFFICER-1",
                tick=0, event_id=f"{exhibit_id}:condition",
                limitation="Visual only", actor_ref="player",
            )
            exhibit = submit_for_forensics(
                exhibit, submission_ref=submission_ref, lab_ref="lab:TRACE-1",
                authority_ref="AUTH-1", actor_ref="player", tick=0,
                event_id=f"{exhibit_id}:submitted", purpose="Trace comparison",
            )
            evidence_store.save_exhibit(exhibit, actor_ref=actor_ref)
        self.interface = PlayerCommandInterface(
            self.kernel, self.profile, evidence_store=evidence_store,
            forensic_store=forensic_store,
        )
        self.interface.set_bp42_authorizer(lambda action, resource, purpose: True)
        self.assertTrue(self.interface.execute("start").ok)
        requested = self.interface.execute(
            'forensics request FX-PLAY CASE-1 EX-PLAY "Trace comparison" "Can these submitted samples be compared?" TRACE METHOD-1 AUTH-1'
        )
        self.assertTrue(requested.ok, requested.message)
        accepted = self.interface.execute(
            'forensics status FX-PLAY ACCEPTED npc-director:examiner-1 METHOD-1 1.0 microscope-1 standard-1 competence-1 validation-1 "Limited to submitted material" "NPC Director assigns examiner"'
        )
        self.assertTrue(accepted.ok, accepted.message)
        started = self.interface.execute(
            'forensics status FX-PLAY IN_PROGRESS - - "Examination started"'
        )
        self.assertTrue(started.ok, started.message)
        sampled = self.interface.execute(
            'forensics sample FX-PLAY SAMP-1 EX-PLAY - CONSUME 1 0 0.1 mg lab:bench waste:controlled AUTH-1 "sealed" "opened" "Small destructive test"'
        )
        self.assertTrue(sampled.ok, sampled.message)
        finding = self.interface.execute(
            'forensics finding FX-PLAY F-1 OBSERVATION "A feature is visible in the submitted description" "No original material was independently inspected" - "Not quantified" OBSERVATION_ONLY SRC-1'
        )
        self.assertTrue(finding.ok, finding.message)
        completed = self.interface.execute(
            'forensics status FX-PLAY COMPLETED - - "Examination completed"'
        )
        self.assertTrue(completed.ok, completed.message)
        qa = self.interface.execute(
            'forensics qa FX-PLAY QA-1 npc-director:reviewer-1 bp24:qa-checklist-v1 PASS peer-1 "No deviations" "No corrective action required"'
        )
        self.assertTrue(qa.ok, qa.message)
        reviewed = self.interface.execute(
            'forensics status FX-PLAY REVIEWED - - "Independent quality review accepted"'
        )
        self.assertTrue(reviewed.ok, reviewed.message)
        report = self.interface.execute("forensics report FX-PLAY REPORT-1")
        self.assertTrue(report.ok, report.message)
        addendum = self.interface.execute(
            'forensics addendum FX-PLAY REPORT-1 "Clarification: this is not an identification conclusion"'
        )
        self.assertTrue(addendum.ok, addendum.message)
        shown = self.interface.execute("forensics show FX-PLAY")
        self.assertTrue(shown.ok, shown.message)
        self.assertIn("ISSUED", shown.message)
        self.assertIn("npc-director:examiner-1", shown.message)
        self.assertIn("No original material was independently inspected", shown.message)
        self.assertIn("REPORT-1 v2", shown.message)
        self.assertIn("Clarification:", shown.message)
        self.assertIn("BP23 versions:", shown.message)
        self.assertIn("FX-PLAY", self.interface.execute("forensics list").message)

        rejected_request = self.interface.execute(
            'forensics request FX-REJECT CASE-2 EX-2 "Initial review" "Is this item suitable?" TRACE METHOD-2 AUTH-1'
        )
        self.assertTrue(rejected_request.ok, rejected_request.message)
        rejected = self.interface.execute(
            'forensics status FX-REJECT REJECTED - - "Insufficient material"'
        )
        self.assertTrue(rejected.ok, rejected.message)
        rejected_show = self.interface.execute("forensics show FX-REJECT")
        self.assertTrue(rejected_show.ok, rejected_show.message)
        self.assertIn("REJECTED", rejected_show.message)

    def test_commands_reject_arguments_and_malformed_quotes(self):
        self.assertFalse(self.interface.execute("status extra").ok)
        self.assertFalse(self.interface.execute('"unterminated').ok)


    def test_find_address_and_business_are_connected_to_lookup(self):
        interface = PlayerCommandInterface(self.kernel, self.profile, bp04_lookup=FakeBP04Lookup())
        address = interface.execute("find address Harbour Avenue")
        business = interface.execute('find business "Harbour Bank"')
        self.assertTrue(address.ok)
        self.assertIn("SWADDR-1", address.message)
        self.assertIn("10 Harbour Avenue", address.message)
        self.assertIn("BP04:ADDR-SOURCE-1", address.message)
        self.assertIn("inspect <entity-type> <stable-id>", address.message)
        self.assertTrue(business.ok)
        self.assertIn("SWBIZ-1", business.message)
        self.assertIn("Harbour Bank", business.message)
        self.assertIn("status: active", business.message)
        self.assertIn("source: BP04:BIZ-SOURCE-1", business.message)
        self.assertIn("uncertainty: source archive assertion", business.message)
        property_result = interface.execute("find property Harbour")
        self.assertIn("status: VERIFIED", property_result.message)
        self.assertIn("source: BP04:PROP-SOURCE-1", property_result.message)
        self.assertIn("uncertainty: source map locator only", property_result.message)

    def test_inspect_property_address_business_and_building(self):
        interface = PlayerCommandInterface(self.kernel, self.profile, bp04_lookup=FakeBP04Lookup())
        prop = interface.execute("inspect property SWPROP-1")
        address = interface.execute("inspect address SWADDR-1")
        business = interface.execute("inspect business SWBIZ-1")
        building = interface.execute("inspect building SWBLD-1")
        self.assertIn("source_geography_reference_only", prop.message)
        for sensitive in ("AP-PRIVATE", "DOOR-PRIVATE", "LOCK-PRIVATE", "ZONE-PRIVATE", "ORG-PRIVATE", "OCC-PRIVATE"):
            self.assertNotIn(sensitive, prop.message)
        self.assertIn("SWPROP-1", address.message)
        self.assertIn("Source: BP04:ADDR-SOURCE-1", address.message)
        self.assertIn("Recorded / effective time: not recorded", address.message)
        self.assertIn("Uncertainty: not recorded", address.message)
        self.assertIn("SWEST-1", business.message)
        for sensitive in ("PERSON-PRIVATE", "Private Employee", "Security Officer", "ACCESS-PRIVATE", "OCC-PRIVATE"):
            self.assertNotIn(sensitive, business.message)
        self.assertIn("Source: BP04:BIZ-SOURCE-1", business.message)
        self.assertIn("Recorded / effective time: not recorded", business.message)
        self.assertIn("office", building.message)

    def test_lookup_commands_fail_honestly_without_lookup_provider(self):
        result = self.interface.execute("find address Harbour Avenue")
        self.assertFalse(result.ok)
        self.assertIn("not connected", result.message)

    def test_dispatch_command_uses_injected_authorised_console(self):
        class Console:
            def __init__(self):
                self.called = False
            def snapshot(self, incident_limit=25):
                self.called = True
                return {
                    "incidents": [{"incident_ref": "SWINC-100", "priority": 1,
                                   "severity_code": "high", "status": "OPEN"}],
                    "dispatchable_unit_profiles": [{"unit_id": "SWPS-UNIT-PATROL",
                        "official_name": "Patrol Unit", "dispatch_eligible": False,
                        "readiness_reason": "resources_not_ready"}],
                    "eligible_unit_count": 0,
                }
            def render(self, snapshot):
                from runtime.bp11_dispatcher_console import PostgresDispatcherConsole
                return PostgresDispatcherConsole.render(snapshot)

        console = Console()
        interface = PlayerCommandInterface(self.kernel, self.profile, dispatch_console=console)
        result = interface.execute("dispatch")
        self.assertTrue(result.ok)
        self.assertTrue(console.called)
        self.assertIn("SWINC-100", result.message)
        self.assertIn("NOT ELIGIBLE", result.message)
        self.assertIn("read-only", result.message.lower())

    def test_dispatch_command_routes_to_durable_console_execute(self):
        class DurableConsole:
            def __init__(self): self.arguments = None
            def execute(self, arguments=()):
                self.arguments = arguments
                return "Dispatch authorised for SWI-0000005."
        console = DurableConsole()
        interface = PlayerCommandInterface(
            self.kernel, self.profile, dispatch_console=console
        )
        result = interface.execute("dispatch assign 5")
        self.assertTrue(result.ok)
        self.assertEqual(console.arguments, ("assign", "5"))
        self.assertIn("SWI-0000005", result.message)

    def test_dispatch_command_fails_honestly_without_console(self):
        result = self.interface.execute("dispatch")
        self.assertFalse(result.ok)
        self.assertIn("not connected", result.message)

    def test_bingo_is_recognised_but_requires_the_authorised_reveal_service(self):
        result = self.interface.execute("bingo")
        self.assertFalse(result.ok)
        self.assertIn("Hidden-truth reveal service is not connected", result.message)

    def test_backend_exception_details_are_not_exposed_by_dispatch(self):
        class BrokenConsole:
            def execute(self, arguments=()):
                raise RuntimeError("postgres://secret-host/private-db token=hidden")
        interface = PlayerCommandInterface(
            self.kernel, self.profile, dispatch_console=BrokenConsole()
        )
        result = interface.execute("dispatch assign SWINC-1")
        self.assertFalse(result.ok)
        self.assertIn("Check the authorised dispatch record", result.message)
        self.assertNotIn("secret-host", result.message)
        self.assertNotIn("token=", result.message)

    def test_bp42_authorizer_binding_restores_nested_request_context(self):
        interface = PlayerCommandInterface(self.kernel, self.profile)
        outer = interface.bind_bp42_authorizer(
            lambda action, resource, purpose: True
        )
        self.assertTrue(interface._bp42_allowed("read", "case:1", "test"))
        inner = interface.bind_bp42_authorizer(
            lambda action, resource, purpose: False
        )
        self.assertFalse(interface._bp42_allowed("read", "case:1", "test"))
        interface.reset_bp42_authorizer(inner)
        self.assertTrue(interface._bp42_allowed("read", "case:1", "test"))
        interface.reset_bp42_authorizer(outer)
        self.assertFalse(interface._bp42_allowed("read", "case:1", "test"))

    def test_chief_shortlist_requires_candidate_read_for_every_disclosed_personnel_record(self):
        class FakeCycle:
            def __init__(self):
                self.opened = False
                self.rendered = False

            def open_for_current_outgoing_term(self):
                self.opened = True

            def current_cycle(self):
                return (
                    "CYCLE-1",
                    (
                        {"personnel_id": "PERSONNEL-1"},
                        {"personnel_id": "PERSONNEL-2"},
                    ),
                    "service_year_interview",
                )

            def render_current_cycle(self):
                self.rendered = True
                return "Confidential Chief shortlist"

        cycle = FakeCycle()
        interface = PlayerCommandInterface(
            self.kernel, self.profile, chief_selection_cycle=cycle,
        )
        interface.set_bp42_authorizer(
            lambda action, resource, purpose: (
                action == "bp05.chief.selection.read"
                or (
                    action == "bp05.chief.selection.candidate.read"
                    and resource == "personnel:PERSONNEL-1"
                )
            )
        )

        result = interface.execute("chief selection")

        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Access denied.")
        self.assertTrue(cycle.opened)
        self.assertFalse(cycle.rendered)

    def test_backend_exception_details_are_not_exposed_by_chief(self):
        class BrokenRenewal:
            def pending_offer(self):
                raise RuntimeError("postgres://secret-host/private-db token=hidden")
        interface = PlayerCommandInterface(
            self.kernel, self.profile, chief_renewal=BrokenRenewal()
        )
        result = interface.execute("chief status")
        self.assertFalse(result.ok)
        self.assertIn("Check the current succession record", result.message)
        self.assertNotIn("secret-host", result.message)
        self.assertNotIn("token=", result.message)

    def test_property_lookup_exception_details_are_not_exposed(self):
        class BrokenLookup:
            def search(self, kind, query, limit=20):
                raise RuntimeError("postgres://secret-host/private-db token=hidden")
        interface = PlayerCommandInterface(
            self.kernel, self.profile, bp04_lookup=BrokenLookup()
        )
        result = interface.execute("find address Harbour")
        self.assertFalse(result.ok)
        self.assertEqual(result.message, "Property lookup unavailable.")
        self.assertNotIn("secret-host", result.message)
        self.assertNotIn("token=", result.message)



if __name__ == "__main__":
    unittest.main()
