"""Authoritative BP02 road graph and versioned BP10 patrol travel policy.

Travel speeds are in fictional metres per simulation tick. They are game
calibration values, not real-world ETAs or a claim about BP37 civil-time scale.
Dynamic closures/congestion/weather are consumed only when supplied by an
authoritative tick-specific conditions provider; absent data is not invented.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Callable, Mapping

from runtime.bp10_patrol_routing import (
    DeterministicPatrolRoutePlanner,
    PatrolRouteError,
    build_bp02_road_edges,
)
from runtime.bp10_access_node_connector import PostgresPatrolAccessNodeResolver


class PatrolRoadGraphUnavailable(RuntimeError):
    """The accepted BP02 road graph cannot be read or verified."""


@dataclass(frozen=True, slots=True)
class PatrolTravelPolicySnapshot:
    policy_ref: str
    policy_version: int
    mode: str
    speed_metres_per_tick: float
    closed_segment_refs: tuple[str, ...] = ()
    segment_congestion: Mapping[str, float] | None = None
    segment_weather: Mapping[str, float] | None = None


class BP10PatrolTravelPolicyProvider:
    """Versioned in-game movement calibration for supported frontline units.

    General patrol defaults to foot patrol until BP08 records an explicit
    vehicle mode. Traffic road policing uses motor-vehicle movement and is
    already gated by BP08/BP09 readiness. Unknown unit types fail closed.
    """

    POLICY_REF = "SW-BP10-PATROL-TRAVEL-POLICY-V1"
    POLICY_VERSION = 1
    _UNIT_MODES = {
        "general_patrol": "pedestrian",
        "traffic_road_policing": "motor_vehicle",
        "public_order_events": "pedestrian",
    }
    _SPEEDS = {
        "pedestrian": 80.0,
        "cycle": 200.0,
        "motor_vehicle": 500.0,
        "emergency": 750.0,
    }

    def __init__(self, conditions_reader: Callable[[int], Mapping[str, Any]] | None = None):
        if conditions_reader is not None and not callable(conditions_reader):
            raise TypeError("conditions_reader must be callable")
        self._conditions_reader = conditions_reader

    def for_unit(self, unit_type_code: str, *, world_tick: int) -> PatrolTravelPolicySnapshot:
        if not isinstance(unit_type_code, str) or not unit_type_code.strip():
            raise ValueError("unit_type_code is required")
        if type(world_tick) is not int or world_tick < 0:
            raise ValueError("world_tick must be a non-negative integer")
        mode = self._UNIT_MODES.get(unit_type_code)
        if mode is None:
            raise PatrolRoadGraphUnavailable(
                f"No approved BP10 travel mode exists for unit type {unit_type_code!r}."
            )
        conditions = self._conditions_reader(world_tick) if self._conditions_reader else {}
        if not isinstance(conditions, Mapping):
            raise PatrolRoadGraphUnavailable("Tick-specific patrol travel conditions are malformed.")
        return PatrolTravelPolicySnapshot(
            policy_ref=self.POLICY_REF,
            policy_version=self.POLICY_VERSION,
            mode=mode,
            speed_metres_per_tick=self._SPEEDS[mode],
            closed_segment_refs=tuple(conditions.get("closed_segment_refs", ())),
            segment_congestion=dict(conditions.get("segment_congestion", {})),
            segment_weather=dict(conditions.get("segment_weather", {})),
        )


@dataclass(frozen=True, slots=True)
class BP02RoadGraphSnapshot:
    release_id: str
    graph_version: str
    geography_payload: Mapping[str, Any]


class PostgresBP02RoadGraphReader:
    """Read only the accepted operational BP02 release and its road segments."""

    RELEASE_ID = "SW-BP02-OPERATIONAL-GEOGRAPHY-V1"

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def read(self) -> BP02RoadGraphSnapshot:
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT release_id,gameplay_release_accepted,record_counts
                           FROM sw_geo.bp02_release WHERE release_id=%s""",
                        (self.RELEASE_ID,),
                    )
                    releases = cur.fetchall()
                    if len(releases) != 1:
                        raise PatrolRoadGraphUnavailable("Accepted BP02 operational release is missing or ambiguous.")
                    release_id, accepted, record_counts = releases[0]
                    if release_id != self.RELEASE_ID or accepted is not True:
                        raise PatrolRoadGraphUnavailable("BP02 operational geography is not gameplay-accepted.")
                    cur.execute(
                        """SELECT source_id,from_node_source_id,to_node_source_id,length_m,
                                  direction,modes,access,record
                           FROM sw_geo.bp02_segment ORDER BY source_id"""
                    )
                    rows = cur.fetchall()
            expected = int((record_counts or {}).get("road_segments", -1))
            if expected < 1 or len(rows) != expected:
                raise PatrolRoadGraphUnavailable("BP02 road segment count does not match its accepted release manifest.")
            segments = []
            versions = set()
            seen = set()
            for source_id, from_node, to_node, length_m, direction, modes, access, record in rows:
                if not source_id or source_id in seen or not from_node or not to_node:
                    raise PatrolRoadGraphUnavailable("BP02 road segment identity or endpoint is invalid.")
                seen.add(source_id)
                item = dict(record or {})
                version = item.get("version")
                if not isinstance(version, str) or not version.strip():
                    raise PatrolRoadGraphUnavailable("BP02 road segment lacks its source graph version.")
                versions.add(version)
                item.update({
                    "id": source_id,
                    "from_node_id": from_node,
                    "to_node_id": to_node,
                    "length_m": float(length_m),
                    "direction": direction,
                    "modes": list(modes or []),
                    "access": access,
                    "version": version,
                })
                segments.append(item)
            if len(versions) != 1:
                raise PatrolRoadGraphUnavailable("BP02 road segments contain mixed graph versions.")
            return BP02RoadGraphSnapshot(
                release_id=release_id,
                graph_version=next(iter(versions)),
                geography_payload={"network": {"segments": segments}},
            )
        except PatrolRoadGraphUnavailable:
            raise
        except Exception as exc:
            raise PatrolRoadGraphUnavailable("The canonical BP02 road graph could not be read.") from exc

    def read_road_name_index(self) -> tuple[tuple[str, str, str], ...]:
        """Read canonical road names and their linked endpoint node IDs."""
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT release_id,gameplay_release_accepted
                           FROM sw_geo.bp02_release WHERE release_id=%s""",
                        (self.RELEASE_ID,),
                    )
                    releases = cur.fetchall()
                    if len(releases) != 1 or releases[0][1] is not True:
                        raise PatrolRoadGraphUnavailable("Accepted BP02 operational release is missing or ambiguous.")
                    cur.execute(
                        """SELECT r.name,s.from_node_source_id,s.to_node_source_id
                           FROM sw_geo.bp02_segment s
                           JOIN sw_geo.bp02_road r ON r.source_id=s.road_source_id
                           ORDER BY r.name,s.source_id"""
                    )
                    rows = cur.fetchall()
            result = tuple(
                (str(name), str(start), str(end))
                for name, start, end in rows
                if name and start and end
            )
            if not result:
                raise PatrolRoadGraphUnavailable("The accepted BP02 release has no named road junctions.")
            return result
        except PatrolRoadGraphUnavailable:
            raise
        except Exception as exc:
            raise PatrolRoadGraphUnavailable("The accepted BP02 road-name index could not be read.") from exc


class PostgresBP02PatrolRouteFeasibility:
    """Resolve canonical locations and plan every beat leg against BP02 roads."""

    def __init__(
        self,
        graph_reader: PostgresBP02RoadGraphReader,
        access_resolver: PostgresPatrolAccessNodeResolver,
        travel_policy_provider: BP10PatrolTravelPolicyProvider,
        planner: DeterministicPatrolRoutePlanner | None = None,
    ):
        if not isinstance(graph_reader, PostgresBP02RoadGraphReader):
            raise TypeError("graph_reader must be a PostgresBP02RoadGraphReader")
        if not isinstance(access_resolver, PostgresPatrolAccessNodeResolver):
            raise TypeError("access_resolver must be a PostgresPatrolAccessNodeResolver")
        if not isinstance(travel_policy_provider, BP10PatrolTravelPolicyProvider):
            raise TypeError("travel_policy_provider must be a BP10PatrolTravelPolicyProvider")
        self._graphs = graph_reader
        self._access = access_resolver
        self._policy = travel_policy_provider
        self._planner = planner or DeterministicPatrolRoutePlanner()
        self.last_route_evidence: dict[str, Any] = {}

    def __call__(
        self,
        origin_ref: str,
        checkpoint_refs: tuple[str, ...],
        world_tick: int,
        unit_type_code: str,
    ) -> bool:
        self.last_route_evidence = {}
        if not checkpoint_refs:
            return False
        try:
            policy = self._policy.for_unit(unit_type_code, world_tick=world_tick)
            graph = self._graphs.read()
            origin = self._access.resolve_location_node(origin_ref, effective_tick=world_tick)
            checkpoints = tuple(
                self._access.resolve_location_node(ref, effective_tick=world_tick)
                for ref in checkpoint_refs
            )
            edges = build_bp02_road_edges(
                graph.geography_payload,
                mode=policy.mode,
                speed_metres_per_tick=policy.speed_metres_per_tick,
                closed_segment_refs=policy.closed_segment_refs,
                segment_congestion=policy.segment_congestion,
                segment_weather=policy.segment_weather,
            )
            route_refs = []
            route_leg_ticks = []
            total_ticks = 0
            current = origin
            for destination in checkpoints:
                route = self._planner.plan(
                    edges,
                    origin_ref=current,
                    destination_ref=destination,
                    graph_version=graph.graph_version,
                )
                route_refs.extend(route.edge_refs)
                route_leg_ticks.append(route.total_ticks)
                total_ticks += route.total_ticks
                current = destination
            self.last_route_evidence = {
                "feasible": True,
                "release_id": graph.release_id,
                "graph_version": graph.graph_version,
                "policy_ref": policy.policy_ref,
                "policy_version": policy.policy_version,
                "mode": policy.mode,
                "origin_node_ref": origin,
                "destination_node_ref": checkpoints[-1],
                "checkpoint_node_refs": checkpoints,
                "route_edge_refs": tuple(route_refs),
                "route_leg_ticks": tuple(route_leg_ticks),
                "total_ticks": total_ticks,
                "world_tick": world_tick,
            }
            return True
        except (LookupError, PermissionError, ValueError, RuntimeError, PatrolRouteError):
            return False
