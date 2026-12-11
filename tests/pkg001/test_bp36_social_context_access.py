import unittest
from contextlib import contextmanager

from runtime.bp36_social_context import (
    PostgresBP03PersonKnowledgeReader,
    SocialContextError,
)


class Cursor:
    def __init__(self, rows):
        self.rows = rows
        self.calls = []

    def execute(self, sql, params):
        self.calls.append((sql, params))

    def fetchall(self):
        return self.rows


class BP36PersonKnowledgeAccessTests(unittest.TestCase):
    def setUp(self):
        self.rows = [
            (1, 42, "received", "SW-INFO:PUBLIC-01", 100, 7, 10, 0.8, "BP03:SOURCE:1"),
            (2, 42, "inferred", "hidden_truth/checkpoint", 101, 8, 11, 0.9, "BP03:SOURCE:2"),
            (3, 42, "observed", "SW-INFO:PUBLIC-03", 102, 9, 12, 0.7, "BP03:SOURCE:3"),
            (4, 42, "received", "SW-INFO:PUBLIC-04", 103, None, 13, 0.6, "BP03:SOURCE:4"),
        ]
        self.cursor = Cursor(self.rows)

        @contextmanager
        def connect():
            class Connection:
                @contextmanager
                def cursor(inner_self):
                    yield self.cursor
            yield Connection()

        self.connect = connect

    def test_person_knowledge_filters_hidden_truth_and_inaccessible_provenance(self):
        decisions = []

        def authorize(actor_kind, actor_ref, action, resource, purpose):
            decisions.append((actor_kind, actor_ref, action, resource, purpose))
            if action == "social_context.person_knowledge.read":
                return resource == "person:42"
            if resource == "hidden_truth/checkpoint":
                return False
            if resource == "source:BP03:SOURCE:3":
                return False
            return True

        reader = PostgresBP03PersonKnowledgeReader(self.connect, authorize)
        visible = reader.read_for_person(
            42, actor_kind="npc_director", actor_ref="npc-director:service-1",
            as_of_tick=50,
        )
        self.assertEqual([item.knowledge_id for item in visible], [1, 4])
        self.assertNotIn("hidden_truth/checkpoint", [item.information_ref for item in visible])
        self.assertNotIn("BP03:SOURCE:3", [item.source_ref for item in visible])
        self.assertIn(("npc_director", "npc-director:service-1", "read",
                      "source:BP03:SOURCE:1", "npc_knowledge_projection:source"), decisions)
        self.assertIn(("npc_director", "npc-director:service-1", "read",
                      "event:100", "npc_knowledge_projection:source"), decisions)
        self.assertIn(("npc_director", "npc-director:service-1", "read",
                      "person:7", "npc_knowledge_projection:source_person"), decisions)

    def test_policy_provider_failure_fails_closed_without_returning_knowledge(self):
        def authorize(actor_kind, actor_ref, action, resource, purpose):
            if action == "social_context.person_knowledge.read":
                return True
            raise RuntimeError("policy provider unavailable")

        reader = PostgresBP03PersonKnowledgeReader(self.connect, authorize)
        with self.assertRaises(SocialContextError):
            reader.read_for_person(
                42, actor_kind="npc_director", actor_ref="npc-director:service-1",
                as_of_tick=50,
            )

    def test_person_level_denial_prevents_database_query(self):
        reader = PostgresBP03PersonKnowledgeReader(
            self.connect, lambda *args: False
        )
        with self.assertRaises(SocialContextError):
            reader.read_for_person(
                42, actor_kind="npc_director", actor_ref="npc-director:service-1",
                as_of_tick=50,
            )
        self.assertEqual(self.cursor.calls, [])


if __name__ == "__main__":
    unittest.main()
