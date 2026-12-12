from __future__ import annotations

import unittest
from contextlib import contextmanager
from unittest.mock import patch

from fastapi import HTTPException

from api import server


class Cursor:
    def __init__(self, rows):
        self.rows = list(rows)
        self.current = None
        self.statements = []

    def execute(self, sql, params=None):
        self.statements.append((sql, params))
        self.current = self.rows.pop(0)

    def fetchone(self):
        return self.current


class Connection:
    def __init__(self, cursor):
        self.cursor_value = cursor

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    @contextmanager
    def cursor(self):
        yield self.cursor_value


class NavigationApiTests(unittest.TestCase):
    def test_position_is_empty_until_a_movement_event_exists(self):
        cursor = Cursor([(12, 2, True), ("sw_people.person_movement_event",), None])
        with patch.object(server, "_verified_player_context", return_value=(object(), type("Context", (), {"person_id": 44})())), \
             patch.object(server, "_connect", return_value=Connection(cursor)):
            result = server.player_road_position("Bearer valid-session")
        self.assertTrue(result["ok"])
        self.assertTrue(result["movement_history_ready"])
        self.assertIsNone(result["position_ref"])
        self.assertEqual(result["world_tick"], 12)
        self.assertEqual(result["message"], "No player road position has been recorded yet.")
        self.assertEqual(len(cursor.statements), 3)

    def test_position_reports_missing_bp03_movement_schema_without_failing(self):
        cursor = Cursor([(12, 2, True), (None,)])
        context = type("Context", (), {"person_id": 44})()
        with patch.object(server, "_verified_player_context", return_value=(object(), context)), \
             patch.object(server, "_connect", return_value=Connection(cursor)):
            result = server.player_road_position("Bearer valid-session")
        self.assertTrue(result["ok"])
        self.assertFalse(result["movement_history_ready"])
        self.assertIsNone(result["position_ref"])
        self.assertIn("not installed", result["message"])
        self.assertEqual(len(cursor.statements), 3)

    def test_position_uses_latest_persisted_movement_for_authenticated_person(self):
        cursor = Cursor([(15, 2, True), ("sw_people.person_movement_event",), ("SWN-01-02", 14, "driving")])
        context = type("Context", (), {"person_id": 44})()
        with patch.object(server, "_verified_player_context", return_value=(object(), context)), \
             patch.object(server, "_connect", return_value=Connection(cursor)):
            result = server.player_road_position("Bearer valid-session")
        self.assertTrue(result["movement_history_ready"])
        self.assertEqual(result["position_ref"], "SWN-01-02")
        self.assertEqual(result["position_tick"], 14)
        self.assertEqual(result["travel_mode"], "driving")
        self.assertEqual(cursor.statements[2][1], (44,))

    def test_route_preview_uses_bp02_and_does_not_start_movement(self):
        cursor = Cursor([(20, 2, True)])
        context = object()
        navigation = type("Navigation", (), {
            "preview": lambda self, **kwargs: "READ-ONLY ROUTE"
        })()
        with patch.object(server, "_verified_player_context", return_value=(object(), context)), \
             patch.object(server, "_connect", return_value=Connection(cursor)), \
             patch.object(server.BP02PlayerRoadNavigation, "postgres", return_value=navigation) as factory:
            result = server.player_road_route_preview(
                server.PlayerRoadPreviewRequest(
                    mode="car", origin_ref="SWN-01-01", destination_ref="SWN-01-02"
                ),
                "Bearer valid-session",
            )
        self.assertTrue(result["ok"])
        self.assertEqual(result["preview"], "READ-ONLY ROUTE")
        self.assertFalse(result["movement_started"])
        factory.assert_called_once()

    def test_route_preview_rejects_unsupported_mode(self):
        with patch.object(server, "_verified_player_context", return_value=(object(), object())):
            with self.assertRaises(HTTPException) as raised:
                server.player_road_route_preview(
                    server.PlayerRoadPreviewRequest(
                        mode="train", origin_ref="SWN-01-01", destination_ref="SWN-01-02"
                    ),
                    "Bearer valid-session",
                )
        self.assertEqual(raised.exception.status_code, 422)


if __name__ == "__main__":
    unittest.main()
