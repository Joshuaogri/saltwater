"""Read-only preflight of BP03 civilian routine plans on the game-runtime branch."""
from __future__ import annotations

import json
import os

import psycopg

from runtime.bp03_routine_materializer import PostgresBP03RoutineMaterializer


def connect_read_only():
    dsn = os.environ.get("SALTWATER_NEON_GAME_RUNTIME_URL", "").strip()
    if not dsn:
        raise RuntimeError("SALTWATER_NEON_GAME_RUNTIME_URL is required")
    connection = psycopg.connect(dsn)
    with connection.cursor() as cursor:
        cursor.execute("SET SESSION CHARACTERISTICS AS TRANSACTION READ ONLY")
    return connection


def main() -> None:
    with connect_read_only() as connection:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT person_id FROM sw_player.identity_binding ORDER BY person_id"
            )
            player_rows = cursor.fetchall()
    player_ids = [int(row[0]) for row in player_rows]
    if len(player_ids) != 1:
        raise RuntimeError(
            f"expected exactly one configured player binding, found {len(player_ids)}"
        )

    result = PostgresBP03RoutineMaterializer(connect_read_only).materialize(
        player_person_id=player_ids[0],
        apply=False,
    )
    report = {
        "target": "game-runtime",
        "world_tick": result.world_tick,
        "player_person_id": player_ids[0],
        "planned_routine_count": result.planned_count,
        "applied": result.applied,
        "routine_ids_created": len(result.routine_ids),
        "database_writes": 0,
    }
    print(json.dumps(report, sort_keys=True))
    if result.applied or result.routine_ids:
        raise RuntimeError("read-only BP03 preflight unexpectedly returned applied routine IDs")


if __name__ == "__main__":
    main()
