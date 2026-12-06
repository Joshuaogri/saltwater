"""Deterministic BP10 route planning over caller-supplied canonical road edges.

The planner stores no geography and invents no coordinates. The host supplies
an authoritative, versioned BP02 road graph snapshot for the requested tick.
"""
from __future__ import annotations

from dataclasses import dataclass
from heapq import heappop, heappush
from typing import Iterable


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
            if edge.congestion_factor < 1 or edge.weather_factor < 1:
                raise PatrolRouteError("congestion and weather factors cannot reduce travel time")
            if not edge.open_for_travel or not edge.capability_tags.issubset(capabilities):
                continue
            cost = int(edge.travel_ticks * edge.congestion_factor * edge.weather_factor + 0.999999)
            if cost > max_edge_ticks:
                continue
            adjacency.setdefault(edge.from_ref, []).append((edge.to_ref, cost, edge.edge_ref))
        if origin_ref == destination_ref:
            return PatrolRoute(origin_ref, destination_ref, (), (origin_ref,), 0, graph_version)
        queue: list[tuple[int, tuple[str, ...], str, tuple[str, ...]]] = [
            (0, (), origin_ref, (origin_ref,))
        ]
        best: dict[str, tuple[int, tuple[str, ...]]] = {origin_ref: (0, ())}
        while queue:
            cost, path_edges, node, path_locations = heappop(queue)
            if best.get(node) != (cost, path_edges):
                continue
            if node == destination_ref:
                return PatrolRoute(origin_ref, destination_ref, path_edges,
                                   path_locations, cost, graph_version)
            for nxt, edge_cost, edge_ref in sorted(adjacency.get(node, ()), key=lambda x: (x[2], x[0])):
                candidate = (cost + edge_cost, path_edges + (edge_ref,))
                if nxt not in best or candidate < best[nxt]:
                    best[nxt] = candidate
                    heappush(queue, (candidate[0], candidate[1], nxt,
                                     path_locations + (nxt,)))
        raise PatrolRouteError("no feasible route exists in the supplied canonical road graph")
