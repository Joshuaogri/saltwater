"""Disposable PostgreSQL round-trip for BP16 corrections and atomic chronology."""
import os
import unittest

import psycopg

from runtime.bp16_investigation import (
    InvestigationError, create_investigation, link_source, add_lead, add_task, create_handover,
    acknowledge_handover, record_source_supersession, record_action,
    record_decision, create_investigation_report, link_source_representation,
    record_time_conflict, record_source_withdrawal, add_work_item,
)
from runtime.postgres_case_port import PostgresCasePort
from runtime.postgres_investigation_port import (
    PostgresInvestigationPort, PostgresInvestigationPortError,
    PostgresBP16LocationReferenceValidator,
)


@unittest.skipUnless(os.environ.get("DATABASE_URL"), "disposable PostgreSQL is required")
class BP16DurableCorrectionTests(unittest.TestCase):
    def test_scene_locations_resolve_through_bp02_and_preserve_offmap_context(self):
        def connect():
            conn = psycopg.connect(os.environ["DATABASE_URL"])
            conn.execute("SET ROLE sw_game_command")
            return conn

        case_id = "SW-CASE-BP16-SCENE-LOCATION"
        PostgresCasePort(connect).register_case(
            case_id=case_id,
            title="BP16 BP02 scene location acceptance",
            creation_basis="Disposable BP02 scene resolver acceptance",
            actor_ref="player",
            tick=83000,
            source_ref="acceptance:bp16:scene-location:case",
            idempotency_key="bp16:scene-location:case:create",
            owner_ref="npc-director:case-owner-alpha",
        )
        investigation_id = "INV-BP16-SCENE-LOCATION"
        investigation = create_investigation(
            investigation_id=investigation_id, case_id=case_id,
            title="Separate scene locations", actor_ref="player", tick=83001,
        )
        investigation = link_source(investigation,
            source_ref="BP23:SCENE-REPORT:ALPHA", source_version="v1",
            actor_ref="player", tick=83002, reason="Link first scene source",
            event_id="INV-BP16-SCENE-LOCATION:SOURCE-ALPHA")
        investigation = link_source(investigation,
            source_ref="BP23:SCENE-REPORT:BRAVO", source_version="v1",
            actor_ref="player", tick=83003, reason="Link second scene source",
            event_id="INV-BP16-SCENE-LOCATION:SOURCE-BRAVO")
        investigation = link_source(investigation,
            source_ref="BP23:OFFMAP:SOURCE", source_version="v1",
            actor_ref="player", tick=83004, reason="Link off-map source",
            event_id="INV-BP16-SCENE-LOCATION:SOURCE-OFFMAP")
        investigation = add_work_item(
            investigation, record_id="SCENE-BP02-DISTRICT", kind="SCENE",
            actor_ref="player", tick=83005, reason="Record district scene",
            attributes={"scene_owner_ref":"team:alpha",
                        "location_ref":"bp02:bp02_district:SW-D01",
                        "time_basis":"SOURCE_REPORTED"},
            source_refs=("BP23:SCENE-REPORT:ALPHA",),
        )
        investigation = add_work_item(
            investigation, record_id="SCENE-BP02-ROAD", kind="SCENE",
            actor_ref="player", tick=83006, reason="Record road scene",
            attributes={"scene_owner_ref":"team:bravo",
                        "location_ref":"bp02:bp02_road:SWR-B1",
                        "time_basis":"SIMULATION_TICK"},
            source_refs=("BP23:SCENE-REPORT:BRAVO",),
        )
        investigation = add_work_item(
            investigation, record_id="SCENE-OFFMAP", kind="SCENE",
            actor_ref="player", tick=83007, reason="Record off-map scene context",
            attributes={"scene_owner_ref":"team:charlie",
                        "location_ref":"offmap:external:Port of departure",
                        "time_basis":"UNKNOWN"},
            source_refs=("BP23:OFFMAP:SOURCE",),
        )
        port = PostgresInvestigationPort(connect, PostgresBP16LocationReferenceValidator())
        port.save(investigation, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=83008,
                  reason="Persist separate canonical and off-map scenes",
                  idempotency_key="bp16:scene-location:save")
        restored, version = port.get_versioned(investigation_id)
        self.assertEqual(version, 1)
        self.assertEqual(restored.source_refs, (
            "BP23:SCENE-REPORT:ALPHA", "BP23:SCENE-REPORT:BRAVO", "BP23:OFFMAP:SOURCE"
        ))
        scenes = {item.record_id: dict(item.attributes) for item in restored.items
                  if item.kind == "SCENE"}
        self.assertEqual(len(scenes), 3)
        self.assertEqual(scenes["SCENE-BP02-DISTRICT"]["scene_owner_ref"], "team:alpha")
        self.assertEqual(scenes["SCENE-BP02-ROAD"]["scene_owner_ref"], "team:bravo")
        self.assertEqual(scenes["SCENE-OFFMAP"]["scene_owner_ref"], "team:charlie")
        self.assertEqual(scenes["SCENE-OFFMAP"]["location_ref"],
                         "offmap:external:Port of departure")
        self.assertEqual(scenes["SCENE-BP02-DISTRICT"]["time_basis"], "SOURCE_REPORTED")
        self.assertEqual(scenes["SCENE-BP02-ROAD"]["time_basis"], "SIMULATION_TICK")
        self.assertEqual(scenes["SCENE-OFFMAP"]["time_basis"], "UNKNOWN")
        scene_events = {event.subject_ref: event for event in restored.events
                        if event.subject_ref in scenes}
        self.assertEqual(scene_events["SCENE-BP02-DISTRICT"].source_refs,
                         ("BP23:SCENE-REPORT:ALPHA",))
        self.assertEqual(scene_events["SCENE-BP02-ROAD"].source_refs,
                         ("BP23:SCENE-REPORT:BRAVO",))
        self.assertEqual(scene_events["SCENE-OFFMAP"].source_refs,
                         ("BP23:OFFMAP:SOURCE",))
        self.assertEqual(scene_events["SCENE-BP02-DISTRICT"].tick, 83005)
        self.assertEqual(scene_events["SCENE-BP02-ROAD"].tick, 83006)
        self.assertEqual(scene_events["SCENE-OFFMAP"].tick, 83007)

        invalid_id = "INV-BP16-UNKNOWN-SCENE"
        invalid = create_investigation(investigation_id=invalid_id, case_id=case_id,
            title="Reject unknown BP02 scene", actor_ref="player", tick=83006)
        invalid = add_work_item(invalid, record_id="SCENE-UNKNOWN", kind="SCENE",
            actor_ref="player", tick=83007, reason="Attempt unknown BP02 location",
            attributes={"scene_owner_ref":"team:alpha",
                        "location_ref":"bp02:bp02_district:UNKNOWN"})
        with self.assertRaises(ValueError):
            port.save(invalid, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=83008,
                reason="Unknown BP02 scene must be rejected",
                idempotency_key="bp16:scene-location:unknown")
        self.assertIsNone(port.get_versioned(invalid_id))

        # A second case cites the same source without sharing ownership or chronology.
        second_case_id = "SW-CASE-BP16-SHARED-SOURCE"
        PostgresCasePort(connect).register_case(
            case_id=second_case_id, title="BP16 shared-source case",
            creation_basis="Disposable multi-case shared-source acceptance",
            actor_ref="player", tick=83009,
            source_ref="acceptance:bp16:shared-source:case",
            idempotency_key="bp16:shared-source:case:create",
            owner_ref="npc-director:case-owner-bravo",
        )
        second_investigation_id = "INV-BP16-SHARED-SOURCE"
        second = create_investigation(
            investigation_id=second_investigation_id, case_id=second_case_id,
            title="Second case using shared source", actor_ref="player", tick=83010,
        )
        second = link_source(second, source_ref="BP23:SCENE-REPORT:ALPHA",
            source_version="v1", actor_ref="player", tick=83011,
            reason="Independently link shared source to second case",
            event_id="INV-BP16-SHARED-SOURCE:SOURCE-ALPHA")
        second = add_work_item(second, record_id="SCENE-SHARED-SOURCE",
            kind="SCENE", actor_ref="player", tick=83012,
            reason="Record second case scene",
            attributes={"scene_owner_ref":"team:delta",
                        "location_ref":"bp02:bp02_neighbourhood:SW-D01-N1",
                        "time_basis":"SOURCE_REPORTED"},
            source_refs=("BP23:SCENE-REPORT:ALPHA",))
        port.save(second, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=83013,
            reason="Persist second case with shared source",
            idempotency_key="bp16:shared-source:save")
        second_restored, second_version = port.get_versioned(second_investigation_id)
        self.assertEqual(second_version, 1)
        self.assertEqual(second_restored.case_id, second_case_id)
        self.assertEqual(second_restored.source_refs, ("BP23:SCENE-REPORT:ALPHA",))
        second_scenes = [item for item in second_restored.items if item.kind == "SCENE"]
        self.assertEqual(len(second_scenes), 1)
        second_scene = dict(second_scenes[0].attributes)
        self.assertEqual(second_scene["scene_owner_ref"], "team:delta")
        self.assertEqual(second_scene["location_ref"], "bp02:bp02_neighbourhood:SW-D01-N1")
        self.assertEqual(second_scene["time_basis"], "SOURCE_REPORTED")
        second_scene_event = next(event for event in second_restored.events
                                  if event.subject_ref == "SCENE-SHARED-SOURCE")
        self.assertEqual(second_scene_event.source_refs, ("BP23:SCENE-REPORT:ALPHA",))
        with psycopg.connect(os.environ["DATABASE_URL"]) as inspect_conn:
            with inspect_conn.cursor() as cur:
                cur.execute(
                    "SELECT investigation_id,case_id FROM sw_police.case_event "
                    "WHERE investigation_id IN (%s,%s) GROUP BY investigation_id,case_id",
                    (investigation_id, second_investigation_id))
                ownership_rows = {(row[0], row[1]) for row in cur.fetchall()}
                cur.execute(
                    "SELECT case_id,owner_ref FROM sw_police.case_record "
                    "WHERE case_id IN (%s,%s) ORDER BY case_id",
                    (case_id, second_case_id))
                owner_rows = dict(cur.fetchall())
        self.assertEqual(ownership_rows, {
            (investigation_id, case_id), (second_investigation_id, second_case_id)
        })
        self.assertEqual(owner_rows[case_id], "npc-director:case-owner-alpha")
        self.assertEqual(owner_rows[second_case_id], "npc-director:case-owner-bravo")

    def test_source_withdrawal_preserves_auditable_reference_and_policy_event(self):
        connect = lambda: psycopg.connect(os.environ["DATABASE_URL"])
        PostgresCasePort(connect).register_case(
            case_id="SW-CASE-BP16-SOURCE-WITHDRAWAL",
            title="BP16 source withdrawal audit",
            creation_basis="Preserve source withdrawal history without copying source content",
            actor_ref="player", tick=82500,
            source_ref="acceptance:bp16:source-withdrawal",
            idempotency_key="bp16:source-withdrawal:case:create",
            owner_ref="npc-director:case-owner",
        )
        investigation = create_investigation(
            investigation_id="INV-BP16-SOURCE-WITHDRAWAL",
            case_id="SW-CASE-BP16-SOURCE-WITHDRAWAL",
            title="Restricted source audit",
            actor_ref="player", tick=82501,
        )
        investigation = link_source(
            investigation, source_ref="BP19:RESTRICTED-RECORD",
            source_version="INTERVIEW:V4", actor_ref="player", tick=82502,
            reason="Link owner-held source", event_id="BP16-WITHDRAWAL-SOURCE-LINK",
        )
        investigation = record_source_withdrawal(
            investigation, source_ref="BP19:RESTRICTED-RECORD",
            source_version="INTERVIEW:V4", disposition="RESTRICTED",
            policy_ref="BP19:POLICY:RESTRICT-17",
            source_owner_ref="BP19:SOURCE-OWNER",
            authority_ref="AUTH:BP30:SOURCE-WITHDRAWAL",
            actor_ref="npc-director:bp19-source-owner", tick=82503, reason="Owner restricted further disclosure",
            event_id="BP16-SOURCE-WITHDRAWAL",
        )
        port = PostgresInvestigationPort(connect)
        port.save(
            investigation, expected_version=0, actor_ref="BP19:SOURCE-OWNER", authority_ref="BP30:test-authority",
            tick=82503, reason="Persist source withdrawal audit",
            idempotency_key="bp16:source-withdrawal:save",
        )
        restored, version = port.get_versioned("INV-BP16-SOURCE-WITHDRAWAL")
        self.assertEqual(version, 1)
        self.assertIn("BP19:RESTRICTED-RECORD", restored.source_refs)
        source = next(item for item in restored.items
                      if item.record_id == "SRC:BP19:RESTRICTED-RECORD")
        self.assertEqual(dict(source.attributes)["source_version"], "INTERVIEW:V4")
        notice = next(item for item in restored.items
                      if item.record_id == "SOURCE-WITHDRAWAL:BP16-SOURCE-WITHDRAWAL")
        attributes = dict(notice.attributes)
        self.assertEqual(attributes["disposition"], "RESTRICTED")
        self.assertEqual(attributes["policy_ref"], "BP19:POLICY:RESTRICT-17")
        self.assertEqual(attributes["source_owner_ref"], "BP19:SOURCE-OWNER")
        self.assertEqual(attributes["authority_ref"], "AUTH:BP30:SOURCE-WITHDRAWAL")
        self.assertTrue(attributes["notification_required"])
        self.assertFalse(attributes["content_copied"])
        event = next(item for item in restored.events
                     if item.event_id == "BP16-SOURCE-WITHDRAWAL")
        self.assertEqual(event.actor_ref, "npc-director:bp19-source-owner")
        self.assertEqual(event.tick, 82503)
        self.assertEqual(event.reason, "Owner restricted further disclosure")
        self.assertEqual(event.source_refs, ("BP19:RESTRICTED-RECORD",))


    def test_conflicting_time_observations_roundtrip_without_selecting_a_winner(self):
        cases = PostgresCasePort(lambda: psycopg.connect(os.environ["DATABASE_URL"]))
        cases.register_case(
            case_id="SW-CASE-BP16-TIME-CONFLICT",
            title="BP16 conflicting time acceptance",
            creation_basis="Preserve contradictory source time observations",
            actor_ref="player", tick=82000,
            source_ref="acceptance:bp16:time-conflict:case",
            idempotency_key="bp16:time-conflict:case:create",
            owner_ref="npc-director:case-owner",
        )
        investigation = create_investigation(
            investigation_id="INV-BP16-TIME-CONFLICT",
            case_id="SW-CASE-BP16-TIME-CONFLICT",
            title="Conflicting source times",
            actor_ref="player", tick=82001,
        )
        investigation = link_source(
            investigation, source_ref="BP19:TIME-A", source_version="INTERVIEW-A:V1",
            actor_ref="player", tick=82002, reason="Link first time account",
            event_id="INV-BP16-TIME-CONFLICT:SOURCE-A",
        )
        investigation = link_source(
            investigation, source_ref="BP19:TIME-B", source_version="INTERVIEW-B:V1",
            actor_ref="player", tick=82003, reason="Link second time account",
            event_id="INV-BP16-TIME-CONFLICT:SOURCE-B",
        )
        investigation = record_time_conflict(
            investigation, conflict_id="TIME-CONFLICT-1",
            observations=(
                {"observation_id":"OBS-A","source_ref":"BP19:TIME-A",
                 "reported_time":"08:10","time_basis":"interviewee estimate",
                 "uncertainty":"approximately ten minutes"},
                {"observation_id":"OBS-B","source_ref":"BP19:TIME-B",
                 "reported_time":"08:35","time_basis":"device timestamp",
                 "uncertainty":"device clock offset not verified"},
            ), actor_ref="player", tick=82004,
            reason="Preserve contradictory time evidence",
            event_id="INV-BP16-TIME-CONFLICT:RECORDED",
        )
        port = PostgresInvestigationPort(
            lambda: psycopg.connect(os.environ["DATABASE_URL"])
        )
        saved = port.save(
            investigation, expected_version=0, actor_ref="player", authority_ref="BP30:test-authority", tick=82005,
            reason="Persist conflicting source times",
            idempotency_key="bp16:time-conflict:save",
        )
        self.assertEqual(saved["record_version"], 1)
        restored, version = port.get_versioned("INV-BP16-TIME-CONFLICT")
        self.assertEqual(version, 1)
        conflict = next(item for item in restored.items
                        if item.record_id == "TIME-CONFLICT-1")
        attributes = dict(conflict.attributes)
        observations = tuple(dict(item) for item in attributes["observations"])
        self.assertEqual(attributes["resolution_state"], "UNRESOLVED")
        self.assertFalse(attributes["winner_selected"])
        self.assertEqual(
            [(item["source_ref"], item["reported_time"], item["time_basis"],
              item["uncertainty"]) for item in observations],
            [
                ("BP19:TIME-A","08:10","interviewee estimate","approximately ten minutes"),
                ("BP19:TIME-B","08:35","device timestamp","device clock offset not verified"),
            ],
        )
        event = next(item for item in restored.events
                     if item.event_id == "INV-BP16-TIME-CONFLICT:RECORDED")
        self.assertEqual(set(event.source_refs), {"BP19:TIME-A","BP19:TIME-B"})




    def test_source_action_decision_and_summary_provenance_roundtrip(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        case_id = "SW-CASE-BP16-PROVENANCE-CHAIN"
        PostgresCasePort(connect).register_case(
            case_id=case_id, title="BP16 provenance chain",
            creation_basis="Disposable source-to-decision-to-summary audit acceptance",
            actor_ref="player", tick=85000,
            source_ref="acceptance:bp16:provenance:case",
            idempotency_key="bp16:provenance:case:create",
            owner_ref="npc-director:provenance-owner",
        )
        investigation_id = "INV-BP16-PROVENANCE-CHAIN"
        investigation = create_investigation(
            investigation_id=investigation_id, case_id=case_id,
            title="Source to decision provenance", actor_ref="player", tick=85001,
        )
        versions = {
            "BP19:INTERVIEW:PROVENANCE": "BP19:OWNER-V3",
            "BP19:SUMMARY:PROVENANCE": "BP19:SUMMARY-V2",
        }
        investigation = link_source(
            investigation, source_ref="BP19:INTERVIEW:PROVENANCE",
            source_version=versions["BP19:INTERVIEW:PROVENANCE"],
            actor_ref="player", tick=85002, reason="Link original interview source",
            event_id="INV-BP16:PROVENANCE:SOURCE-ORIGINAL",
        )
        investigation = link_source(
            investigation, source_ref="BP19:SUMMARY:PROVENANCE",
            source_version=versions["BP19:SUMMARY:PROVENANCE"],
            actor_ref="player", tick=85003, reason="Link derived interview summary",
            event_id="INV-BP16:PROVENANCE:SOURCE-SUMMARY",
        )
        investigation = link_source_representation(
            investigation, representation_id="PROVENANCE-ORIGINAL",
            source_ref="BP19:INTERVIEW:PROVENANCE",
            source_version=versions["BP19:INTERVIEW:PROVENANCE"],
            representation_kind="ORIGINAL", derived_from_ref=None,
            actor_ref="player", tick=85004, reason="Label owner-held original",
            event_id="INV-BP16:PROVENANCE:REP-ORIGINAL",
        )
        investigation = link_source_representation(
            investigation, representation_id="PROVENANCE-SUMMARY",
            source_ref="BP19:SUMMARY:PROVENANCE",
            source_version=versions["BP19:SUMMARY:PROVENANCE"],
            representation_kind="SUMMARY",
            derived_from_ref="BP19:INTERVIEW:PROVENANCE",
            actor_ref="player", tick=85005, reason="Label derived owner summary",
            event_id="INV-BP16:PROVENANCE:REP-SUMMARY",
        )
        with self.assertRaises(InvestigationError):
            record_action(
                investigation, action="Reject unknown causal parent",
                actor_ref="player", tick=85006,
                reason="Causation must be in this investigation",
                event_id="INV-BP16:PROVENANCE:BAD-CAUSE",
                causation_event_id="INV-BP16:PROVENANCE:DOES-NOT-EXIST",
            )
        with self.assertRaises(InvestigationError):
            record_action(
                investigation, action="Reject malformed correlation",
                actor_ref="player", tick=85006,
                reason="Correlation must be a UUID",
                event_id="INV-BP16:PROVENANCE:BAD-CORRELATION",
                correlation_id="not-a-uuid",
            )
        investigation = record_action(
            investigation, action="Review original interview source",
            actor_ref="player", tick=85006,
            reason="Investigator reviewed a source version",
            event_id="INV-BP16:PROVENANCE:ACTION",
            source_refs=("BP19:INTERVIEW:PROVENANCE",),
            causation_event_id="INV-BP16:PROVENANCE:SOURCE-ORIGINAL",
            correlation_id="123e4567-e89b-12d3-a456-426614174000",
        )
        investigation = record_decision(
            investigation, decision_id="DECISION-BP16-PROVENANCE",
            question="Is the account sufficiently corroborated?",
            rationale="The original and derived account agree on the relevant point.",
            decision="Retain as an investigative lead; do not treat as established fact.",
            actor_ref="player", tick=85007,
            reason="Record a sourced investigative decision",
            source_refs=tuple(versions), source_versions=versions,
            source_version_reader=lambda source_ref: versions.get(source_ref),
            alternatives_considered=("Close the lead", "Seek independent corroboration"),
            uncertainty="The underlying account remains unverified.",
            authority_ref="PLAYER-DIRECTION:PROVENANCE",
        )
        investigation = create_investigation_report(
            investigation, report_id="REPORT-BP16-PROVENANCE",
            as_of_tick=85007, author_ref="player",
            scope="Internal investigative assessment",
            summary="The linked accounts are consistent on one point; the underlying account remains unverified.",
            source_versions=versions,
            limitations=("The original interview has not been independently corroborated.",),
            classification="INTERNAL", actor_ref="player", tick=85008,
            reason="Create a source-versioned derived assessment",
        )
        port = PostgresInvestigationPort(connect)
        port.save(
            investigation, expected_version=0, actor_ref="player",
            authority_ref="BP30:PROVENANCE:DECISION-AND-REPORT", tick=85008,
            reason="Persist the full source-to-decision-to-summary chain",
            idempotency_key="bp16:provenance:chain:save",
        )
        restored, version = port.get_versioned(investigation_id)
        self.assertEqual(version, 1)
        self.assertEqual(set(restored.source_refs), set(versions))
        items = {item.record_id: item for item in restored.items}
        original = dict(items["PROVENANCE-ORIGINAL"].attributes)
        summary = dict(items["PROVENANCE-SUMMARY"].attributes)
        decision = dict(items["DECISION-BP16-PROVENANCE"].attributes)
        report = dict(items["REPORT-BP16-PROVENANCE"].attributes)
        self.assertEqual(original["representation_kind"], "ORIGINAL")
        self.assertIsNone(original["derived_from_ref"])
        self.assertEqual(summary["representation_kind"], "SUMMARY")
        self.assertEqual(summary["derived_from_ref"], "BP19:INTERVIEW:PROVENANCE")
        self.assertEqual(dict(decision["source_versions"]), versions)
        self.assertEqual(decision["authority_ref"], "PLAYER-DIRECTION:PROVENANCE")
        self.assertEqual(report["record_type"], "INTERNAL_ASSESSMENT_DRAFT")
        self.assertEqual(dict(report["source_versions"]), versions)
        self.assertFalse(report["adjudicated_fact"])
        self.assertEqual(report["disclosure_owner"], "BP27")
        self.assertIn("not been independently corroborated", report["limitations"][0])

        action_event = next(event for event in restored.events
                            if event.event_id == "INV-BP16:PROVENANCE:ACTION")
        decision_event = next(event for event in restored.events
                              if event.subject_ref == "DECISION-BP16-PROVENANCE")
        report_event = next(event for event in restored.events
                            if event.subject_ref == "REPORT-BP16-PROVENANCE")
        self.assertEqual(action_event.source_refs, ("BP19:INTERVIEW:PROVENANCE",))
        self.assertEqual(action_event.causation_event_id, "INV-BP16:PROVENANCE:SOURCE-ORIGINAL")
        self.assertEqual(action_event.correlation_id, "123e4567-e89b-12d3-a456-426614174000")
        self.assertEqual(decision_event.source_refs, tuple(versions))
        self.assertEqual(report_event.source_refs, tuple(versions))
        for event in restored.events:
            self.assertTrue(event.actor_ref)
            self.assertGreaterEqual(event.tick, 0)
            self.assertTrue(event.reason)
            self.assertTrue(event.authority_ref)
            self.assertIsInstance(event.source_refs, tuple)

        replay = port.save(
            investigation, expected_version=0, actor_ref="player",
            authority_ref="BP30:PROVENANCE:DECISION-AND-REPORT", tick=85008,
            reason="Persist the full source-to-decision-to-summary chain",
            idempotency_key="bp16:provenance:chain:save",
        )
        self.assertTrue(replay["replayed"])
        history = port.history(investigation_id)
        self.assertEqual(len(history), 1)
        history_snapshot = history[0]["event_payload"]
        if isinstance(history_snapshot, str):
            import json
            history_snapshot = json.loads(history_snapshot)
        persisted_action = next(
            event for event in history_snapshot["events"]
            if event["event_id"] == "INV-BP16:PROVENANCE:ACTION"
        )
        self.assertEqual(persisted_action["causation_event_id"],
                         "INV-BP16:PROVENANCE:SOURCE-ORIGINAL")
        self.assertEqual(persisted_action["correlation_id"],
                         "123e4567-e89b-12d3-a456-426614174000")

        with connect() as conn:
            incomplete = conn.execute(
                """SELECT count(*) FROM sw_police.case_event
                   WHERE investigation_id=%s
                     AND (actor_ref IS NULL OR effective_tick IS NULL
                          OR reason IS NULL OR investigation_source_refs IS NULL)""",
                (investigation_id,),
            ).fetchone()[0]
            self.assertEqual(incomplete, 0)

    def test_handover_survives_fresh_read_restore_and_receiver_acknowledgement(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        case_id = "SW-CASE-BP16-HANDOVER-RESTORE"
        PostgresCasePort(connect).register_case(
            case_id=case_id, title="BP16 durable handover",
            creation_basis="Disposable handover restore acceptance",
            actor_ref="player", tick=84000,
            source_ref="acceptance:bp16:handover:case",
            idempotency_key="bp16:handover:case:create",
            owner_ref="npc-director:sender",
        )
        investigation_id = "INV-BP16-HANDOVER-RESTORE"
        investigation = create_investigation(
            investigation_id=investigation_id, case_id=case_id,
            title="Handover restore", actor_ref="player", tick=84001,
        )
        investigation = link_source(
            investigation, source_ref="BP19:INTERVIEW:HANDOVER",
            source_version="BP19:OWNER-V7", actor_ref="player",
            tick=84002, reason="Link exact interview owner version",
            event_id="INV-BP16-HANDOVER:SOURCE",
        )
        investigation = add_task(
            investigation, task_id="TASK-HANDOVER-OPEN",
            description="Review the outstanding interview contradiction",
            actor_ref="player", tick=84003,
            reason="Create open work for handover",
            required_capabilities=("interview-review",),
            knowledge_refs=("BP19:INTERVIEW:HANDOVER",),
        )
        investigation = add_lead(
            investigation, lead_id="LEAD-HANDOVER-OPEN",
            description="Unresolved contradiction in the interview account",
            basis="BP19 interview record requires follow-up",
            actor_ref="player", tick=84003,
            reason="Preserve unresolved lead for receiving investigator",
            source_refs=("BP19:INTERVIEW:HANDOVER",),
            source_versions={"BP19:INTERVIEW:HANDOVER":"BP19:OWNER-V7"},
        )
        investigation = create_handover(
            investigation, handover_id="HANDOVER-BP16-RESTORE",
            from_ref="npc-director:sender", to_ref="npc-director:receiver",
            open_task_refs=("TASK-HANDOVER-OPEN",),
            knowledge_refs=("BP19:INTERVIEW:HANDOVER",),
            restrictions=("RESTRICTED:WITNESS-IDENTITY",),
            unresolved_lead_refs=("LEAD-HANDOVER-OPEN",),
            actor_ref="npc-director:sender", tick=84004,
            reason="Transfer open investigation work with source and handling restrictions",
        )
        port = PostgresInvestigationPort(connect)
        saved = port.save(
            investigation, expected_version=0, actor_ref="npc-director:sender",
            authority_ref="BP30:HANDOVER:TRANSFER", tick=84004,
            reason="Persist complete investigation handover",
            idempotency_key="bp16:handover:initial-save",
        )
        self.assertEqual(saved["record_version"], 1)

        restored, version = port.get_versioned(investigation_id)
        self.assertEqual(version, 1)
        self.assertEqual(restored.tasks[0].task_id, "TASK-HANDOVER-OPEN")
        self.assertEqual(restored.tasks[0].status, "OPEN")
        lead = next(item for item in restored.items if item.record_id == "LEAD-HANDOVER-OPEN")
        self.assertEqual(lead.status, "UNASSESSED")
        handover = next(item for item in restored.items
                        if item.record_id == "HANDOVER-BP16-RESTORE")
        attributes = dict(handover.attributes)
        self.assertEqual(attributes["open_task_refs"], ("TASK-HANDOVER-OPEN",))
        self.assertEqual(attributes["unresolved_lead_refs"], ("LEAD-HANDOVER-OPEN",))
        self.assertEqual(attributes["restrictions"], ("RESTRICTED:WITNESS-IDENTITY",))
        self.assertEqual(dict(attributes["source_versions"]),
                         {"BP19:INTERVIEW:HANDOVER":"BP19:OWNER-V7"})
        handover_event = next(
            event for event in restored.events
            if event.subject_ref == "HANDOVER-BP16-RESTORE"
        )
        self.assertEqual(handover_event.source_refs, ("BP19:INTERVIEW:HANDOVER",))

        acknowledged = acknowledge_handover(
            restored, handover_id="HANDOVER-BP16-RESTORE",
            receiving_actor_ref="npc-director:receiver", tick=84005,
            reason="Receiving investigator accepts the handover",
            event_id="INV-BP16-HANDOVER:ACKNOWLEDGED",
        )
        saved_ack = port.save(
            acknowledged, expected_version=1, actor_ref="npc-director:receiver",
            authority_ref="BP30:HANDOVER:ACKNOWLEDGE", tick=84005,
            reason="Persist receiver acknowledgement",
            idempotency_key="bp16:handover:acknowledge",
        )
        self.assertEqual(saved_ack["record_version"], 2)
        restored_ack, version_ack = port.get_versioned(investigation_id)
        self.assertEqual(version_ack, 2)
        ack_item = next(item for item in restored_ack.items
                        if item.record_id == "HANDOVER-BP16-RESTORE")
        ack_attributes = dict(ack_item.attributes)
        self.assertEqual(ack_item.status, "ACKNOWLEDGED")
        self.assertEqual(ack_attributes["acknowledged_by"], "npc-director:receiver")
        self.assertEqual(ack_attributes["open_task_refs"], ("TASK-HANDOVER-OPEN",))
        self.assertEqual(ack_attributes["unresolved_lead_refs"], ("LEAD-HANDOVER-OPEN",))
        self.assertEqual(ack_attributes["restrictions"], ("RESTRICTED:WITNESS-IDENTITY",))
        self.assertEqual(dict(ack_attributes["source_versions"]),
                         {"BP19:INTERVIEW:HANDOVER":"BP19:OWNER-V7"})

        replay = port.save(
            acknowledged, expected_version=1, actor_ref="npc-director:receiver",
            authority_ref="BP30:HANDOVER:ACKNOWLEDGE", tick=84005,
            reason="Persist receiver acknowledgement",
            idempotency_key="bp16:handover:acknowledge",
        )
        self.assertTrue(replay["replayed"])
        self.assertEqual(port.get_versioned(investigation_id)[1], 2)

    def test_source_correction_roundtrip_replay_and_atomic_rollback(self):
        def connect():
            return psycopg.connect(os.environ["DATABASE_URL"])

        cases = PostgresCasePort(connect)
        cases.register_case(
            case_id="SW-CASE-BP16-CORRECTION",
            title="BP16 durable correction acceptance",
            creation_basis="Disposable source correction and atomicity acceptance",
            actor_ref="player",
            tick=82000,
            source_ref="acceptance:bp16:correction:case",
            idempotency_key="bp16:correction:case:create",
            owner_ref="npc-director:case-owner",
        )

        investigation_id = "INV-BP16-CORRECTION"
        investigation = create_investigation(
            investigation_id=investigation_id,
            case_id="SW-CASE-BP16-CORRECTION",
            title="Source correction round-trip",
            actor_ref="player",
            tick=82001,
        )
        investigation = link_source(
            investigation,
            source_ref="BP23:REPORT:ORIGINAL",
            source_version="v1",
            actor_ref="player",
            tick=82002,
            reason="Link original report version",
            event_id="INV-BP16-CORRECTION:SOURCE-ORIGINAL",
        )
        investigation = add_lead(
            investigation,
            lead_id="LEAD-BP16-CORRECTION",
            description="Unverified account requiring correction review",
            basis="Original BP23 report",
            actor_ref="player",
            tick=82003,
            reason="Record lead from original report",
            source_refs=("BP23:REPORT:ORIGINAL",),
            source_versions={"BP23:REPORT:ORIGINAL": "v1"},
        )
        investigation = record_source_supersession(
            investigation,
            old_source_ref="BP23:REPORT:ORIGINAL",
            new_source_ref="BP23:REPORT:REVISED",
            old_version="v1",
            new_version="v2",
            actor_ref="player",
            tick=82004,
            reason="BP23 issued a corrected report",
            event_id="INV-BP16-CORRECTION:SUPERSESSION",
        )

        port = PostgresInvestigationPort(connect)
        result = port.save(
            investigation,
            expected_version=0,
            actor_ref="player", authority_ref="BP30:test-authority",
            tick=82005,
            reason="Persist original and corrected source history",
            idempotency_key="bp16:correction:save",
        )
        self.assertEqual(result["record_version"], 1)
        self.assertFalse(result["replayed"])

        restored, version = port.get_versioned(investigation_id)
        self.assertEqual(version, 1)
        self.assertEqual(
            restored.source_refs,
            ("BP23:REPORT:ORIGINAL", "BP23:REPORT:REVISED"),
        )
        lead = next(item for item in restored.items if item.record_id == "LEAD-BP16-CORRECTION")
        attributes = dict(lead.attributes)
        self.assertEqual(
            attributes["source_corrections"],
            (("BP23:REPORT:ORIGINAL", "v1", "BP23:REPORT:REVISED",
              "v2", "INV-BP16-CORRECTION:SUPERSESSION"),),
        )
        correction = next(
            item for item in restored.items
            if item.record_id == "SOURCE-SUPERSESSION:INV-BP16-CORRECTION:SUPERSESSION"
        )
        correction_attributes = dict(correction.attributes)
        self.assertTrue(correction_attributes["prior_decisions_unchanged"])
        self.assertEqual(correction_attributes["old_source_version"], "v1")
        self.assertEqual(correction_attributes["new_source_version"], "v2")
        supersession_event = next(
            event for event in restored.events
            if event.event_id == "INV-BP16-CORRECTION:SUPERSESSION"
        )
        self.assertEqual(supersession_event.actor_ref, "player")
        self.assertEqual(supersession_event.tick, 82004)
        self.assertEqual(supersession_event.authority_ref, "BP30:test-authority")
        for persisted_event in restored.events:
            self.assertTrue(persisted_event.actor_ref)
            self.assertGreaterEqual(persisted_event.tick, 0)
            self.assertTrue(persisted_event.reason)
            self.assertTrue(persisted_event.authority_ref)
            self.assertIsInstance(persisted_event.source_refs, tuple)
        self.assertEqual(supersession_event.reason, "BP23 issued a corrected report")
        self.assertEqual(supersession_event.source_refs, (
            "BP23:REPORT:ORIGINAL", "BP23:REPORT:REVISED"
        ))

        replay = port.save(
            investigation,
            expected_version=0,
            actor_ref="player", authority_ref="BP30:test-authority",
            tick=82005,
            reason="Persist original and corrected source history",
            idempotency_key="bp16:correction:save",
        )
        self.assertTrue(replay["replayed"])
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT count(*) FROM sw_police.case_event WHERE investigation_id=%s",
                    (investigation_id,),
                )
                projected = cur.fetchone()[0]
                cur.execute(
                    "SELECT count(*) FROM sw_police.investigation_event WHERE investigation_id=%s",
                    (investigation_id,),
                )
                snapshots = cur.fetchone()[0]
                cur.execute(
                    """SELECT count(*) FROM sw_police.case_event
                       WHERE investigation_id=%s
                         AND (actor_ref IS NULL OR effective_tick IS NULL
                              OR reason IS NULL OR investigation_source_refs IS NULL)""",
                    (investigation_id,),
                )
                incomplete_chronology = cur.fetchone()[0]
        self.assertEqual(projected, len(restored.events))
        self.assertEqual(snapshots, 1)
        self.assertEqual(incomplete_chronology, 0)

        # BP16 snapshot write succeeds first, then BP15 rejects the overlong
        # chronology reason. The shared transaction must roll back both sides.
        invalid = record_action(
            restored,
            action="atomic rollback probe",
            actor_ref="player",
            tick=82006,
            reason="R" * 600,
            event_id="INV-BP16-CORRECTION:ROLLBACK-PROBE",
        )
        with self.assertRaises(PostgresInvestigationPortError):
            port.save(
                invalid,
                expected_version=1,
                actor_ref="player", authority_ref="BP30:test-authority",
                tick=82006,
                reason="This update must roll back with its chronology projection",
                idempotency_key="bp16:correction:rollback-probe",
            )
        after_failure, after_version = port.get_versioned(investigation_id)
        self.assertEqual(after_version, 1)
        self.assertEqual(after_failure, restored)
        with connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT count(*) FROM sw_police.case_event WHERE investigation_id=%s",
                    (investigation_id,),
                )
                self.assertEqual(cur.fetchone()[0], projected)
                cur.execute(
                    "SELECT count(*) FROM sw_police.investigation_event WHERE investigation_id=%s",
                    (investigation_id,),
                )
                self.assertEqual(cur.fetchone()[0], snapshots)


if __name__ == "__main__":
    unittest.main()
