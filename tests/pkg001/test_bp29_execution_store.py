import unittest
from dataclasses import asdict

from runtime.bp29_corrections import (
    admit_custodial_sentence, receive_sentence,
)
from runtime.bp29_execution_store import PostgresBP29ExecutionResolver
from runtime.bp38_record_store import InMemoryRecordStore


class BP29ExecutionResolverTests(unittest.TestCase):
    def test_resolves_latest_owner_record_and_preserves_event_history(self):
        actor = "npc-director:main"
        records = InMemoryRecordStore()
        execution = receive_sentence(
            execution_id="EXEC-1", person_ref="PERSON-1",
            proceeding_ref="PROCEEDING-1", court_sentence_ref="SENTENCE-1",
            court_verdict="GUILTY", sentence_type="CUSTODIAL",
            institution_ref="FACILITY-1", actor_ref=actor, tick=10,
            event_id="EXEC-1:received", reason="Court sentence received",
        )
        reference = PostgresBP29ExecutionResolver.reference(execution.execution_id)
        refs = (
            reference, "bp03:person:PERSON-1", "bp28:proceeding:PROCEEDING-1",
            "bp28:court-sentence:SENTENCE-1", "bp09:facility:FACILITY-1",
        )
        source = "bp28:court-sentence:SENTENCE-1"
        records.create_record(
            owner_domain="corrections", record_type="sentence.execution",
            schema_version=1, payload=asdict(execution), references=refs,
            source_ref=source, actor_ref=actor, recorded_tick=10,
            idempotency_key="bp29:execution:EXEC-1:create",
            authorization_actor_ref=actor,
        )

        active = admit_custodial_sentence(
            execution, admission_ref="ADMISSION-1",
            receiving_acknowledged=True, actor_ref=actor, tick=11,
            event_id="EXEC-1:admitted", reason="Receiving institution accepted",
        )
        records.correct_record(
            records.find_by_reference(reference, actor_ref=actor)[0].record_id,
            payload=asdict(active), references=refs, source_ref=source,
            actor_ref=actor, recorded_tick=11,
            reason="Custodial admission accepted",
            idempotency_key="bp29:execution:EXEC-1:v2",
            authorization_actor_ref=actor,
        )

        resolver = PostgresBP29ExecutionResolver(records, actor_ref=actor)
        resolved = resolver("EXEC-1")
        self.assertEqual(resolved, active)
        self.assertEqual(resolved.status, "ACTIVE")
        self.assertEqual([event.kind for event in resolved.events], [
            "SENTENCE_RECEIVED", "CUSTODY_ADMISSION_ACCEPTED",
        ])

    def test_missing_execution_returns_none(self):
        resolver = PostgresBP29ExecutionResolver(
            InMemoryRecordStore(), actor_ref="npc-director:main",
        )
        self.assertIsNone(resolver("NO-SUCH-EXECUTION"))

    def test_invalid_execution_reference_fails_closed(self):
        resolver = PostgresBP29ExecutionResolver(
            InMemoryRecordStore(), actor_ref="npc-director:main",
        )
        with self.assertRaises(ValueError):
            resolver(" ")


if __name__ == "__main__":
    unittest.main()
