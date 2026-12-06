"""Deterministic BP10 route planning over caller-supplied canonical road edges.

The planner stores no geography and invents no coordinates. The host supplies
an authoritative, versioned BP02 road graph snapshot for the requested tick.
"""
from __future__ import annotations

from dataclasses import dataclass
from heapq import heappop, heappush
from math import isfinite
from typing import Iterable, Mapping


class PatrolRouteError(ValueError):
    """A patrol route cannot be planned safely from the supplied graph."""


@dataclass(frozen=True, slots=True)
class RoadEdge:
    edge_ref: str
    from_ref: str
    to_ref: str
    travel_ticks: int
    open_for_travel: bool = True
    congestion_factor: float = 1.0
    weather_factor: float = 1.0
    capability_tags: frozenset[str] = frozenset()


@dataclass(frozen=True, slots=True)
class PatrolRoute:
    origin_ref: str
    destination_ref: str
    edge_refs: tuple[str, ...]
    location_refs: tuple[str, ...]
    total_ticks: int
    graph_version: str
    edge_travel_ticks: tuple[int, ...]


def build_bp02_road_edges(
    geography_payload: Mapping[str, object],
    *,
    mode: str,
    speed_metres_per_tick: float,
    closed_segment_refs: Iterable[str] = (),
    segment_congestion: Mapping[str, float] | None = None,
    segment_weather: Mapping[str, float] | None = None,
) -> tuple[RoadEdge, ...]:
    """Translate the released BP02 network into a tick-cost graph snapshot.

    Speed and live closures/congestion/weather are explicit simulation inputs;
    no real-world traffic or travel-time claim is inferred from geometry.
    """
    if not isinstance(geography_payload, Mapping):
        raise PatrolRouteError("BP02 geography payload must be a mapping")
    network = geography_payload.get("network")
    if not isinstance(network, Mapping) or not isinstance(network.get("segments"), list):
        raise PatrolRouteError("BP02 road network segments are unavailable")
    if mode not in {"motor_vehicle", "pedestrian", "cycle", "emergency"}:
        raise PatrolRouteError("unsupported patrol travel mode")
    if not isinstance(speed_metres_per_tick, (int, float)) or not isfinite(speed_metres_per_tick) or speed_metres_per_tick <= 0:
        raise PatrolRouteError("speed_metres_per_tick must be positive")
    closed = frozenset(closed_segment_refs)
    congestion = segment_congestion or {}
    weather = segment_weather or {}
    output = []
    for segment in network["segments"]:
        if not isinstance(segment, Mapping):
            raise PatrolRouteError("BP02 segment record is malformed")
        segment_id = segment.get("id")
        start, end = segment.get("from_node_id"), segment.get("to_node_id")
        length = segment.get("length_m")
        modes = segment.get("modes")
        if (not all(isinstance(v, str) and v.strip() for v in (segment_id, start, end))
            or type(length) not in (int, float) or length <= 0
            or not isinstance(modes, list)):
            raise PatrolRouteError("BP02 segment identity, length or mode list is invalid")
        if mode not in modes:
            continue
        access = segment.get("access", "public")
        if access not in {"public", "emergency_only"}:
            continue
        if access == "emergency_only" and mode != "emergency":
            continue
        direction = segment.get("direction", "both")
        ticks = max(1, int((length / speed_metres_per_tick) + 0.999999))
        congestion_factor = congestion.get(segment_id, 1.0)
        weather_factor = weather.get(segment_id, 1.0)
        if direction in {"both", "bidirectional"}:
            output.append(RoadEdge(segment_id, start, end, ticks,
                segment_id not in closed, congestion_factor, weather_factor))
            output.append(RoadEdge(segment_id + ":reverse", end, start, ticks,
                segment_id not in closed, congestion_factor, weather_factor))
        elif direction in {"forward", "one_way_forward"}:
            output.append(RoadEdge(segment_id, start, end, ticks,
                segment_id not in closed, congestion_factor, weather_factor))
        elif direction in {"reverse", "one_way_reverse"}:
            output.append(RoadEdge(segment_id, end, start, ticks,
                segment_id not in closed, congestion_factor, weather_factor))
        else:
            raise PatrolRouteError(f"unsupported BP02 road direction: {direction}")
    return tuple(output)


class DeterministicPatrolRoutePlanner:
    """Find a stable least-cost route; equal-cost ties resolve lexically."""

    def plan(
        self,
        edges: Iterable[RoadEdge],
        *,
        origin_ref: str,
        destination_ref: str,
        graph_version: str,
        available_capabilities: Iterable[str] = (),
        max_edge_ticks: int = 10000,
    ) -> PatrolRoute:
        for value, label in ((origin_ref, "origin_ref"), (destination_ref, "destination_ref"),
                             (graph_version, "graph_version")):
            if not isinstance(value, str) or not value.strip():
                raise PatrolRouteError(f"{label} is required")
        if type(max_edge_ticks) is not int or max_edge_ticks < 1:
            raise PatrolRouteError("max_edge_ticks must be positive")
        capabilities = frozenset(available_capabilities)
        adjacency: dict[str, list[tuple[str, int, str]]] = {}
        seen_edges: set[str] = set()
        for edge in edges:
            if not isinstance(edge, RoadEdge):
                raise PatrolRouteError("road graph must contain RoadEdge records")
            if not all(isinstance(v, str) and v.strip() for v in
                       (edge.edge_ref, edge.from_ref, edge.to_ref)):
                raise PatrolRouteError("road edge references must be non-empty")
            if edge.edge_ref in seen_edges:
                raise PatrolRouteError("road edge references must be unique")
            seen_edges.add(edge.edge_ref)
            if type(edge.travel_ticks) is not int or edge.travel_ticks < 1:
                raise PatrolRouteError("road travel_ticks must be a positive integer")
            if type(edge.open_for_travel) is not bool:
                raise PatrolRouteError("open_for_travel must be boolean")
            if (not isinstance(edge.congestion_factor, (int, float)) or not isfinite(edge.congestion_factor)\n                or not isinstance(edge.weather_factor, (int, float)) or not isfinite(edge.weather_factor)\n                or edge.congestion_factor < 1 or edge.weather_factor < 1):
                raise PatrolRouteError("congestion and weather factors cannot reduce travel time")
            if not edge.open_for_travel or not edge.capability_tags.issubset(capabilities):
                continue
            cost = int(edge.travel_ticks * edge.congestion_factor * edge.weather_factor + 0.999999)
            if cost > max_edge_ticks:
                continue
            adjacency.setdefault(edge.from_ref, []).append((edge.to_ref, cost, edge.edge_ref))
        if origin_ref == destination_ref:
            return PatrolRoute(origin_ref, destination_ref, (), (origin_ref,), 0, graph_version, ())
        queue: list[tuple[int, tuple[str, ...], str, tuple[str, ...], tuple[int, ...]]] = [
            (0, (), origin_ref, (origin_ref,), ())
        ]
        best: dict[str, tuple[int, tuple[str, ...]]] = {origin_ref: (0, ())}
        while queue:
            cost, path_edges, node, path_locations, path_costs = heappop(queue)
            if best.get(node) != (cost, path_edges):
                continue
            if node == destination_ref:
                return PatrolRoute(origin_ref, destination_ref, path_edges,
                                   path_locations, cost, graph_version, path_costs)
            for nxt, edge_cost, edge_ref in sorted(adjacency.get(node, ()), key=lambda x: (x[2], x[0])):
                candidate = (cost + edge_cost, path_edges + (edge_ref,))
                if nxt not in best or candidate < best[nxt]:
                    best[nxt] = candidate
                    heappush(queue, (candidate[0], candidate[1], nxt,
                                     path_locations + (nxt,), path_costs + (edge_cost,)))
        raise PatrolRouteError("no feasible route exists in the supplied canonical road graph")


@dataclass(frozen=True, slots=True)
class PatrolRouteLeg:
    edge_ref: str
    from_location_ref: str
    to_location_ref: str
    departure_tick: int
    arrival_tick: int


def next_patrol_route_leg(
    route: PatrolRoute,
    *,
    completed_edge_count: int,
    current_location_ref: str,
    current_tick: int,
) -> PatrolRouteLeg | None:
    """Return exactly the next feasible movement leg; never skip intermediate nodes."""
    if not isinstance(route, PatrolRoute):
        raise PatrolRouteError("route must be a PatrolRoute")
    if type(completed_edge_count) is not int or not 0 <= completed_edge_count <= len(route.edge_refs):
        raise PatrolRouteError("completed_edge_count is outside the route")
    if type(current_tick) is not int or current_tick < 0:
        raise PatrolRouteError("current_tick must be non-negative")
    if current_location_ref != route.location_refs[completed_edge_count]:
        raise PatrolRouteError("current location does not match route progress")
    if completed_edge_count == len(route.edge_refs):
        return None
    travel_ticks = route.edge_travel_ticks[completed_edge_count]
    if type(travel_ticks) is not int or travel_ticks < 1:
        raise PatrolRouteError("route leg has invalid travel duration")
    return PatrolRouteLeg(
        route.edge_refs[completed_edge_count],
        route.location_refs[completed_edge_count],
        route.location_refs[completed_edge_count + 1],
        current_tick,
        current_tick + travel_ticks,
    )
