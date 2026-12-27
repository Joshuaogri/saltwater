import unittest

from runtime.bp25_arrests_warrants import (
    consider_arrest, decide_arrest, record_arrest_execution, create_warrant, decide_warrant,
    create_search, update_search, record_seizure, submit_warrant,
    record_warrant_service, record_warrant_execution,
    record_arrest_safeguards, record_arrest_execution_detail, record_personal_property,
)
from runtime.bp25_arrests_store import PostgresBP25ArrestStore, BP25StoreError
from runtime.bp38_record_store import InMemoryRecordStore


class BP25CanonicalStoreTests(unittest.TestCase):
    def setUp(self):
        self.records = InMemoryRecordStore()
        self.store = PostgresBP25ArrestStore(self.records)
        self.actor = "player:bp25-test"

    def test_arrest_round_trip_and_versioned_progression(self):
        record = consider_arrest(
            arrest_id="AR-1", case_ref="CASE-1", person_ref="PERSON-1",
            grounds_refs=("GROUND-1",), authority_ref="AUTH-1",
            purpose="Fictional grounds", actor_ref="player", tick=1,
            event_id="AR-1:considered",
        )
        self.store.save_arrest(record, actor_ref=self.actor)
        restored = self.store.get_arrest("AR-1", actor_ref=self.actor)
        self.assertEqual(restored, record)
        updated = decide_arrest(
            restored, decision="AUTHORISED", decision_ref="DEC-1",
            actor_ref="npc-director:decision-maker", tick=2,
            event_id="AR-1:decision:2", reason="Decision recorded",
        )
        updated = record_arrest_safeguards(updated, notice_refs=("NOTICE-1",),
            support_refs=("SUPPORT-1",), interpreter_ref="INTERPRETER-1",
            welfare_ref="WELFARE-1", actor_ref="npc-director:officer",
            tick=3, event_id="AR-1:safeguards", reason="Safeguards recorded")
        updated = record_arrest_execution(updated, outcome="COMPLETED",
            actor_ref="npc-director:officer", tick=4,
            event_id="AR-1:completed", reason="Completed")
        updated = record_arrest_execution_detail(updated, location_ref="LOC-1",
            persons_present_refs=("OFFICER-1",), deviations=(),
            actor_ref="npc-director:officer", tick=5,
            event_id="AR-1:execution-detail", reason="Details recorded")
        updated = record_personal_property(updated, property_ref="PROPERTY-1",
            actor_ref="npc-director:officer", tick=6,
            event_id="AR-1:property", reason="Property recorded")
        self.store.save_arrest(updated, actor_ref=self.actor)
        self.assertEqual(self.store.get_arrest("AR-1", actor_ref=self.actor), updated)
        self.assertEqual(len(self.store.list_arrests(actor_ref=self.actor)), 1)

    def test_warrant_round_trip_preserves_scope_and_versions(self):
        record = create_warrant(
            warrant_id="WR-1", case_ref="CASE-1", target_ref="PLACE-1",
            target_kind="PREMISES", scope=("ROOM-A", "ROOM-B"),
            authority_ref="AUTH-1", expiry_ref="EXP-1",
            actor_ref="player", tick=1, event_id="WR-1:drafted",
            conditions=("Only listed premises and rooms",),
        )
        self.store.save_warrant(record, actor_ref=self.actor)
        restored = self.store.get_warrant("WR-1", actor_ref=self.actor)
        submitted = submit_warrant(restored, actor_ref="player", tick=2,
            event_id="WR-1:submitted", reason="Application submitted")
        issued = decide_warrant(
            submitted, decision="ISSUED", actor_ref="npc-director:issuer",
            tick=3, event_id="WR-1:issued", reason="Approved",
        )
        served = record_warrant_service(issued, service_ref="SERVICE-1",
            actor_ref="npc-director:server", tick=4, event_id="WR-1:served",
            reason="Service recorded")
        updated = record_warrant_execution(served, outcome="EXECUTED",
            location_ref="LOC-1", persons_present_refs=("OFFICER-1",),
            actor_ref="npc-director:officer", tick=5, event_id="WR-1:executed",
            reason="Execution completed")
        self.store.save_warrant(updated, actor_ref=self.actor)
        actual = self.store.get_warrant("WR-1", actor_ref=self.actor)
        self.assertEqual(actual, updated)
        self.assertEqual(actual.scope, ("ROOM-A", "ROOM-B"))
        self.assertEqual(actual.conditions, ("Only listed premises and rooms",))
        self.assertEqual(actual.service_ref, "SERVICE-1")
        self.assertEqual(actual.execution_location_ref, "LOC-1")

    def test_search_round_trip_preserves_seized_bp23_exhibit_links(self):
        record = create_search(
            search_id="SR-1", case_ref="CASE-1", target_ref="PLACE-1",
            target_kind="PREMISES", authority_ref="AUTH-1",
            scope=("ROOM-A",), actor_ref="player", tick=1,
            event_id="SR-1:planned",
        )
        record = update_search(
            record, new_status="AUTHORISED", actor_ref="npc-director:authoriser",
            tick=2, event_id="SR-1:authorised", reason="Approved",
        )
        record = update_search(
            record, new_status="IN_PROGRESS", actor_ref="npc-director:officer",
            tick=3, event_id="SR-1:started", reason="Started",
        )
        record = record_seizure(
            record, exhibit_ref="EX-1", authority_ref="AUTH-1",
            actor_ref="npc-director:officer", tick=4,
            event_id="SR-1:seizure", reason="Recovered",
        )
        self.store.save_search(record, actor_ref=self.actor)
        self.assertEqual(self.store.get_search("SR-1", actor_ref=self.actor), record)
        self.assertEqual(self.store.list_searches(actor_ref=self.actor)[0].seized_exhibit_refs, ("EX-1",))

    def test_missing_record_returns_none_and_duplicate_ids_are_not_created(self):
        self.assertIsNone(self.store.get_arrest("MISSING", actor_ref=self.actor))
        record = consider_arrest(
            arrest_id="AR-2", case_ref="CASE-1", person_ref="PERSON-2",
            grounds_refs=("GROUND-2",), authority_ref="AUTH-1",
            purpose="Fictional grounds", actor_ref="player", tick=1,
            event_id="AR-2:considered",
        )
        self.store.save_arrest(record, actor_ref=self.actor)
        self.store.save_arrest(record, actor_ref=self.actor)
        self.assertEqual(len(self.store.list_arrests(actor_ref=self.actor)), 1)

    def test_rejects_wrong_record_type(self):
        with self.assertRaises(BP25StoreError):
            self.store.save_arrest(object(), actor_ref=self.actor)


if __name__ == "__main__":
    unittest.main()
