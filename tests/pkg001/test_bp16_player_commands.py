import unittest
from runtime.kernel import Lifecycle
import shlex
from unittest.mock import Mock, patch

from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile
from runtime.bp16_player_service import (
    PostgresBP16PlayerService, player_investigation_access_policy,
)
from runtime.bp16_investigation import create_investigation, add_lead, add_task
from runtime.bp16_access import BP16AccessError
from runtime.bp42_game_access import GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit


class BP16PlayerCommandTests(unittest.TestCase):
    def test_player_investigation_commands_have_exact_grammar(self):
        cases = (
            'investigation list',
            'investigation create INV-1 CASE-1 "Main enquiry"',
            'investigation show INV-1',
            'investigation report INV-1 REPORT-1',
            'investigation lead INV-1 LEAD-1 "Unverified account" "Player observation"',
            'investigation task INV-1 TASK-1 "Review supplied record"',
        )
        for command in cases:
            with self.subTest(command=command):
                parsed = parse_player_command(command)
                self.assertTrue(parsed.ok, parsed.error)
                self.assertEqual(parsed.command.token, "investigation")

    def test_investigation_commands_reject_missing_or_unknown_actions(self):
        for command in ("investigation", "investigation unknown",
                        "investigation show", "investigation create I-1 C-1"):
            with self.subTest(command=command):
                self.assertFalse(parse_player_command(command).ok)

    def test_player_interface_routes_investigation_commands_to_service(self):
        service = Mock()
        service.list_investigations.return_value = "INV-1 | CASE-1 | OPEN | Main enquiry"
        interface = PlayerCommandInterface(Mock(), PlayerProfile("P-1", "Player"),
            investigation_service=service)
        result = interface.execute("investigation list")
        self.assertTrue(result.ok)
        self.assertIn("INV-1", result.message)
        service.list_investigations.assert_called_once_with()
        service.show_report.return_value = "Report REPORT-1 | INTERNAL | Derived assessment"
        report = interface.execute("investigation report INV-1 REPORT-1")
        self.assertTrue(report.ok)
        self.assertIn("REPORT-1", report.message)
        service.show_report.assert_called_once_with("INV-1", "REPORT-1")

    def test_show_report_uses_bp42_report_output_and_keeps_sources_versioned(self):
        from runtime.bp16_investigation import (
            create_investigation_report, link_source, link_source_representation,
        )
        inv = create_investigation(
            investigation_id="INV-REPORT", case_id="CASE-REPORT",
            title="Report output test", actor_ref="player", tick=1)
        inv = link_source(inv, source_ref="BP19:STATEMENT-REPORT",
            source_version="BP19:INTERVIEW-1:owner-v3", actor_ref="player",
            tick=1, reason="Link original owner source", event_id="REPORT-SOURCE-1")
        inv = link_source(inv, source_ref="BP19:SUMMARY-REPORT",
            source_version="BP19:SUMMARY-1:owner-v1", actor_ref="player",
            tick=1, reason="Link derived summary owner source", event_id="REPORT-SOURCE-2")
        inv = link_source_representation(inv, representation_id="REPORT-ORIGINAL",
            source_ref="BP19:STATEMENT-REPORT", source_version="BP19:INTERVIEW-1:owner-v3",
            representation_kind="ORIGINAL", derived_from_ref=None,
            actor_ref="player", tick=1, reason="Label original source",
            event_id="REPORT-REPRESENTATION-ORIGINAL")
        inv = link_source_representation(inv, representation_id="REPORT-SUMMARY",
            source_ref="BP19:SUMMARY-REPORT", source_version="BP19:SUMMARY-1:owner-v1",
            representation_kind="SUMMARY", derived_from_ref="BP19:STATEMENT-REPORT",
            actor_ref="player", tick=1, reason="Label derived summary",
            event_id="REPORT-REPRESENTATION-SUMMARY")
        inv = create_investigation_report(
            inv, report_id="REPORT-1", as_of_tick=1, author_ref="player",
            scope="Internal assessment", summary="The available accounts conflict.",
            source_versions={
                "BP19:STATEMENT-REPORT":"BP19:INTERVIEW-1:owner-v3",
                "BP19:SUMMARY-REPORT":"BP19:SUMMARY-1:owner-v1",
            },
            limitations=("The account has not been independently verified.",),
            classification="INTERNAL", actor_ref="player", tick=2,
            reason="Create derived internal report")

        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id):
                return (inv, inv.version) if investigation_id == "INV-REPORT" else None

        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-REPORT", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "export",
                "investigation:INV-REPORT", "prepare_investigation_output", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP19:STATEMENT-REPORT", "investigation_output_source:report", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP19:SUMMARY-REPORT", "investigation_output_source:report", True),
        ), InMemoryGameAccessAudit(), "bp16-report-output")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy)
            rendered = service.show_report("INV-REPORT", "REPORT-1")
        self.assertIn("Report REPORT-1", rendered)
        self.assertIn("Author: player | As of tick: 1", rendered)
        self.assertIn("BP19:STATEMENT-REPORT @ BP19:INTERVIEW-1:owner-v3", rendered)
        self.assertIn("ORIGINAL: BP19:STATEMENT-REPORT", rendered)
        self.assertIn("SUMMARY: BP19:SUMMARY-REPORT", rendered)
        self.assertIn("derived from BP19:STATEMENT-REPORT", rendered)
        self.assertIn("owner-held source; not copied", rendered)
        self.assertIn("not been independently verified", rendered)
        self.assertIn("not a finding of truth or guilt", rendered)
        self.assertNotIn("raw_statement_content", rendered)

    def test_show_report_rejects_source_versions_without_explicit_representation_type(self):
        from runtime.bp16_investigation import link_source, create_investigation_report
        from runtime.bp16_player_service import BP16PlayerServiceError
        inv = create_investigation(
            investigation_id="INV-REPORT-UNTYPED", case_id="CASE-REPORT-UNTYPED",
            title="Untyped report source", actor_ref="player", tick=1)
        inv = link_source(inv, source_ref="BP19:UNTYPED",
            source_version="BP19:OWNER-V1", actor_ref="player", tick=1,
            reason="Link report source", event_id="REPORT-UNTYPED:SOURCE")
        inv = create_investigation_report(
            inv, report_id="REPORT-UNTYPED", as_of_tick=1, author_ref="player",
            scope="Internal assessment", summary="Unverified source summary",
            source_versions={"BP19:UNTYPED":"BP19:OWNER-V1"},
            limitations=("Original/summary classification has not been supplied.",),
            classification="INTERNAL", actor_ref="player", tick=2,
            reason="Create untyped report")
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-REPORT-UNTYPED", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "export",
                "investigation:INV-REPORT-UNTYPED", "prepare_investigation_output", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP19:UNTYPED", "investigation_output_source:report", True),
        ), InMemoryGameAccessAudit(), "bp16-report-requires-source-type")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy)
            with self.assertRaisesRegex(BP16PlayerServiceError, "explicitly labelled"):
                service.show_report("INV-REPORT-UNTYPED", "REPORT-UNTYPED")

    def test_show_preserves_conflicting_times_with_basis_and_uncertainty(self):
        from runtime.bp16_investigation import (
            link_source, record_time_conflict,
        )
        inv = create_investigation(
            investigation_id="INV-TIME-CONFLICT", case_id="CASE-TIME-CONFLICT",
            title="Conflicting chronology", actor_ref="player", tick=1)
        inv = link_source(inv, source_ref="BP19:TIME-STATEMENT-A",
            source_version="BP19:INTERVIEW-A:V1", actor_ref="player", tick=1,
            reason="Link first time account", event_id="TIME-SOURCE-A")
        inv = link_source(inv, source_ref="BP19:TIME-STATEMENT-B",
            source_version="BP19:INTERVIEW-B:V1", actor_ref="player", tick=1,
            reason="Link second time account", event_id="TIME-SOURCE-B")
        inv = record_time_conflict(inv, conflict_id="TIME-CONFLICT-1",
            observations=(
                {"observation_id":"OBS-A","source_ref":"BP19:TIME-STATEMENT-A",
                 "reported_time":"08:10","time_basis":"interviewee estimate",
                 "uncertainty":"approximately ten minutes"},
                {"observation_id":"OBS-B","source_ref":"BP19:TIME-STATEMENT-B",
                 "reported_time":"08:35","time_basis":"device timestamp",
                 "uncertainty":"device clock offset not yet verified"},
            ), actor_ref="player", tick=2,
            reason="Preserve contradictory reported times",
            event_id="TIME-CONFLICT-RECORDED")
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-TIME-CONFLICT", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP19:TIME-STATEMENT-A", "investigation_output_source:dialogue", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP19:TIME-STATEMENT-B", "investigation_output_source:dialogue", True),
        ), InMemoryGameAccessAudit(), "bp16-time-conflict-display")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy)
            rendered = service.show("INV-TIME-CONFLICT")
        self.assertIn("Conflicting time sources (not reconciled)", rendered)
        self.assertIn("08:10 | basis: interviewee estimate", rendered)
        self.assertIn("08:35 | basis: device timestamp", rendered)
        self.assertIn("uncertainty: approximately ten minutes", rendered)
        self.assertIn("uncertainty: device clock offset not yet verified", rendered)
        self.assertIn("UNRESOLVED; no winning time selected", rendered)

    def test_source_withdrawal_hides_affected_lead_details_but_preserves_audit_notice(self):
        from runtime.bp16_investigation import (
            link_source, add_lead, record_source_withdrawal,
        )
        inv = create_investigation(
            investigation_id="INV-SOURCE-WITHDRAWAL", case_id="CASE-SOURCE-WITHDRAWAL",
            title="Source withdrawal review", actor_ref="player", tick=1)
        inv = link_source(inv, source_ref="BP19:WITHDRAWN-STATEMENT",
            source_version="INTERVIEW:V4", actor_ref="player", tick=1,
            reason="Link owner-held interview", event_id="WITHDRAWAL-SOURCE-LINK")
        inv = add_lead(inv, lead_id="LEAD-WITHDRAWAL",
            description="Protected details from withdrawn statement",
            basis="Original owner-held interview account", actor_ref="player",
            tick=2, reason="Create source-backed lead",
            source_refs=("BP19:WITHDRAWN-STATEMENT",),
            source_versions={"BP19:WITHDRAWN-STATEMENT":"INTERVIEW:V4"})
        inv = record_source_withdrawal(inv,
            source_ref="BP19:WITHDRAWN-STATEMENT", source_version="INTERVIEW:V4",
            disposition="RESTRICTED", policy_ref="BP19:POLICY:RESTRICT-17",
            source_owner_ref="BP19:SOURCE-OWNER",
            authority_ref="AUTH:BP30:SOURCE-WITHDRAWAL",
            actor_ref="npc-director:bp19-source-owner", tick=3,
            reason="Source owner restricted further disclosure",
            event_id="WITHDRAWAL-EVENT")
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-SOURCE-WITHDRAWAL", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:BP16:INVESTIGATION:*", "investigation_output_source:dialogue", True),
        ), InMemoryGameAccessAudit(), "bp16-source-withdrawal-policy")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy)
            rendered = service.show("INV-SOURCE-WITHDRAWAL")
        self.assertIn("Source withdrawal/restriction notifications", rendered)
        self.assertIn("BP19:WITHDRAWN-STATEMENT vINTERVIEW:V4 is RESTRICTED", rendered)
        self.assertIn("BP19:POLICY:RESTRICT-17", rendered)
        self.assertIn("BP19:SOURCE-OWNER", rendered)
        self.assertIn("AUTH:BP30:SOURCE-WITHDRAWAL", rendered)
        self.assertIn("LEAD-WITHDRAWAL | LEAD | SOURCE_REVIEW_REQUIRED", rendered)
        self.assertNotIn("Protected details from withdrawn statement", rendered)
        self.assertNotIn("Original owner-held interview account", rendered)
        self.assertIn("BP19:WITHDRAWN-STATEMENT", rendered)

    def test_investigation_search_does_not_reveal_inaccessible_record_existence(self):
        get_calls = []
        class Cursor:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, *args): self.query = query
            def fetchall(self): return [("INV-ALLOWED",), ("INV-SECRET",)]
        class Connection:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor()
        class FakePort:
            def __init__(self, connect): pass
            def get(self, investigation_id):
                get_calls.append(investigation_id)
                return create_investigation(
                    investigation_id=investigation_id, case_id="CASE-1",
                    title="Visible enquiry", actor_ref="player", tick=1)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-ALLOWED", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:register", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:INV-ALLOWED", "investigation_output_source:search", True),
        ), InMemoryGameAccessAudit(), "bp16-search-non-disclosure")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(
                lambda: Connection(), Mock(), "P-1", access_policy=policy)
            rendered = service.list_investigations()
        self.assertIn("INV-ALLOWED", rendered)
        self.assertNotIn("INV-SECRET", rendered)
        self.assertEqual(get_calls, ["INV-ALLOWED"])

    def test_player_policy_allows_scoped_player_work_and_denies_npc_without_grant(self):
        from runtime.bp16_access import require_investigation_access, BP16AccessError
        from runtime.bp42_game_access import GameAccessError, GameActor, GameActorKind
        policy = player_investigation_access_policy()
        decision = require_investigation_access(policy, actor_ref="player",
            action="write", investigation_id="INV-1", purpose="create_investigation")
        self.assertTrue(decision.allowed)
        with self.assertRaises(BP16AccessError):
            require_investigation_access(policy, actor_ref="npc-director:one",
                action="write", investigation_id="INV-1", purpose="create_investigation")

    def test_register_search_uses_bp42_output_gateway(self):
        class Cursor:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, *args):
                self.query = query
                if "snapshot" in query.lower():
                    raise AssertionError("register search must not fetch snapshots before BP42 authorization")
            def fetchall(self): return [("INV-1",), ("INV-2",)]
        class Connection:
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor()
        class FakePort:
            def __init__(self, connect): pass
            def get(self, investigation_id):
                return create_investigation(investigation_id=investigation_id,
                    case_id=f"CASE-{investigation_id[-1]}", title=f"Enquiry {investigation_id[-1]}",
                    actor_ref="player", tick=1)
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: Connection(), Mock(), "P-1")
            result = service.list_investigations()
        self.assertIn("INV-1", result)
        self.assertIn("CASE-1", result)
        self.assertIn("CASE-2", result)
        self.assertEqual(len(result.splitlines()), 2)


    def test_register_search_does_not_reveal_inaccessible_record_existence(self):
        class Cursor:
            def __init__(self, rows): self.rows=rows
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def execute(self, query, *args): self.query=query
            def fetchall(self): return self.rows
        class Connection:
            def __init__(self, rows): self.rows=rows
            def __enter__(self): return self
            def __exit__(self, *args): return False
            def cursor(self): return Cursor(self.rows)
        denied = GameAccessPolicy((), InMemoryGameAccessAudit(), "bp16-register-deny-all")
        results=[]
        for rows in ([], [("SECRET-INV-99",)]):
            service = PostgresBP16PlayerService(
                lambda rows=rows: Connection(rows), Mock(), "P-1",
                access_policy=denied,
            )
            results.append(service.list_investigations())
        self.assertEqual(results[0], "No accessible investigations are recorded.")
        self.assertEqual(results[1], results[0])
        self.assertNotIn("SECRET-INV-99", results[1])

    def test_player_mutations_are_blocked_when_simulation_is_paused_or_player_absent(self):
        from runtime.bp16_player_service import BP16PlayerServiceError
        kernel = Mock()
        kernel.status.return_value.world_tick = 50
        kernel.status.return_value.lifecycle = Lifecycle.PAUSED
        kernel.status.return_value.player_present = True
        service = PostgresBP16PlayerService(lambda: None, kernel, "P-1")
        with self.assertRaisesRegex(BP16PlayerServiceError, "paused"):
            service._tick()
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = False
        with self.assertRaisesRegex(BP16PlayerServiceError, "absent"):
            service._tick()

    def test_service_persists_new_investigation_against_existing_case_reference(self):
        class FakePort:
            def __init__(self, connect):
                self.saved = None
            def save(self, investigation, **kwargs):
                self.saved = investigation
                self.kwargs = kwargs
                return {"record_version": 1, "replayed": False}
        kernel = Mock()
        kernel.status.return_value.world_tick = 41
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, kernel, "P-1")
            result = service.create("INV-1", "CASE-1", "Main enquiry")
        self.assertIn("INV-1", result)
        self.assertEqual(service._port.saved.case_id, "CASE-1")
        self.assertEqual(service._port.kwargs["expected_version"], 0)
        self.assertEqual(service._port.kwargs["tick"], 41)

    def test_show_renders_task_and_lead_detail_without_exposing_owner_source_payloads(self):
        inv = create_investigation(investigation_id="INV-SHOW",
            case_id="CASE-SHOW", title="Detailed enquiry", actor_ref="player", tick=1)
        inv = add_lead(inv, lead_id="LEAD-SHOW", description="Check the north gate",
            basis="Player supplied observation", actor_ref="player", tick=2,
            reason="Record lead", source_refs=("source:BP16:LEAD-SHOW",),
            source_versions={"source:BP16:LEAD-SHOW": "BP16-V1"})
        inv = add_task(inv, task_id="TASK-SHOW", description="Review the gate register",
            actor_ref="player", tick=3, reason="Create task", knowledge_refs=("source:BP16:TASK-SHOW",))
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
            def get(self, investigation_id): return inv
        kernel = Mock()
        kernel.status.return_value.world_tick = 4
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, kernel, "P-1")
            rendered = service.show("INV-SHOW")
        self.assertIn("Check the north gate", rendered)
        self.assertIn("Player supplied observation", rendered)
        self.assertIn("Review the gate register", rendered)
        self.assertIn("LEAD-SHOW | LEAD | UNASSESSED", rendered)
        self.assertIn("TASK-SHOW | OPEN", rendered)
        self.assertNotIn("source_versions", rendered)
        self.assertNotIn("hidden_truth", rendered)
        self.assertNotIn("recommended next", rendered.lower())
        self.assertNotIn("you should investigate", rendered.lower())
        self.assertNotIn("next lead to pursue", rendered.lower())


    def test_show_uses_canonical_simulation_tick_and_freezes_deadline_status_when_paused(self):
        inv = create_investigation(investigation_id="INV-DEADLINE-SHOW",
            case_id="CASE-DEADLINE-SHOW", title="Deadline status enquiry",
            actor_ref="player", tick=1)
        inv = add_task(inv, task_id="TASK-DEADLINE-SHOW",
            description="Review a time-sensitive source", actor_ref="player",
            tick=2, reason="Create optional deadline", due_tick=5,
            knowledge_refs=("source:BP16:TASK-DEADLINE-SHOW",))
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
            def get(self, investigation_id): return inv
        kernel = Mock()
        kernel.status.return_value.world_tick = 6
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, kernel, "P-1")
            overdue = service.show("INV-DEADLINE-SHOW")
            self.assertIn("deadline OVERDUE", overdue)
            kernel.status.return_value.world_tick = 500
            kernel.status.return_value.lifecycle = Lifecycle.PAUSED
            paused = service.show("INV-DEADLINE-SHOW")
        self.assertIn("deadline PAUSED", paused)
        self.assertNotIn("deadline OVERDUE", paused)



    def test_show_interview_displays_bp19_owned_turns_without_copying_them_into_bp16(self):
        from runtime.bp19_interviews import create_interview, change_state, add_turn, append_correction
        interview = create_interview(
            interview_id="INT-PLAYER-SHOW", case_id="CASE-PLAYER-SHOW",
            participants=("PERSON-1", "OFFICER-1"),
            purpose="Establish the reported sequence", actor="npc-director:interviewer",
            tick=1, event_id="INT-PLAYER-SHOW:CREATED",
        )
        interview = change_state(interview, state="ACTIVE",
            actor="npc-director:interviewer", tick=2,
            event_id="INT-PLAYER-SHOW:ACTIVE")
        interview = add_turn(interview, turn_id="TURN-1",
            speaker_ref="PERSON-1", kind="ANSWER",
            content="I arrived after the alarm sounded.",
            tick=3, source_ref="BP19:STATEMENT-1")
        workflow = Mock()
        workflow.read_interview_versioned.return_value = (interview, 1)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "investigation:INV-PLAYER-SHOW",
                      "view_investigation"),
            GameGrant(GameActorKind.PLAYER, "read", "source:INT-PLAYER-SHOW",
                      "investigation_output_source:dialogue"),
            GameGrant(GameActorKind.PLAYER, "read", "source:BP19:STATEMENT-1",
                      "investigation_output_source:dialogue"),
        ), InMemoryGameAccessAudit(), "bp42-bp16-interview-show")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", Mock()):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy,
                specialist_workflow=workflow)
            rendered = service.show_interview("INV-PLAYER-SHOW", "REQ-PLAYER-SHOW")
        workflow.read_interview_versioned.assert_called_once_with(
            "INV-PLAYER-SHOW", "REQ-PLAYER-SHOW", actor_ref="player")
        self.assertIn("Interview INT-PLAYER-SHOW", rendered)
        self.assertIn("Purpose: Establish the reported sequence", rendered)
        self.assertIn("Tick 3 | PERSON-1 | ANSWER: I arrived after the alarm sounded.", rendered)
        self.assertNotIn("source_ref", rendered)
        self.assertNotIn("hidden_truth", rendered)



    def test_show_interview_composes_bp42_owner_read_with_player_facing_bp19_output(self):
        from runtime.bp16_access import require_source_read
        from runtime.bp16_specialist_bridge import SpecialistDispatch, SpecialistRegistry
        from runtime.bp19_interviews import create_interview, change_state, add_turn, append_correction
        from runtime.bp42_game_access import (
            GameAccessPolicy, GameGrant, GameActorKind, InMemoryGameAccessAudit,
        )
        from runtime.postgres_bp16_specialist_workflow_service import (
            PostgresBP16SpecialistWorkflowService,
        )
        interview = create_interview(
            interview_id="INT-PLAYER-E2E", case_id="CASE-PLAYER-E2E",
            participants=("PERSON-E2E", "OFFICER-E2E"),
            purpose="Record an authorised interview", actor="npc-director:interviewer",
            tick=1, event_id="INT-PLAYER-E2E:CREATED",
        )
        interview = change_state(interview, state="ACTIVE",
            actor="npc-director:interviewer", tick=2,
            event_id="INT-PLAYER-E2E:ACTIVE")
        interview = add_turn(interview, turn_id="TURN-E2E",
            speaker_ref="PERSON-E2E", kind="ANSWER",
            content="I saw the delivery vehicle leave.", tick=3)
        interview = append_correction(interview, turn_id="TURN-E2E",
            speaker_ref="PERSON-E2E",
            content="I could not identify the vehicle's colour.", tick=4)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read",
                "investigation:INV-PLAYER-E2E", "view_investigation", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:INT-PLAYER-E2E", "specialist_owner_record_read", True),
            GameGrant(GameActorKind.PLAYER, "read",
                "source:INT-PLAYER-E2E", "investigation_output_source:dialogue", True),
        ), InMemoryGameAccessAudit(), "bp19-player-view")
        dispatch = SpecialistDispatch(
            request_id="REQ-PLAYER-E2E", owner_division="BP19",
            record_ref="INT-PLAYER-E2E", payload_digest="a" * 64,
            dispatched_by="player", dispatched_tick=1,
            source_record=interview,
        )
        registry = SpecialistRegistry((dispatch,))
        class InvestigationPort:
            def get_versioned(self, investigation_id): return None
            def save_in_transaction(self, *args, **kwargs): raise AssertionError("unexpected write")
        class OwnerPort:
            def __init__(self): self.reads = 0
            def load_registry(self, investigation_id, **kwargs):
                self.reads += 1
                require_source_read(kwargs["access_policy"],
                    actor_ref=kwargs["actor_ref"], source_ref="INT-PLAYER-E2E",
                    purpose=kwargs["purpose"])
                return registry, {"REQ-PLAYER-E2E": 1}
            def save_dispatch_in_transaction(self, *args, **kwargs):
                raise AssertionError("unexpected owner write")
        class Authority:
            def require_authority(self, **kwargs):
                raise AssertionError("read-only interview display must not request write authority")
        owner_port = OwnerPort()
        workflow = PostgresBP16SpecialistWorkflowService(
            lambda: None, InvestigationPort(), owner_port, policy, Authority())
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", Mock()):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy,
                specialist_workflow=workflow)
            rendered = service.show_interview("INV-PLAYER-E2E", "REQ-PLAYER-E2E")
        self.assertEqual(owner_port.reads, 1)
        self.assertIn("Interview INT-PLAYER-E2E", rendered)
        self.assertIn("BP19 owner record version: 1", rendered)
        self.assertIn("Tick 3 | PERSON-E2E | ANSWER: I saw the delivery vehicle leave.", rendered)
        self.assertIn("Tick 4 | PERSON-E2E | CLARIFICATION: I could not identify the vehicle's colour.", rendered)
        self.assertEqual(interview.turns[0].turn_id, "TURN-E2E")
        self.assertEqual(interview.turns[1].turn_id, "TURN-E2E:correction:1")
        self.assertNotIn("hidden_truth", rendered)


    def test_show_interview_denies_turn_when_source_read_is_missing(self):
        from runtime.bp19_interviews import create_interview, change_state, add_turn
        interview = create_interview(
            interview_id="INT-PLAYER-DENIED", case_id="CASE-PLAYER-DENIED",
            participants=("PERSON-DENIED",), purpose="Restricted interview",
            actor="npc-director:interviewer", tick=1,
            event_id="INT-PLAYER-DENIED:CREATED",
        )
        interview = change_state(
            interview, state="ACTIVE", actor="npc-director:interviewer",
            tick=2, event_id="INT-PLAYER-DENIED:ACTIVE",
        )
        interview = add_turn(
            interview, turn_id="TURN-DENIED", speaker_ref="PERSON-DENIED",
            kind="ANSWER", content="Protected statement.", tick=3,
            source_ref="BP19:RESTRICTED-STATEMENT",
        )
        workflow = Mock()
        workflow.read_interview_versioned.return_value = (interview, 1)
        policy = GameAccessPolicy((
            GameGrant(GameActorKind.PLAYER, "read", "investigation:INV-PLAYER-DENIED",
                      "view_investigation"),
            GameGrant(GameActorKind.PLAYER, "read", "source:INT-PLAYER-DENIED",
                      "investigation_output_source:dialogue"),
        ), InMemoryGameAccessAudit(), "bp42-bp16-interview-denied")
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", Mock()):
            service = PostgresBP16PlayerService(
                lambda: None, Mock(), "P-1", access_policy=policy,
                specialist_workflow=workflow,
            )
            with self.assertRaises(BP16AccessError):
                service.show_interview("INV-PLAYER-DENIED", "REQ-PLAYER-DENIED")

    def test_show_surfaces_source_correction_notice_and_preserves_original_lead_basis(self):
        from runtime.bp16_investigation import link_source, record_source_supersession
        inv = create_investigation(investigation_id="INV-SOURCE-CORRECTION",
            case_id="CASE-SOURCE-CORRECTION", title="Corrected source enquiry",
            actor_ref="player", tick=1)
        inv = link_source(inv, source_ref="BP19:INTERVIEW-OLD",
            source_version="interview-v1", actor_ref="player", tick=2,
            reason="Link original interview", event_id="SOURCE-OLD")
        inv = add_lead(inv, lead_id="LEAD-SOURCE-CORRECTION",
            description="Assess original interview account",
            basis="Original account recorded before correction",
            actor_ref="player", tick=3, reason="Create source-backed lead",
            source_refs=("BP19:INTERVIEW-OLD",),
            source_versions={"BP19:INTERVIEW-OLD":"interview-v1"})
        inv = record_source_supersession(inv,
            old_source_ref="BP19:INTERVIEW-OLD",
            new_source_ref="BP19:INTERVIEW-CORRECTED",
            old_version="interview-v1", new_version="interview-v2",
            actor_ref="npc-director:source-owner", tick=4,
            reason="Owner corrected transcript attribution",
            event_id="SOURCE-CORRECTION",
            affected_lead_ids=("LEAD-SOURCE-CORRECTION",))
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
        from runtime.bp42_game_access import GameGrant, GameActorKind
        policy = player_investigation_access_policy()
        policy._grants = policy._grants + tuple(GameGrant(
            GameActorKind.PLAYER, "read", f"source:{source_ref}",
            "investigation_output_source:dialogue", True)
            for source_ref in ("BP19:INTERVIEW-OLD", "BP19:INTERVIEW-CORRECTED"))
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, Mock(), "P-1",
                access_policy=policy)
            rendered = service.show("INV-SOURCE-CORRECTION")
        self.assertIn("Source correction notifications:", rendered)
        self.assertIn("BP19:INTERVIEW-OLD vinterview-v1 corrected by", rendered)
        self.assertIn("BP19:INTERVIEW-CORRECTED vinterview-v2", rendered)
        self.assertIn("LEAD-SOURCE-CORRECTION", rendered)
        self.assertIn("Prior decisions unchanged", rendered)
        lead = next(x for x in inv.items if x.record_id == "LEAD-SOURCE-CORRECTION")
        self.assertEqual(dict(lead.attributes)["basis"],
            "Original account recorded before correction")

    def test_player_view_never_generates_unrequested_recommended_leads_or_best_next_action(self):
        inv = create_investigation(investigation_id="INV-NEUTRAL-VIEW",
            case_id="CASE-NEUTRAL-VIEW", title="Neutral administrative view",
            actor_ref="player", tick=1)
        inv = add_lead(inv, lead_id="LEAD-NEUTRAL",
            description="Unverified account requiring assessment",
            basis="Player supplied information", actor_ref="player", tick=2,
            reason="Record unverified lead", source_refs=("source:BP16:LEAD-NEUTRAL",),
            source_versions={"source:BP16:LEAD-NEUTRAL": "BP16-V1"})
        inv = add_task(inv, task_id="TASK-NEUTRAL",
            description="Review the supplied account", actor_ref="player",
            tick=3, reason="Record actual assigned work")
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, Mock(), "P-1")
            rendered = service.show("INV-NEUTRAL-VIEW")
        lowered = rendered.lower()
        self.assertIn("LEAD-NEUTRAL", rendered)
        self.assertIn("TASK-NEUTRAL", rendered)
        for phrase in ("recommended lead", "best next action",
                       "you should investigate", "next lead to pursue",
                       "recommended next", "suspect to pursue"):
            with self.subTest(phrase=phrase):
                self.assertNotIn(phrase, lowered)

    def test_show_requires_bp42_permission_for_each_referenced_source(self):
        from runtime.bp16_investigation import link_source
        from runtime.bp42_game_access import GameGrant, GameActorKind
        inv = create_investigation(investigation_id="INV-SOURCE",
            case_id="CASE-SOURCE", title="Source restricted enquiry",
            actor_ref="player", tick=1)
        inv = link_source(inv, source_ref="BP19:INTERVIEW-RESTRICTED",
            source_version="v1", actor_ref="player", tick=2,
            reason="Link restricted interview", event_id="SOURCE-LINK")
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id): return inv, inv.version
        policy = player_investigation_access_policy()
        policy._grants = policy._grants + (GameGrant(
            GameActorKind.PLAYER, "read", "source:BP19:INTERVIEW-RESTRICTED",
            "investigation_output_source:dialogue", False),)
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, Mock(), "P-1",
                access_policy=policy)
            with self.assertRaises(Exception):
                service.show("INV-SOURCE")
        self.assertFalse(policy._audit.records[-1].allowed)
        self.assertEqual(policy._audit.records[-1].resource,
            "source:BP19:INTERVIEW-RESTRICTED")

    def test_lead_write_uses_current_version_and_player_access(self):
        class FakePort:
            def __init__(self, connect):
                self.current = create_investigation(investigation_id="INV-1",
                    case_id="CASE-1", title="Main enquiry", actor_ref="player", tick=1)
                self.saved = None
            def get(self, investigation_id):
                return self.current
            def get_versioned(self, investigation_id):
                return self.current, 1
            def save(self, investigation, **kwargs):
                self.saved = (investigation, kwargs)
                return {"record_version": 2, "replayed": False}
        kernel = Mock()
        kernel.status.return_value.world_tick = 42
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        with patch("runtime.bp16_player_service.PostgresInvestigationPort", FakePort):
            service = PostgresBP16PlayerService(lambda: None, kernel, "P-1")
            result = service.add_lead("INV-1", "LEAD-1", "Unverified account",
                "Player observation")
        self.assertIn("UNASSESSED", result)
        changed, kwargs = service._port.saved
        self.assertEqual(changed.items[0].record_id, "LEAD-1")
        self.assertEqual(changed.items[0].status, "UNASSESSED")
        self.assertEqual(kwargs["expected_version"], 1)

    def test_specialist_request_and_dispatch_commands_parse_and_route(self):
        request = parse_player_command(
            'investigation request INV-1 REQ-1 BP19 Interview "Person-1" "Clarify account" AUTH-1'
        )
        self.assertTrue(request.ok, request.error)
        self.assertEqual(request.command.arguments[0], "request")
        payload = '{"interview_id":"INT-1","participants":["PERSON-1"],"purpose":"Interview"}'
        dispatch = parse_player_command(f"investigation dispatch INV-1 REQ-1 {shlex.quote(payload)}")
        self.assertTrue(dispatch.ok, dispatch.error)
        service = Mock()
        service.request_specialist.return_value = "REQ-1 submitted"
        service.dispatch_specialist.return_value = "REQ-1 dispatched"
        interface = PlayerCommandInterface(Mock(), PlayerProfile("P-1", "Player"),
            investigation_service=service)
        requested = interface.execute(
            'investigation request INV-1 REQ-1 BP19 Interview "Person-1" "Clarify account" AUTH-1'
        )
        self.assertTrue(requested.ok)
        service.request_specialist.assert_called_once_with(
            "INV-1", "REQ-1", "BP19", "Interview", "Person-1", "Clarify account", "AUTH-1"
        )
        dispatched = interface.execute(f"investigation dispatch INV-1 REQ-1 {shlex.quote(payload)}")
        self.assertTrue(dispatched.ok)
        service.dispatch_specialist.assert_called_once_with("INV-1", "REQ-1", payload)

    def test_specialist_command_rejects_unknown_owner_and_non_object_payload(self):
        self.assertFalse(parse_player_command(
            'investigation request INV-1 REQ-1 BP16 Interview "scope" "purpose" AUTH'
        ).ok)
        self.assertFalse(parse_player_command(
            'investigation dispatch INV-1 REQ-1 "[]"'
        ).ok)

    def test_player_service_uses_database_record_version_for_task_and_specialist_request(self):
        class FakePort:
            def __init__(self, connect):
                self.current = create_investigation(investigation_id='INV-VERSIONED',
                    case_id='CASE-1', title='Versioned enquiry', actor_ref='player', tick=1)
                self.saved = None
            def get_versioned(self, investigation_id):
                return self.current, 7
            def save(self, investigation, **kwargs):
                self.saved = (investigation, kwargs)
                return {'record_version':8,'replayed':False}
        kernel = Mock()
        kernel.status.return_value.world_tick = 44
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        with patch('runtime.bp16_player_service.PostgresInvestigationPort', FakePort):
            service = PostgresBP16PlayerService(lambda: None, kernel, 'P-1')
            service.add_task('INV-VERSIONED','TASK-VERSIONED','Review a supplied source')
            self.assertEqual(service._port.saved[1]['expected_version'], 7)
            service.request_specialist('INV-VERSIONED','REQ-VERSIONED','BP19',
                'Interview','PERSON-1','Clarify account','AUTH-1')
            changed, kwargs = service._port.saved
            self.assertEqual(kwargs['expected_version'], 7)
            self.assertEqual(changed.items[-1].kind, 'SPECIALIST_REQUEST')

    def test_player_service_dispatches_json_through_atomic_specialist_workflow(self):
        class FakePort:
            def __init__(self, connect): pass
            def get_versioned(self, investigation_id):
                return create_investigation(investigation_id='INV-1',
                    case_id='CASE-1', title='Enquiry', actor_ref='player', tick=1), 3
        workflow = Mock()
        workflow.dispatch.return_value = {
            'owner_division':'BP19','owner_record_ref':'INT-1',
            'owner_record_version':1,'replayed':False,
        }
        kernel = Mock()
        kernel.status.return_value.world_tick = 45
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        with patch('runtime.bp16_player_service.PostgresInvestigationPort', FakePort):
            service = PostgresBP16PlayerService(lambda: None, kernel, 'P-1',
                specialist_workflow=workflow)
            payload = '{"interview_id":"INT-1","participants":["PERSON-1"],"purpose":"Interview"}'
            result = service.dispatch_specialist('INV-1','REQ-1',payload)
        self.assertIn('INT-1', result)
        workflow.dispatch.assert_called_once()
        self.assertEqual(workflow.dispatch.call_args.args[:3],
            ('INV-1','REQ-1',{'interview_id':'INT-1','participants':['PERSON-1'],'purpose':'Interview'}))

    def test_player_can_progress_specialist_owner_workflow(self):
        payload = '{"state":"ACTIVE"}'
        command = f"investigation progress INV-1 REQ-1 INTERVIEW STATE AUTH-1 {shlex.quote(payload)}"
        parsed = parse_player_command(command)
        self.assertTrue(parsed.ok, parsed.error)
        service = Mock()
        service.progress_specialist.return_value = "INTERVIEW STATE recorded"
        interface = PlayerCommandInterface(Mock(), PlayerProfile("P-1", "Player"),
            investigation_service=service)
        result = interface.execute(command)
        self.assertTrue(result.ok)
        service.progress_specialist.assert_called_once_with(
            "INV-1", "REQ-1", "INTERVIEW", "STATE", "AUTH-1", payload
        )

    def test_player_service_progression_uses_bp30_bp42_workflow(self):
        workflow = Mock()
        workflow.progress.return_value = {"owner_record_version": 2}
        kernel = Mock()
        kernel.status.return_value.world_tick = 46
        kernel.status.return_value.lifecycle = Lifecycle.RUNNING
        kernel.status.return_value.player_present = True
        service = PostgresBP16PlayerService(lambda: None, kernel, "P-1",
            specialist_workflow=workflow)
        result = service.progress_specialist("INV-1", "REQ-1", "INTERVIEW",
            "STATE", "AUTH-1", '{"state":"ACTIVE"}')
        self.assertIn("Owner version 2", result)
        kwargs = workflow.progress.call_args.kwargs
        self.assertEqual(kwargs["authority_ref"], "AUTH-1")
        self.assertEqual(kwargs["actor_ref"], "player")
        self.assertEqual(kwargs["operation"], "STATE")
        self.assertEqual(kwargs["state"], "ACTIVE")

if __name__ == "__main__":
    unittest.main()
