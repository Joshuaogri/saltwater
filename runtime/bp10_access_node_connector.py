"""Evidence-gated BP10 access-point to canonical BP02 road-node resolution."""
from __future__ import annotations

from typing import Any, Callable


class PatrolAccessConnectorError(RuntimeError):
    """An access point cannot be connected to the canonical road graph safely."""


class PostgresPatrolAccessNodeResolver:
    """Resolve only explicitly approved, physically and legally verified links.

    Candidate geometry, nearest-road proximity and address identity are never
    treated as an operational connector. BP02 remains the source of node IDs.
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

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
                "No approved, physically verified and legally authorised access connector is available."
            ) from exc
