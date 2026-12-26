"""End-to-end BP16 adapter integration against disposable PostgreSQL."""
import os
from dataclasses import replace
import unittest
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import psycopg

from runtime.postgres_case_port import PostgresCasePort
from runtime.bp16_investigation import (
    create_investigation, add_lead, add_objective, add_task, link_source,
    record_source_supersession, create_handover, acknowledge_handover,
    submit_specialist_request,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort, PostgresInvestigationPortError
from runtime.bp16_npc_readiness import BP16NPCReadinessError, PostgresBP16NPCReadinessReader
from runtime.postgres_bp16_specialist_owner_port import PostgresBP16SpecialistOwnerPort
from runtime.postgres_bp16_specialist_workflow_service import PostgresBP16SpecialistWorkflowService
from runtime.bp16_specialist_bridge import (
    SpecialistDispatch, progress_bp19_interview, assess_bp20_surveillance_coverage,
)
from runtime import bp17_victims_witnesses, bp19_interviews, bp20_surveillance
from runtime.bp16_player_service import player_investigation_access_policy
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActorKind, GameGrant, InMemoryGameAccessAudit,
)
from runtime.recovery import PostgresRecoveryStore, CheckpointSource


@unittest.skipUnless(os.environ.get("DATABASE_URL"), "disposable PostgreSQL is required")
class BP16PostgresIntegrationTests(unittest.TestCase):
    def _owner_read_policy(self):
        # Integration reads use the same explicit BP42 source boundary as the live service.
        return GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "source:*",
                      "specialist_owner_record_read"),
        ), InMemoryGameAccessAudit(), "bp16-postgres-owner-read")

    def _owner_dispatches(self, owner_port, investigation_id):
        return owner_port.get_dispatches(
            investigation_id, access_policy=self._owner_read_policy(),
            actor_ref="player",
        )

    def _owner_registry(self, owner_port, investigation_id):
        return owner_port.load_registry(
            investigation_id, access_policy=self._owner_read_policy(),
            actor_ref="player",
        )

    def test_specialist_dispatch_atomically_saves_bp16_bp15_and_owner_record(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])
        class DurableAuthority:
            def __init__(self): self.calls = []
            def require_authority(self, **kwargs): self.calls.append(kwargs)
        case_port = PostgresCasePort(connect)
        case_port.register_case(case_id="SW-CASE-BP16-ATOMIC-DISPATCH",
            title="BP16 atomic specialist dispatch",
            creation_basis="Disposable atomic specialist dispatch acceptance",
            actor_ref="player", tick=82000, source_ref="acceptance:bp16:atomic-dispatch",
            idempotency_key="bp16:atomic-dispatch:case:create",
            owner_ref="npc-director:case-owner")
        inv = create_investigation(investigation_id="INV-BP16-ATOMIC-DISPATCH",
            case_id="SW-CASE-BP16-ATOMIC-DISPATCH", title="Atomic specialist request",
            actor_ref="player", tick=82001)
        inv = submit_specialist_request(inv, request_id="REQ-BP16-ATOMIC-DISPATCH",
            owner_division="BP19", requested_action="Interview",
            scope="Registered participant", purpose="Obtain an interview record",
            authority_ref="AUTH:BP30:ATOMIC-DISPATCH", actor_ref="player", tick=82002,
            reason="Player requests interview")
        investigation_port = PostgresInvestigationPort(connect)
        investigation_port.save(inv, expected_version=0, actor_ref="player", tick=82002,
            reason="Persist submitted specialist request",
            idempotency_key="bp16:atomic-dispatch:request-save")
        owner_port = PostgresBP16SpecialistOwnerPort(connect)
        authority = DurableAuthority()
        service = PostgresBP16SpecialistWorkflowService(
            connect, investigation_port, owner_port,
            player_investigation_access_policy(), authority)
        payload = {"interview_id":"INT-BP16-ATOMIC-DISPATCH",
                   "participants":["PERSON-BP16-ATOMIC"],
                   "purpose":"Obtain an interview record"}
        result = service.dispatch("INV-BP16-ATOMIC-DISPATCH",
            "REQ-BP16-ATOMIC-DISPATCH", payload, actor_ref="player", tick=82003,
            event_id="REQ-BP16-ATOMIC-DISPATCH:DISPATCH",
            reason="Player directed BP19 dispatch",
            investigation_idempotency_key="bp16:atomic-dispatch:inv-save",
            owner_event_id="REQ-BP16-ATOMIC-DISPATCH:OWNER-CREATE",
            owner_idempotency_key="bp16:atomic-dispatch:owner-save")
        self.assertEqual(result["owner_division"], "BP19")
        self.assertEqual(result["investigation_record_version"], 2)
        self.assertEqual(result["owner_record_version"], 1)
        self.assertFalse(result["replayed"])
        self.assertEqual(authority.calls[0]["action"], "specialist_dispatch")
        persisted = investigation_port.get("INV-BP16-ATOMIC-DISPATCH")
        request = next(item for item in persisted.items
                       if item.record_id == "REQ-BP16-ATOMIC-DISPATCH")
        self.assertEqual(request.status, "SUBMITTED")
        self.assertEqual(dict(request.attributes)["dispatch_ref"], "BP19:INT-BP16-ATOMIC-DISPATCH")
        owner_records = self._owner_dispatches(owner_port, "INV-BP16-ATOMIC-DISPATCH")
        self.assertEqual(owner_records[0].dispatch.record_ref, "INT-BP16-ATOMIC-DISPATCH")
        self.assertIsInstance(owner_records[0].dispatch.source_record, bp19_interviews.Interview)
        active = service.progress("INV-BP16-ATOMIC-DISPATCH",
            "REQ-BP16-ATOMIC-DISPATCH", "INTERVIEW", operation="STATE",
            actor_ref="player", authority_ref="AUTH:BP30:ATOMIC-DISPATCH",
            tick=82004, reason="Activate interview", event_id="EV-OWNER-ACTIVE",
            idempotency_key="bp16:atomic-dispatch:owner-active", state="ACTIVE")
        self.assertEqual(active["owner_record_version"], 2)
        active_replay = service.progress("INV-BP16-ATOMIC-DISPATCH",
            "REQ-BP16-ATOMIC-DISPATCH", "INTERVIEW", operation="STATE",
            actor_ref="player", authority_ref="AUTH:BP30:ATOMIC-DISPATCH",
            tick=82004, reason="Activate interview", event_id="EV-OWNER-ACTIVE",
            idempotency_key="bp16:atomic-dispatch:owner-active", state="ACTIVE")
        self.assertTrue(active_replay["replayed"])
        turn = service.progress("INV-BP16-ATOMIC-DISPATCH",
            "REQ-BP16-ATOMIC-DISPATCH", "INTERVIEW", operation="TURN",
            actor_ref="player", authority_ref="AUTH:BP30:ATOMIC-DISPATCH",
            tick=82005, reason="Record interview answer", event_id="EV-OWNER-TURN",
            idempotency_key="bp16:atomic-dispatch:owner-turn",
            turn_id="TURN-BP16-ATOMIC", speaker_ref="PERSON-BP16-ATOMIC",
            kind="ANSWER", content="I can provide an account.",
            source_ref="BP21:INTEL:ATOMIC-SOURCE")
        self.assertEqual(turn["owner_record_version"], 3)
        restored = self._owner_dispatches(owner_port, "INV-BP16-ATOMIC-DISPATCH")[0].dispatch.source_record
        self.assertEqual(restored.state, "ACTIVE")
        self.assertEqual(restored.turns[0].turn_id, "TURN-BP16-ATOMIC")
        progressed = investigation_port.get("INV-BP16-ATOMIC-DISPATCH")
        progress_items = [item for item in progressed.items if item.kind == "SPECIALIST_PROGRESS"]
        self.assertEqual({item.record_id for item in progress_items},
            {"EV-OWNER-ACTIVE","EV-OWNER-TURN"})
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT count(*) FROM sw_police.case_event WHERE investigation_id=%s AND investigation_event_id IN (%s,%s)",
                    ("INV-BP16-ATOMIC-DISPATCH","EV-OWNER-ACTIVE:BP16","EV-OWNER-TURN:BP16"),
                )
                self.assertEqual(cur.fetchone()[0], 2)
        replay = service.dispatch("INV-BP16-ATOMIC-DISPATCH",
            "REQ-BP16-ATOMIC-DISPATCH", payload, actor_ref="player", tick=82006,
            event_id="REQ-BP16-ATOMIC-DISPATCH:DISPATCH",
            reason="Player repeated dispatch command",
            investigation_idempotency_key="bp16:atomic-dispatch:inv-save",
            owner_event_id="REQ-BP16-ATOMIC-DISPATCH:OWNER-CREATE",
            owner_idempotency_key="bp16:atomic-dispatch:owner-save")
        self.assertTrue(replay["replayed"])
        self.assertEqual(len(self._owner_dispatches(owner_port, "INV-BP16-ATOMIC-DISPATCH")), 1)


    def test_source_supersession_persists_original_version_actor_time_reason_and_link(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])
        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP16-SOURCE-SUPERSESSION",
            title="BP16 source correction persistence",
            creation_basis="Disposable source supersession acceptance",
            actor_ref="player", tick=84000,
            source_ref="acceptance:bp16:source-supersession",
            idempotency_key="bp16:source-supersession:case:create",
            owner_ref="npc-director:case-owner",
        )
        investigation = create_investigation(
            investigation_id="INV-BP16-SOURCE-SUPERSESSION",
            case_id="SW-CASE-BP16-SOURCE-SUPERSESSION",
            title="Source correction persistence",
            actor_ref="player", tick=84001,
        )
        investigation = link_source(
            investigation, source_ref="SOURCE-ORIGINAL", source_version="v1",
            actor_ref="player", tick=84002, reason="Link original source",
            event_id="SOURCE-ORIGINAL-LINK",
        )
        investigation = add_lead(
            investigation, lead_id="LEAD-SOURCE-SUPERSESSION",
            description="Initial account requiring verification",
            basis="Original account recorded at intake",
            actor_ref="player", tick=84003, reason="Record initial lead",
            source_refs=("SOURCE-ORIGINAL",),
            source_versions={"SOURCE-ORIGINAL": "v1"},
        )
        investigation = record_source_supersession(
            investigation, old_source_ref="SOURCE-ORIGINAL",
            new_source_ref="SOURCE-CORRECTED", old_version="v1",
            new_version="v2", actor_ref="player", tick=84004,
            reason="Source owner issued a correction",
            event_id="SOURCE-CORRECTION-EVENT",
            affected_lead_ids=("LEAD-SOURCE-SUPERSESSION",),
        )
        port = PostgresInvestigationPort(connect)
        port.save(
            investigation, expected_version=0, actor_ref="player", tick=84004,
            reason="Persist source supersession",
            idempotency_key="bp16:source-supersession:save",
        )
        persisted = port.get("INV-BP16-SOURCE-SUPERSESSION")
        self.assertIn("SOURCE-ORIGINAL", persisted.source_refs)
        self.assertIn("SOURCE-CORRECTED", persisted.source_refs)
        original = next(item for item in persisted.items
                        if item.record_id == "SRC:SOURCE-ORIGINAL")
        corrected_source = next(item for item in persisted.items
                                if item.record_id == "SRC:SOURCE-CORRECTED")
        self.assertEqual(dict(original.attributes)["source_version"], "v1")
        self.assertEqual(dict(corrected_source.attributes)["source_version"], "v2")
        lead = next(item for item in persisted.items
                    if item.record_id == "LEAD-SOURCE-SUPERSESSION")
        lead_attrs = dict(lead.attributes)
        self.assertEqual(lead_attrs["basis"], "Original account recorded at intake")
        self.assertEqual(dict(lead_attrs["source_versions"]), {"SOURCE-ORIGINAL": "v1"})
        self.assertEqual(
            lead_attrs["source_corrections"],
            (("SOURCE-ORIGINAL", "v1", "SOURCE-CORRECTED", "v2",
              "SOURCE-CORRECTION-EVENT"),),
        )
        correction = next(item for item in persisted.items
                          if item.record_id == "SOURCE-SUPERSESSION:SOURCE-CORRECTION-EVENT")
        correction_attrs = dict(correction.attributes)
        self.assertEqual(correction_attrs["old_source_ref"], "SOURCE-ORIGINAL")
        self.assertEqual(correction_attrs["old_source_version"], "v1")
        self.assertEqual(correction_attrs["new_source_ref"], "SOURCE-CORRECTED")
        self.assertEqual(correction_attrs["new_source_version"], "v2")
        self.assertEqual(correction_attrs["affected_lead_ids"],
                         ("LEAD-SOURCE-SUPERSESSION",))
        self.assertTrue(correction_attrs["prior_decisions_unchanged"])
        event = next(item for item in persisted.events
                     if item.event_id == "SOURCE-CORRECTION-EVENT")
        self.assertEqual(event.actor_ref, "player")
        self.assertEqual(event.tick, 84004)
        self.assertEqual(event.reason, "Source owner issued a correction")
        self.assertEqual(set(event.source_refs),
                         {"SOURCE-ORIGINAL", "SOURCE-CORRECTED"})

    def test_bp20_surveillance_progress_is_durable_authorised_and_coverage_bounded(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])
        class DurableAuthority:
            def __init__(self): self.calls = []
            def require_authority(self, **kwargs): self.calls.append(kwargs)
        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP20-DURABLE", title="BP20 bounded surveillance",
            creation_basis="Disposable BP20 owner workflow acceptance",
            actor_ref="player", tick=83000, source_ref="acceptance:bp16:bp20",
            idempotency_key="bp16:bp20:case:create",
            owner_ref="npc-director:case-owner",
        )
        investigation = create_investigation(
            investigation_id="INV-BP20-DURABLE", case_id="SW-CASE-BP20-DURABLE",
            title="Bounded surveillance enquiry", actor_ref="player", tick=83001)
        investigation = submit_specialist_request(
            investigation, request_id="REQ-BP20-DURABLE",
            owner_division="BP20", requested_action="Create surveillance operation",
            scope="One defined fictional source area", purpose="Record bounded coverage",
            authority_ref="AUTH:BP30:BP20-DURABLE", actor_ref="player", tick=83002,
            reason="Player requests BP20 surveillance review")
        investigation_port = PostgresInvestigationPort(connect)
        investigation_port.save(
            investigation, expected_version=0, actor_ref="player", tick=83002,
            reason="Persist BP20 specialist request",
            idempotency_key="bp16:bp20:request:save")
        owner_port = PostgresBP16SpecialistOwnerPort(connect)
        authority = DurableAuthority()
        policy = player_investigation_access_policy()
        service = PostgresBP16SpecialistWorkflowService(
            connect, investigation_port, owner_port, policy, authority)
        dispatched = service.dispatch(
            "INV-BP20-DURABLE", "REQ-BP20-DURABLE",
            {"operation_id":"OP20-DURABLE",
             "purpose":"Record bounded coverage",
             "scope":"One defined fictional source area"},
            actor_ref="player", tick=83003,
            event_id="REQ-BP20-DURABLE:DISPATCH",
            reason="Player-directed BP20 dispatch",
            investigation_idempotency_key="bp16:bp20:dispatch:investigation",
            owner_event_id="REQ-BP20-DURABLE:OWNER-CREATE",
            owner_idempotency_key="bp16:bp20:dispatch:owner",
        )
        self.assertEqual(dispatched["owner_division"], "BP20")
        progressed = service.progress(
            "INV-BP20-DURABLE", "REQ-BP20-DURABLE", "SURVEILLANCE",
            operation="SOURCE", actor_ref="player",
            authority_ref="AUTH:BP30:BP20-DURABLE", tick=83004,
            reason="Record one bounded surveillance source",
            event_id="EV-BP20-SOURCE",
            idempotency_key="bp16:bp20:source:1",
            source_id="CAMERA-BP20-DURABLE", source_type="FIXED_SOURCE",
            description="Fictional fixed source",
            location_ref="SW-SPATIAL-BP20-1",
            limitations="Coverage is limited to the defined field of view.",
        )
        self.assertEqual(progressed["owner_record_version"], 2)
        self.assertEqual(authority.calls[-1]["action"], "surveillance_progress")
        registry, versions = self._owner_registry(owner_port, "INV-BP20-DURABLE")
        self.assertEqual(versions, {"REQ-BP20-DURABLE": 2})
        operation = registry.dispatches[0].source_record
        self.assertIsInstance(operation, bp20_surveillance.SurveillanceOperation)
        self.assertEqual(len(operation.sources), 1)
        assessment = assess_bp20_surveillance_coverage(
            investigation_port.get("INV-BP20-DURABLE"), registry,
            request_id="REQ-BP20-DURABLE", actor_ref="player",
            access_policy=policy,
        )
        self.assertEqual(assessment.coverage_state,
                         "COVERAGE_WITH_NO_RECORDED_OBSERVATIONS")
        self.assertIn("not evidence", assessment.conclusion)
        self.assertIn("absent", assessment.conclusion)


    def test_bp16_specialist_owner_record_is_durable_typed_versioned_and_progressable(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])
        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP16-OWNER", title="BP16 specialist owner persistence",
            creation_basis="Disposable specialist owner record acceptance",
            actor_ref="player", tick=81000, source_ref="acceptance:bp16:owner",
            idempotency_key="bp16:owner:case:create",
            owner_ref="npc-director:case-owner",
        )
        inv = create_investigation(investigation_id="INV-BP16-OWNER",
            case_id="SW-CASE-BP16-OWNER", title="Persistent interview owner record",
            actor_ref="player", tick=81001)
        inv = submit_specialist_request(inv, request_id="REQ-BP16-OWNER",
            owner_division="BP19", requested_action="Interview",
            scope="One registered participant", purpose="Record an interview",
            authority_ref="AUTH:BP30:OWNER", actor_ref="player", tick=81002,
            reason="Player requests BP19 interview")
        investigation_port = PostgresInvestigationPort(connect)
        investigation_port.save(inv, expected_version=0, actor_ref="player",
            authority_ref="AUTH:BP30:OWNER", tick=81002,
            reason="Persist BP19 specialist request", idempotency_key="bp16:owner:inv:save:1")

        interview = bp19_interviews.create_interview(
            interview_id="INT-BP16-OWNER", case_id="SW-CASE-BP16-OWNER",
            participants=("PERSON-BP16-OWNER",), purpose="Record an interview",
            actor="player", tick=81003, event_id="EV-INT-BP16-OWNER")
        dispatch = SpecialistDispatch(
            "REQ-BP16-OWNER", "BP19", "INT-BP16-OWNER", "a" * 64,
            "player", 81003, interview,
        )
        owner_port = PostgresBP16SpecialistOwnerPort(connect)
        first = owner_port.save_dispatch("INV-BP16-OWNER", dispatch,
            expected_version=0, actor_ref="player", tick=81003,
            reason="Persist BP19 owner record", event_id="EV-OWNER-CREATE",
            idempotency_key="bp16:owner:save:1")
        self.assertEqual(first, {"record_version":1,"replayed":False})

        registry, versions = self._owner_registry(owner_port, "INV-BP16-OWNER")
        self.assertEqual(versions, {"REQ-BP16-OWNER":1})
        self.assertIsInstance(registry.dispatches[0].source_record, bp19_interviews.Interview)
        policy = player_investigation_access_policy()
        registry, active_interview = progress_bp19_interview(inv, registry,
            request_id="REQ-BP16-OWNER", actor_ref="player", tick=81004,
            access_policy=policy, operation="STATE", state="ACTIVE",
            event_id="EV-INT-BP16-ACTIVE")
        active_dispatch = registry.dispatches[0]
        second = owner_port.save_dispatch("INV-BP16-OWNER", active_dispatch,
            expected_version=1, actor_ref="player", tick=81004,
            reason="Activate persisted interview", event_id="EV-OWNER-ACTIVE",
            idempotency_key="bp16:owner:save:2")
        self.assertEqual(second, {"record_version":2,"replayed":False})

        registry, versions = self._owner_registry(owner_port, "INV-BP16-OWNER")
        registry, updated_interview = progress_bp19_interview(inv, registry,
            request_id="REQ-BP16-OWNER", actor_ref="player", tick=81005,
            access_policy=policy, operation="TURN", turn_id="TURN-BP16-OWNER",
            speaker_ref="PERSON-BP16-OWNER", kind="ANSWER",
            content="I can provide an account of the event.",
            source_ref="BP21:INTEL:OWNER-SOURCE")
        updated_dispatch = registry.dispatches[0]
        third = owner_port.save_dispatch("INV-BP16-OWNER", updated_dispatch,
            expected_version=2, actor_ref="player", tick=81005,
            reason="Persist interview turn", event_id="EV-OWNER-TURN",
            idempotency_key="bp16:owner:save:3")
        self.assertEqual(third, {"record_version":3,"replayed":False})

        restored = self._owner_dispatches(owner_port, "INV-BP16-OWNER")
        self.assertEqual(len(restored), 1)
        restored_interview = restored[0].dispatch.source_record
        self.assertIsInstance(restored_interview, bp19_interviews.Interview)
        self.assertEqual(restored_interview.state, "ACTIVE")
        self.assertEqual(restored_interview.turns[0].turn_id, "TURN-BP16-OWNER")
        replay = owner_port.save_dispatch("INV-BP16-OWNER", updated_dispatch,
            expected_version=2, actor_ref="player", tick=81005,
            reason="Persist interview turn", event_id="EV-OWNER-TURN",
            idempotency_key="bp16:owner:save:3")
        self.assertTrue(replay["replayed"])
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT count(*) FROM sw_police.investigation_specialist_owner_event
                       WHERE investigation_id=%s AND request_id=%s""",
                    ("INV-BP16-OWNER","REQ-BP16-OWNER"),
                )
                self.assertEqual(cur.fetchone()[0], 3)

        # BP17 uses the same typed, append-only owner store. Confidential participant
        # snapshots require an additional BP42 purpose beyond ordinary owner reads.
        case_port.register_case(
            case_id="SW-CASE-BP17-OWNER", title="BP17 participant persistence",
            creation_basis="Disposable BP17 typed owner acceptance",
            actor_ref="player", tick=81100, source_ref="acceptance:bp17:owner",
            idempotency_key="bp17:owner:case:create",
            owner_ref="npc-director:case-owner",
        )
        participant_inv = create_investigation(
            investigation_id="INV-BP17-OWNER", case_id="SW-CASE-BP17-OWNER",
            title="Persistent participant record", actor_ref="player", tick=81101)
        participant_inv = submit_specialist_request(participant_inv,
            request_id="REQ-BP17-OWNER", owner_division="BP17",
            requested_action="Register participant", scope="One case participant",
            purpose="Record victim or witness role", authority_ref="AUTH:BP30:BP17",
            actor_ref="player", tick=81102, reason="Register BP17 participant")
        investigation_port.save(participant_inv, expected_version=0,
            actor_ref="player", authority_ref="AUTH:BP30:BP17", tick=81102,
            reason="Persist BP17 request", idempotency_key="bp17:owner:inv:save")
        participant = bp17_victims_witnesses.create_participant(
            participant_id="PART-BP17-OWNER", person_ref="PERSON-BP17-OWNER",
            case_id="SW-CASE-BP17-OWNER", role="WITNESS",
            source_ref="BP19:STATEMENT-BP17", actor_ref="player", tick=81103,
            source_version=2)
        participant = bp17_victims_witnesses.set_confidentiality(
            participant, state="RESTRICTED", authority_ref="AUTH:BP30:BP17-PRIVACY",
            actor_ref="player", tick=81104, reason="Protect participant details",
            event_id="EV-BP17-PRIVACY")
        participant_dispatch = SpecialistDispatch(
            "REQ-BP17-OWNER", "BP17", "PART-BP17-OWNER", "b" * 64,
            "player", 81103, participant)
        participant_owner = owner_port.save_dispatch("INV-BP17-OWNER",
            participant_dispatch, expected_version=0, actor_ref="player",
            tick=81104, reason="Persist BP17 participant",
            event_id="EV-BP17-OWNER", idempotency_key="bp17:owner:save")
        self.assertEqual(participant_owner, {"record_version":1,"replayed":False})
        workflow_policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "dispatch_specialist",
                      "investigation:INV-BP17-OWNER", "specialist_request", True),
            GameGrant(GameActorKind.PLAYER, "read", "source:*",
                      "specialist_owner_record_read", True),
            GameGrant(GameActorKind.PLAYER, "read", "source:*",
                      "participant_confidential_read", True),
            GameGrant(GameActorKind.PLAYER, "read", "source:*",
                      "specialist_progress_source", True),
        ), InMemoryGameAccessAudit(), "bp17-durable-workflow")
        class DurableAuthority:
            def require_authority(self, **kwargs):
                return None
        service = PostgresBP16SpecialistWorkflowService(
            connect, investigation_port, owner_port, workflow_policy, DurableAuthority())
        progressed = service.progress(
            "INV-BP17-OWNER", "REQ-BP17-OWNER", "PARTICIPANT", operation="NEED_DETAIL",
            actor_ref="player", authority_ref="AUTH:BP30:BP17", tick=81105,
            reason="Record participant accessibility need", event_id="EV-BP17-NEED",
            idempotency_key="bp17:owner:need-detail", need_category="ACCESSIBILITY",
            need_detail="Step-free access requested", source_ref="BP19:STATEMENT-BP17",
            source_version=4, attributed_to="PARTICIPANT")
        self.assertEqual(progressed["owner_record_version"], 2)
        replayed = service.progress(
            "INV-BP17-OWNER", "REQ-BP17-OWNER", "PARTICIPANT", operation="NEED_DETAIL",
            actor_ref="player", authority_ref="AUTH:BP30:BP17", tick=81105,
            reason="Record participant accessibility need", event_id="EV-BP17-NEED",
            idempotency_key="bp17:owner:need-detail", need_category="ACCESSIBILITY",
            need_detail="Step-free access requested", source_ref="BP19:STATEMENT-BP17",
            source_version=4, attributed_to="PARTICIPANT")
        self.assertTrue(replayed["replayed"])
        with self.assertRaises(PermissionError):
            owner_port.get_dispatches("INV-BP17-OWNER",
                access_policy=self._owner_read_policy(), actor_ref="player")
        confidential_policy = workflow_policy
        restored_participants = owner_port.get_dispatches(
            "INV-BP17-OWNER", access_policy=confidential_policy, actor_ref="player")
        self.assertEqual(len(restored_participants), 1)
        restored_participant = restored_participants[0].dispatch.source_record
        self.assertIsInstance(restored_participant, bp17_victims_witnesses.ParticipantRecord)
        self.assertEqual(restored_participant.confidentiality_state, "RESTRICTED")
        self.assertEqual(restored_participant.needs_details[0].detail,
                         "Step-free access requested")
        self.assertEqual(restored_participant.source_versions,
                         (("BP19:STATEMENT-BP17", 2), ("BP19:STATEMENT-BP17", 4)))

    def test_bp16_npc_readiness_reader_executes_against_canonical_bp06_bp08_schema(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])
        # The PKG-001 database intentionally has no opening personnel seed.
        # A missing UUID still forces PostgreSQL to parse/plan the complete
        # BP06/BP08 query and resolve every referenced canonical relation.
        with self.assertRaisesRegex(
            BP16NPCReadinessError, "BP06 personnel record does not exist"
        ):
            PostgresBP16NPCReadinessReader(connect).read(
                "00000000-0000-0000-0000-000000000000", world_tick=0
            )

    def test_bp06_bp08_readiness_has_no_fabricated_opening_candidates_or_assignments(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        # PKG-001 deliberately starts without invented opening personnel or
        # roster assignments. Verify the real consolidated SQL projections,
        # not merely their function definitions, return no eligible candidates.
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT count(*) FROM sw_police.roster_slot_npc_candidates_at_tick(0)"
                )
                self.assertEqual(cur.fetchone()[0], 0)
                cur.execute(
                    "SELECT count(*) FROM sw_police.roster_slot_eligibility_at_tick(0)"
                )
                self.assertEqual(cur.fetchone()[0], 0)
                cur.execute(
                    "SELECT count(*) FROM sw_police.duty_roster_assignment "
                    "WHERE assignment_state='assigned'"
                )
                self.assertEqual(cur.fetchone()[0], 0)

        # A syntactically valid but absent canonical personnel UUID must still
        # fail closed through the BP16 readiness adapter.
        with self.assertRaisesRegex(
            BP16NPCReadinessError, "BP06 personnel record does not exist"
        ):
            PostgresBP16NPCReadinessReader(connect).read(
                "00000000-0000-0000-0000-000000000001", world_tick=0
            )

    def test_concurrent_investigation_edits_preserve_winner_and_reject_stale_writer(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        PostgresCasePort(connect).register_case(
            case_id="SW-CASE-BP16-CONCURRENT", title="BP16 concurrent edits",
            creation_basis="Concurrent optimistic-version acceptance",
            actor_ref="player", tick=73000, source_ref="acceptance:bp16:concurrent",
            idempotency_key="bp16:concurrent:case:create",
            owner_ref="npc-director:case-owner",
        )
        base = create_investigation(
            investigation_id="INV-BP16-CONCURRENT", case_id="SW-CASE-BP16-CONCURRENT",
            title="Concurrent investigation edits", actor_ref="player", tick=73001)
        port = PostgresInvestigationPort(connect)
        initial = port.save(base, expected_version=0, actor_ref="player", tick=73001,
            reason="Create concurrency baseline", idempotency_key="bp16:concurrent:save:0")
        self.assertEqual(initial["record_version"], 1)

        left = add_task(base, task_id="TASK-CONCURRENT-LEFT",
            description="Left-hand concurrent edit", actor_ref="player", tick=73002,
            reason="Prepare left concurrent edit")
        right = add_task(base, task_id="TASK-CONCURRENT-RIGHT",
            description="Right-hand concurrent edit", actor_ref="player", tick=73002,
            reason="Prepare right concurrent edit")
        barrier = Barrier(2)

        def save_variant(snapshot, key):
            barrier.wait(timeout=5)
            try:
                result = port.save(snapshot, expected_version=1, actor_ref="player",
                    tick=73002, reason="Concurrent edit arbitration", idempotency_key=key)
                return ("saved", result)
            except PostgresInvestigationPortError as exc:
                return ("conflict", str(exc))

        with ThreadPoolExecutor(max_workers=2) as pool:
            outcomes = list(pool.map(
                lambda pair: save_variant(*pair),
                ((left, "bp16:concurrent:left"), (right, "bp16:concurrent:right")),
            ))

        self.assertEqual([kind for kind, _ in outcomes].count("saved"), 1, outcomes)
        self.assertEqual([kind for kind, _ in outcomes].count("conflict"), 1, outcomes)
        winner = port.get("INV-BP16-CONCURRENT")
        self.assertEqual(winner.version, 2)  # One accepted domain edit advances the snapshot version.
        self.assertEqual(len(winner.tasks), 1)
        self.assertIn(winner.tasks[0].task_id,
            {"TASK-CONCURRENT-LEFT", "TASK-CONCURRENT-RIGHT"})
        history = port.history("INV-BP16-CONCURRENT")
        self.assertEqual(len(history), 2)
        self.assertEqual(history[-1]["event_kind"], "INVESTIGATION_SNAPSHOT_SAVED")

    def test_pending_handover_survives_bp39_checkpoint_restore_and_acknowledgement(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP16-HANDOVER", title="BP16 interrupted handover",
            creation_basis="Disposable checkpoint recovery acceptance",
            actor_ref="player", tick=72000, source_ref="acceptance:bp16:handover",
            idempotency_key="bp16:handover:case:create",
            owner_ref="npc-director:case-owner",
        )
        inv = create_investigation(
            investigation_id="INV-BP16-HANDOVER", case_id="SW-CASE-BP16-HANDOVER",
            title="Pending handover recovery", actor_ref="player", tick=72001)
        inv = add_task(inv, task_id="TASK-HANDOVER-1",
            description="Review the outstanding source record",
            actor_ref="player", tick=72002, reason="Create open handover task",
            knowledge_refs=("BP19:INTERVIEW:HANDOVER-1",))
        inv = add_lead(inv, lead_id="LEAD-HANDOVER-1",
            description="Unresolved source account", basis="Source-linked open enquiry",
            actor_ref="player", tick=72003, reason="Preserve unresolved lead on handover",
            source_refs=("BP21:INTEL:HANDOVER-1",),
            source_versions={"BP21:INTEL:HANDOVER-1":"v1"})
        inv = create_handover(inv, handover_id="HO-BP39-1", from_ref="player",
            to_ref="npc-director:receiving-investigator",
            open_task_refs=("TASK-HANDOVER-1",),
            knowledge_refs=("BP19:INTERVIEW:HANDOVER-1","BP21:INTEL:HANDOVER-1"),
            unresolved_lead_refs=("LEAD-HANDOVER-1",),
            restrictions=("Do not infer beyond listed source material",),
            actor_ref="player", tick=72004, reason="Transfer pending investigative work")
        port = PostgresInvestigationPort(connect)
        # Inject a persistence failure after the BP16 snapshot writer has run:
        # the chronology projection rejects a NULL source reference. Both writes
        # must roll back together, leaving the same handover safe to retry.
        broken_event = replace(inv.events[-1], source_refs=(None,))
        broken = replace(inv, events=(*inv.events[:-1], broken_event))
        with self.assertRaises(PostgresInvestigationPortError):
            port.save(broken, expected_version=0, actor_ref="player", tick=72004,
                reason="Persist pending handover before simulated interruption",
                idempotency_key="bp16:handover:save:1")
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT count(*) FROM sw_police.investigation_record WHERE investigation_id=%s",
                    ("INV-BP16-HANDOVER",),
                )
                self.assertEqual(cur.fetchone()[0], 0)
                cur.execute(
                    "SELECT count(*) FROM sw_police.case_event WHERE investigation_id=%s",
                    ("INV-BP16-HANDOVER",),
                )
                self.assertEqual(cur.fetchone()[0], 0)

        saved = port.save(inv, expected_version=0, actor_ref="player", tick=72004,
            reason="Persist pending handover before simulated interruption",
            idempotency_key="bp16:handover:save:1")
        self.assertEqual(saved["record_version"], 1)

        recovery = PostgresRecoveryStore(connect)
        checkpoint_id = recovery.capture_checkpoint(CheckpointSource(
            environment="disposable-ci", project="saltwater", branch="main",
            database="saltwater_test", actor_ref="test:bp16-handover",
            approval_ref="approval:bp16-handover"))
        manifest = recovery.validate_checkpoint(checkpoint_id)
        self.assertTrue(all(manifest["gates"][gate]["status"] == "pass"
            for gate in ("schema_watermark", "runtime_and_tick", "event_work",
                         "append_only_history", "population_cap")))
        port.bind_checkpoint(str(checkpoint_id), "INV-BP16-HANDOVER", 1)

        # Simulate a fresh process/connection by loading only from PostgreSQL.
        recovered = port.get("INV-BP16-HANDOVER")
        handover = next(x for x in recovered.items if x.record_id == "HO-BP39-1")
        self.assertEqual(handover.status, "PENDING")
        self.assertEqual(dict(handover.attributes)["to_ref"], "npc-director:receiving-investigator")
        self.assertEqual(dict(handover.attributes)["knowledge_refs"],
            ("BP19:INTERVIEW:HANDOVER-1","BP21:INTEL:HANDOVER-1"))
        self.assertEqual(dict(handover.attributes)["open_task_refs"], ("TASK-HANDOVER-1",))
        self.assertEqual(dict(handover.attributes)["unresolved_lead_refs"], ("LEAD-HANDOVER-1",))
        self.assertEqual(dict(dict(handover.attributes)["source_versions"]),
            {"BP21:INTEL:HANDOVER-1":"v1"})
        self.assertEqual(dict(handover.attributes)["restrictions"],
            ("Do not infer beyond listed source material",))

        acknowledged = acknowledge_handover(recovered, handover_id="HO-BP39-1",
            receiving_actor_ref="npc-director:receiving-investigator", tick=72005,
            reason="Receiving investigator accepts the outstanding work",
            event_id="HO-BP39-ACK")
        self.assertEqual(acknowledged.items[-1].status, "ACKNOWLEDGED")
        result = port.save(acknowledged, expected_version=1, actor_ref="npc-director:receiving-investigator",
            tick=72005, reason="Persist acknowledged handover after recovery",
            idempotency_key="bp16:handover:save:2")
        self.assertEqual(result["record_version"], 2)
        restored = port.get("INV-BP16-HANDOVER")
        self.assertEqual(next(x for x in restored.items if x.record_id == "HO-BP39-1").status,
            "ACKNOWLEDGED")
        self.assertEqual(restored.events[-1].event_id, "HO-BP39-ACK")

    def test_case_linked_investigation_snapshot_replay_update_and_restore(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP16-PORT", title="BP16 adapter integration",
            creation_basis="Disposable PostgreSQL integration test",
            actor_ref="player", tick=71000, source_ref="acceptance:bp16:port",
            idempotency_key="bp16:port:case:create",
            owner_ref="npc-director:case-owner",
        )
        inv = create_investigation(
            investigation_id="INV-BP16-PORT", case_id="SW-CASE-BP16-PORT",
            title="Persistent investigation integration", actor_ref="player", tick=71001,
        )
        inv = add_lead(inv, lead_id="BP16-PORT-LEAD", description="Unverified account",
            basis="Linked source reference", actor_ref="player", tick=71002,
            reason="Record an open line of enquiry", source_refs=("BP19:STATEMENT-PORT",),
            source_versions={"BP19:STATEMENT-PORT":"v1"})
        port = PostgresInvestigationPort(connect)

        unknown_case_inv = create_investigation(
            investigation_id="INV-BP16-UNKNOWN-CASE",
            case_id="SW-CASE-BP16-DOES-NOT-EXIST",
            title="Must not persist against an unknown case",
            actor_ref="player", tick=71001,
        )
        with self.assertRaises(PostgresInvestigationPortError):
            port.save(
                unknown_case_inv, expected_version=0, actor_ref="player",
                tick=71001, reason="Reject invalid BP15 case reference",
                idempotency_key="bp16:port:invalid-case",
            )

        first = port.save(inv, expected_version=0, actor_ref="player", tick=71002,
            reason="Initial investigation snapshot", idempotency_key="bp16:port:save:1")
        self.assertEqual(first["record_version"], 1)
        self.assertFalse(first["replayed"])

        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT investigation_event_id,event_kind
                       FROM sw_police.case_event
                       WHERE case_id=%s AND investigation_id=%s
                       ORDER BY investigation_event_id""",
                    ("SW-CASE-BP16-PORT", "INV-BP16-PORT"),
                )
                projected = cur.fetchall()
        self.assertEqual({row[0] for row in projected},
            {event.event_id for event in inv.events})
        self.assertTrue(all(row[1] == "INVESTIGATION_ACTIVITY_RECORDED"
            for row in projected))
        self.assertEqual(case_port.get_case("SW-CASE-BP16-PORT")["case_state"],
            "REGISTERED")

        replay = port.save(inv, expected_version=0, actor_ref="player", tick=71002,
            reason="Initial investigation snapshot", idempotency_key="bp16:port:save:1")
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["record_version"], 1)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT count(*) FROM sw_police.case_event
                       WHERE case_id=%s AND investigation_id=%s""",
                    ("SW-CASE-BP16-PORT", "INV-BP16-PORT"),
                )
                self.assertEqual(cur.fetchone()[0], len(inv.events))

        restored = port.get("INV-BP16-PORT")
        self.assertIsNotNone(restored)
        self.assertEqual(restored.case_id, "SW-CASE-BP16-PORT")
        self.assertEqual(restored.items[0].record_id, "BP16-PORT-LEAD")

        # BP39 global checkpoint plus a BP16 domain manifest: after a process/
        # connection restart, the BP16 snapshot, source refs and event history
        # must match the checkpoint binding.
        recovery = PostgresRecoveryStore(connect)
        checkpoint_id = recovery.capture_checkpoint(CheckpointSource(
            environment="disposable-ci", project="saltwater", branch="main",
            database="saltwater_test", actor_ref="test:bp16",
            approval_ref="approval:bp16-checkpoint"))
        global_manifest = recovery.validate_checkpoint(checkpoint_id)
        for gate in ("schema_watermark", "runtime_and_tick", "event_work",
                     "append_only_history", "population_cap"):
            self.assertEqual(global_manifest["gates"][gate]["status"], "pass", gate)
        bound = port.bind_checkpoint(str(checkpoint_id), "INV-BP16-PORT", 1)
        self.assertFalse(bound["replayed"])
        binding_replay = port.bind_checkpoint(str(checkpoint_id), "INV-BP16-PORT", 1)
        self.assertTrue(binding_replay["replayed"])
        binding = port.validate_checkpoint_binding(str(checkpoint_id), "INV-BP16-PORT")
        self.assertTrue(binding["valid"])
        self.assertEqual(binding["gates"], {
            "snapshot_digest": True, "record_version": True,
            "event_count": True, "source_references": True,
        })

        updated = add_objective(restored, objective_id="BP16-PORT-OBJ",
            statement="Reconcile the source account", rationale="Open enquiry",
            actor_ref="player", tick=71003, reason="Add investigative objective")
        saved = port.save(updated, expected_version=1, actor_ref="player", tick=71003,
            reason="Add objective to durable investigation", idempotency_key="bp16:port:save:2")
        self.assertEqual(saved["record_version"], 2)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT investigation_event_id FROM sw_police.case_event
                       WHERE case_id=%s AND investigation_id=%s""",
                    ("SW-CASE-BP16-PORT", "INV-BP16-PORT"),
                )
                projected_ids = {row[0] for row in cur.fetchall()}
        self.assertEqual(projected_ids, {event.event_id for event in updated.events})

        final = port.get("INV-BP16-PORT")
        self.assertEqual(len(final.items), 2)
        history = port.history("INV-BP16-PORT")
        self.assertEqual(len(history), 2)
        self.assertEqual([x["effective_tick"] for x in history], [71002, 71003])
        # A later write is detected as a post-checkpoint divergence, not silently
        # accepted as if it were the checkpoint state.
        divergence = port.validate_checkpoint_binding(str(checkpoint_id), "INV-BP16-PORT")
        self.assertFalse(divergence["valid"])
        self.assertFalse(divergence["gates"]["snapshot_digest"])

        self.assertFalse(divergence["gates"]["record_version"])

        # Two independent writers use the same expected version. Exactly one
        # may win; the loser must receive a stale-version conflict, not overwrite.
        def competing_write(objective_id):
            candidate = add_objective(final, objective_id=objective_id,
                statement=f"Competing objective {objective_id}", rationale="Race test",
                actor_ref="player", tick=71004, reason="Concurrent acceptance")
            try:
                return port.save(candidate, expected_version=2, actor_ref="player",
                    tick=71004, reason=f"Concurrent writer {objective_id}",
                    idempotency_key=f"bp16:port:race:{objective_id}")["record_version"]
            except PostgresInvestigationPortError:
                return "stale"

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(pool.map(competing_write, ("RACE-A", "RACE-B")))
        self.assertEqual(sum(x == 3 for x in results), 1)
        self.assertEqual(results.count("stale"), 1)
        concurrent_final = port.get("INV-BP16-PORT")
        self.assertEqual(len(concurrent_final.items), 3)
        self.assertEqual(len(port.history("INV-BP16-PORT")), 3)



    def test_npc_task_reassignment_persists_one_current_owner_and_full_history(self):
        """C09: the durable record has one current owner and preserves every transfer."""
        from runtime.bp16_investigation import update_task

        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        case_port = PostgresCasePort(connect)
        case_port.register_case(
            case_id="SW-CASE-BP16-NPC-REASSIGN",
            title="BP16 NPC task reassignment",
            creation_basis="Disposable C09 ownership acceptance",
            actor_ref="player",
            tick=71000,
            source_ref="acceptance:bp16:npc-reassignment",
            idempotency_key="bp16:npc-reassignment:case:create",
            owner_ref="npc-director:case-owner",
        )
        investigation = create_investigation(
            investigation_id="INV-BP16-NPC-REASSIGN",
            case_id="SW-CASE-BP16-NPC-REASSIGN",
            title="NPC task ownership acceptance",
            actor_ref="player",
            tick=71001,
        )
        investigation = add_task(
            investigation,
            task_id="TASK-BP16-NPC-REASSIGN",
            description="Review the supplied record",
            actor_ref="player",
            tick=71002,
            reason="Create controlled NPC work",
        )
        investigation = update_task(
            investigation,
            task_id="TASK-BP16-NPC-REASSIGN",
            new_status="ASSIGNED",
            owner_ref="npc-director:officer-alpha",
            actor_ref="npc-director:supervisor",
            tick=71003,
            reason="Initial accountable NPC owner",
            event_id="BP16-NPC-REASSIGN-ALPHA",
        )
        investigation = update_task(
            investigation,
            task_id="TASK-BP16-NPC-REASSIGN",
            new_status="ASSIGNED",
            owner_ref="npc-director:officer-bravo",
            actor_ref="npc-director:supervisor",
            tick=71004,
            reason="Reassign to the available qualified officer",
            event_id="BP16-NPC-REASSIGN-BRAVO",
        )

        port = PostgresInvestigationPort(connect)
        saved = port.save(
            investigation,
            expected_version=0,
            actor_ref="npc-director:supervisor",
            authority_ref="AUTH:BP30:BP16-NPC-REASSIGN",
            tick=71004,
            reason="Persist C09 NPC reassignment acceptance",
            idempotency_key="bp16:npc-reassignment:save",
        )
        self.assertEqual(saved["record_version"], 1)
        persisted, version = port.get_versioned("INV-BP16-NPC-REASSIGN")
        self.assertEqual(version, 1)
        task = next(
            item for item in persisted.tasks
            if item.task_id == "TASK-BP16-NPC-REASSIGN"
        )
        self.assertEqual(task.owner_ref, "npc-director:officer-bravo")
        self.assertEqual(
            task.assignment_history,
            (
                ("npc-director:officer-alpha", "npc-director:supervisor", 71003,
                 "Initial accountable NPC owner"),
                ("npc-director:officer-bravo", "npc-director:supervisor", 71004,
                 "Reassign to the available qualified officer"),
            ),
        )
        self.assertEqual(
            sum(1 for item in persisted.tasks
                if item.task_id == "TASK-BP16-NPC-REASSIGN"),
            1,
        )
        replay = port.save(
            investigation,
            expected_version=0,
            actor_ref="npc-director:supervisor",
            authority_ref="AUTH:BP30:BP16-NPC-REASSIGN",
            tick=71004,
            reason="Persist C09 NPC reassignment acceptance",
            idempotency_key="bp16:npc-reassignment:save",
        )
        self.assertTrue(replay["replayed"])
        self.assertEqual(replay["record_version"], 1)
        replayed, replayed_version = port.get_versioned(
            "INV-BP16-NPC-REASSIGN"
        )
        self.assertEqual(replayed_version, 1)
        replayed_task = next(
            item for item in replayed.tasks
            if item.task_id == "TASK-BP16-NPC-REASSIGN"
        )
        self.assertEqual(replayed_task.owner_ref, "npc-director:officer-bravo")
        self.assertEqual(replayed_task.assignment_history, task.assignment_history)



if __name__ == "__main__":
    unittest.main()
