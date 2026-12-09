"""End-to-end BP16 adapter integration against disposable PostgreSQL."""
import os
from dataclasses import replace
import unittest
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

import psycopg

from runtime.postgres_case_port import PostgresCasePort
from runtime.bp16_investigation import (
    create_investigation, add_lead, add_objective, add_task,
    create_handover, acknowledge_handover,
)
from runtime.postgres_investigation_port import PostgresInvestigationPort, PostgresInvestigationPortError
from runtime.bp16_npc_readiness import BP16NPCReadinessError, PostgresBP16NPCReadinessReader
from runtime.recovery import PostgresRecoveryStore, CheckpointSource


@unittest.skipUnless(os.environ.get("DATABASE_URL"), "disposable PostgreSQL is required")
class BP16PostgresIntegrationTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
