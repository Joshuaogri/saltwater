"""Disposable PostgreSQL restart integration for BP25 over BP38 canonical records."""
import os
import unittest
from uuid import uuid4

import psycopg

from runtime.bp25_arrests_warrants import (
    consider_arrest, decide_arrest, record_arrest_execution,
    record_arrest_safeguards, record_arrest_execution_detail, record_personal_property,
    create_warrant, decide_warrant, create_search, update_search, record_seizure, submit_warrant,
    record_warrant_service, record_warrant_execution,
)
from runtime.bp25_arrests_store import PostgresBP25ArrestStore
from runtime.bp38_record_store import PostgresRecordStore


@unittest.skipUnless(os.environ.get("BP25_POSTGRES_INTEGRATION") == "1",
                     "requires the isolated BP25 disposable PostgreSQL workflow")
class BP25PostgresIntegrationTests(unittest.TestCase):
    def test_restart_restore_and_append_only_versions_for_all_record_types(self):
        dsn = os.environ["DATABASE_URL"]
        actor = "player:bp25-postgres-integration"

        def connect():
            return psycopg.connect(dsn)

        first = PostgresBP25ArrestStore(PostgresRecordStore(connect, lambda *_: True))
        suffix = uuid4().hex
        arrest_id, warrant_id, search_id = (f"AR-{suffix}", f"WR-{suffix}", f"SR-{suffix}")

        arrest = consider_arrest(
            arrest_id=arrest_id, case_ref="CASE-PG", person_ref="PERSON-PG",
            grounds_refs=("GROUND-PG",), authority_ref="AUTH-PG",
            purpose="Disposable fictional test", actor_ref="player", tick=1,
            event_id=f"{arrest_id}:considered",
        )
        first.save_arrest(arrest, actor_ref=actor)
        arrest = decide_arrest(
            arrest, decision="AUTHORISED", decision_ref="DEC-PG",
            actor_ref="npc-director:decision-maker", tick=2,
            event_id=f"{arrest_id}:decision", reason="Disposable decision",
        )
        arrest = record_arrest_safeguards(arrest, notice_refs=("NOTICE-PG",),
            support_refs=("SUPPORT-PG",), interpreter_ref="INTERPRETER-PG",
            welfare_ref="WELFARE-PG", actor_ref="npc-director:officer",
            tick=3, event_id=f"{arrest_id}:safeguards", reason="Safeguards recorded")
        arrest = record_arrest_execution(arrest, outcome="COMPLETED",
            actor_ref="npc-director:officer", tick=4,
            event_id=f"{arrest_id}:completed", reason="Arrest completed")
        arrest = record_arrest_execution_detail(arrest, location_ref="LOC-PG",
            persons_present_refs=("OFFICER-PG", "PERSON-PG"),
            deviations=("No deviation",), actor_ref="npc-director:officer",
            tick=5, event_id=f"{arrest_id}:execution-detail", reason="Details recorded")
        arrest = record_personal_property(arrest, property_ref="PROPERTY-PG",
            actor_ref="npc-director:officer", tick=6,
            event_id=f"{arrest_id}:property", reason="Property recorded")
        first.save_arrest(arrest, actor_ref=actor)

        warrant = create_warrant(
            warrant_id=warrant_id, case_ref="CASE-PG", target_ref="PLACE-PG",
            target_kind="PREMISES", scope=("ROOM-PG",), authority_ref="AUTH-PG",
            expiry_ref="EXP-PG", actor_ref="player", tick=1,
            event_id=f"{warrant_id}:drafted",
            conditions=("Only listed premises and rooms",),
        )
        first.save_warrant(warrant, actor_ref=actor)
        warrant = submit_warrant(warrant, actor_ref="player", tick=2,
            event_id=f"{warrant_id}:submitted", reason="Disposable submission")
        warrant = decide_warrant(
            warrant, decision="ISSUED", actor_ref="npc-director:issuer",
            tick=3, event_id=f"{warrant_id}:issued", reason="Disposable approval",
        )
        warrant = record_warrant_service(warrant, service_ref=f"SERVICE-{suffix}",
            actor_ref="npc-director:server", tick=4,
            event_id=f"{warrant_id}:served", reason="Service recorded")
        warrant = record_warrant_execution(warrant, outcome="EXECUTED",
            location_ref="LOC-PG", persons_present_refs=("OFFICER-PG",),
            actor_ref="npc-director:officer", tick=5,
            event_id=f"{warrant_id}:executed", reason="Disposable execution")
        first.save_warrant(warrant, actor_ref=actor)

        search = create_search(
            search_id=search_id, case_ref="CASE-PG", target_ref="PLACE-PG",
            target_kind="PREMISES", authority_ref="AUTH-PG", scope=("ROOM-PG",),
            actor_ref="player", tick=1, event_id=f"{search_id}:planned",
        )
        search = update_search(
            search, new_status="AUTHORISED", actor_ref="npc-director:authoriser",
            tick=2, event_id=f"{search_id}:authorised", reason="Approved",
        )
        search = update_search(
            search, new_status="IN_PROGRESS", actor_ref="npc-director:officer",
            tick=3, event_id=f"{search_id}:started", reason="Started",
        )
        search = record_seizure(
            search, exhibit_ref="EX-PG", authority_ref="AUTH-PG",
            actor_ref="npc-director:officer", tick=4,
            event_id=f"{search_id}:seizure", reason="Recovered",
        )
        first.save_search(search, actor_ref=actor)

        # A new adapter instance simulates process restart; all records come back from PostgreSQL.
        restored = PostgresBP25ArrestStore(PostgresRecordStore(connect, lambda *_: True))
        self.assertEqual(restored.get_arrest(arrest_id, actor_ref=actor), arrest)
        self.assertEqual(restored.get_warrant(warrant_id, actor_ref=actor), warrant)
        self.assertEqual(warrant.conditions, ("Only listed premises and rooms",))
        self.assertEqual(restored.get_search(search_id, actor_ref=actor), search)
        self.assertEqual(len(restored.list_arrests(actor_ref=actor)), 1)
        self.assertEqual(len(restored.list_warrants(actor_ref=actor)), 1)
        self.assertEqual(len(restored.list_searches(actor_ref=actor)), 1)

        with connect() as conn:
            rows = conn.execute(
                "SELECT record_type, count(*), max(version) FROM sw_core.canonical_record "
                "WHERE owner_domain='arrests' AND (references_json ? %s OR references_json ? %s OR references_json ? %s) "
                "GROUP BY record_type ORDER BY record_type",
                (first._reference("arrest", arrest_id),
                 first._reference("warrant", warrant_id),
                 first._reference("search", search_id)),
            ).fetchall()
            events = conn.execute(
                "SELECT count(*) FROM sw_core.canonical_record_event e "
                "JOIN sw_core.canonical_record r USING(record_id) "
                "WHERE r.owner_domain='arrests' AND (r.references_json ? %s OR r.references_json ? %s OR r.references_json ? %s)",
                (first._reference("arrest", arrest_id),
                 first._reference("warrant", warrant_id),
                 first._reference("search", search_id)),
            ).fetchone()[0]
        self.assertEqual([(row[0], row[1], row[2]) for row in rows],
                         [("arrest.record", 2, 2), ("search.record", 1, 1), ("warrant.record", 2, 2)])
        self.assertEqual(events, 5)


if __name__ == "__main__":
    unittest.main()
