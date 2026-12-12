"""BP10 game-world-authorised access-point to canonical BP02 road-node resolution."""
from __future__ import annotations

from typing import Any, Callable


class PatrolAccessConnectorError(RuntimeError):
    """An access point cannot be connected to the canonical road graph safely."""


class PostgresPatrolAccessNodeResolver:
    """Resolve only explicitly approved BP02 connectors.

    The database accepts either verified operational evidence or the explicit
    PLAYER_GAMEWORLD_APPROVAL state. The latter is fictional game authority,
    not a claim of real-world physical inspection or legal access. Candidate
    geometry and proximity alone are never operational connectors. BP02 remains
    the source of node IDs.
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def resolve_location_node(self, location_source_id: str, *, effective_tick: int) -> str:
        """Resolve a canonical BP02 node directly or an approved access point."""
        if not isinstance(location_source_id, str) or not location_source_id.strip():
            raise ValueError("a canonical BP02 location source ID is required")
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT source_id FROM sw_geo.bp02_node WHERE source_id=%s",
                        (location_source_id.strip(),),
                    )
                    row = cur.fetchone()
            if row is not None:
                if row[0] != location_source_id.strip():
                    raise PatrolAccessConnectorError("BP02 node identity did not match the requested location.")
                return row[0]
        except PatrolAccessConnectorError:
            raise
        except Exception as exc:
            raise PatrolAccessConnectorError("Canonical BP02 node lookup failed.") from exc
        return self.resolve(
            location_source_id.strip(), effective_tick=effective_tick
        )["road_node_source_id"]

    def resolve(self, access_point_source_id: str, *, effective_tick: int) -> dict:
        if not isinstance(access_point_source_id, str) or not access_point_source_id.strip():
            raise ValueError("a canonical BP02 access-point source ID is required")
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT access_point_source_id,road_node_source_id,
                                  geography_release_id,connector_id,evidence_ref
                           FROM sw_police.resolve_patrol_access_node(%s,%s)""",
                        (access_point_source_id.strip(), effective_tick),
                    )
                    rows = cur.fetchall()
            if len(rows) != 1:
                raise PatrolAccessConnectorError(
                    "BP10 requires exactly one approved BP02 access-to-node connector."
                )
            keys = (
                "access_point_source_id", "road_node_source_id",
                "geography_release_id", "connector_id", "evidence_ref",
            )
            record = dict(zip(keys, rows[0], strict=True))
            if (
                record["access_point_source_id"] != access_point_source_id.strip()
                or not record["road_node_source_id"]
                or record["geography_release_id"] != "SW-BP02-OPERATIONAL-GEOGRAPHY-V1"
                or not record["connector_id"]
                or not record["evidence_ref"]
            ):
                raise PatrolAccessConnectorError(
                    "BP02 connector resolver returned incomplete or conflicting identity evidence."
                )
            return record
        except PatrolAccessConnectorError:
            raise
        except Exception as exc:
            raise PatrolAccessConnectorError(
                "No approved BP02 access connector is available for this game-world location."
            ) from exc
