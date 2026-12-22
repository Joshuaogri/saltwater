"""Read-only player route previews over the accepted BP02 road graph.

This service reuses BP02's canonical graph and BP10's deterministic graph
algorithm, but does not use patrol travel speeds, tick costs, dispatch state,
or movement executors. It never advances simulation time.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Any

from runtime.bp10_patrol_route_policy import PostgresBP02RoadGraphReader
from runtime.bp10_access_node_connector import PostgresPatrolAccessNodeResolver
from runtime.bp10_patrol_routing import (
    DeterministicPatrolRoutePlanner,
    PatrolRouteError,
    build_bp02_road_edges,
)


class PlayerRoadNavigationUnavailable(RuntimeError):
    """A safe player route preview cannot be produced from canonical data."""


@dataclass(frozen=True, slots=True)
class PlayerRoadRouteStep:
    index: int
    segment_ref: str
    from_node_ref: str
    to_node_ref: str
    road_name: str
    distance_m: float


@dataclass(frozen=True, slots=True)
class PlayerRoadRoutePlan:
    mode: str
    origin_node_ref: str
    destination_node_ref: str
    release_id: str
    graph_version: str
    distance_m: float
    steps: tuple[PlayerRoadRouteStep, ...]


class BP02PlayerRoadNavigation:
    """Plan a read-only route between exact BP02 node/access-point references."""

    _MODES = {
        "car": "motor_vehicle",
        "walk": "pedestrian",
    }

    def __init__(
        self,
        graph_reader: Any,
        access_resolver: Any,
        planner: DeterministicPatrolRoutePlanner | None = None,
    ) -> None:
        if not callable(getattr(graph_reader, "read", None)):
            raise TypeError("graph_reader must provide read()")
        if not callable(getattr(access_resolver, "resolve_location_node", None)):
            raise TypeError("access_resolver must provide resolve_location_node()")
        self._graphs = graph_reader
        self._access = access_resolver
        self._planner = planner or DeterministicPatrolRoutePlanner()

    @classmethod
    def postgres(cls, connect):
        """Compose read-only PostgreSQL adapters without connecting at startup."""
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        return cls(
            PostgresBP02RoadGraphReader(connect),
            PostgresPatrolAccessNodeResolver(connect),
        )

    def find_road_nodes(self, query: str) -> str:
        """Resolve an atlas road label to its exact canonical road junction IDs."""
        if not isinstance(query, str) or len(query.strip()) < 2 or len(query) > 120:
            raise PlayerRoadNavigationUnavailable("Enter a road name from the accepted city atlas.")
        try:
            graph = self._graphs.read()
            roads = {}
            if callable(getattr(self._graphs, "read_road_name_index", None)):
                rows = self._graphs.read_road_name_index()
                for name, start, end in rows:
                    roads.setdefault(name.strip(), set()).update((str(start), str(end)))
            else:
                segments = graph.geography_payload.get("network", {}).get("segments", [])
                for segment in segments:
                    name = segment.get("road_name")
                    if not isinstance(name, str) or not name.strip():
                        continue
                    roads.setdefault(name.strip(), set()).update((
                        str(segment.get("from_node_id", "")),
                        str(segment.get("to_node_id", "")),
                    ))
            q = query.strip().casefold()
            exact = [name for name in roads if name.casefold() == q]
            matches = exact or [name for name in roads if q in name.casefold()]
            if not matches:
                raise PlayerRoadNavigationUnavailable(
                    "No accepted BP02 road name matches that atlas label."
                )
            if len(matches) != 1:
                names = sorted(matches)
                raise PlayerRoadNavigationUnavailable(
                    "That road label is ambiguous. Choose one exact name: " + "; ".join(names[:10])
                )
            name = matches[0]
            nodes = sorted(node for node in roads[name] if node)
            if not nodes:
                raise PlayerRoadNavigationUnavailable("The selected road has no canonical junction nodes.")
            lines = [
                "BP02 ROAD LOCATION CHOICES",
                f"Road: {name}",
                f"Road graph version: {graph.graph_version}",
                "Choose a canonical junction node for each route endpoint:",
            ]
            lines.extend(f"{index}. {node} | {name} junction" for index, node in enumerate(nodes, 1))
            lines.append("These are exact BP02 graph nodes, not inferred property entrances.")
            return "\n".join(lines)
        except PlayerRoadNavigationUnavailable:
            raise
        except Exception as exc:
            raise PlayerRoadNavigationUnavailable(
                "The accepted BP02 road-name index is unavailable."
            ) from exc

    def plan_route(
        self,
        *,
        mode: str,
        origin_ref: str,
        destination_ref: str,
        effective_tick: int,
    ) -> "PlayerRoadRoutePlan":
        """Return structured canonical route legs without mutating game state."""
        if mode not in self._MODES:
            raise PlayerRoadNavigationUnavailable("Choose car or walk for route planning.")
        for value, label in (
            (origin_ref, "origin"),
            (destination_ref, "destination"),
        ):
            if not isinstance(value, str) or not value.strip() or len(value) > 160:
                raise PlayerRoadNavigationUnavailable(
                    f"Enter an exact canonical BP02 {label} node or approved access-point ID."
                )
        if type(effective_tick) is not int or effective_tick < 0:
            raise PlayerRoadNavigationUnavailable("The current simulation tick is unavailable.")

        try:
            graph = self._graphs.read()
            origin_node = self._access.resolve_location_node(
                origin_ref.strip(), effective_tick=effective_tick
            )
            destination_node = self._access.resolve_location_node(
                destination_ref.strip(), effective_tick=effective_tick
            )
            network = graph.geography_payload.get("network")
            segments = network.get("segments") if isinstance(network, dict) else None
            if not isinstance(segments, list) or not segments:
                raise PlayerRoadNavigationUnavailable(
                    "The accepted BP02 road graph has no usable road segments."
                )

            # One planner cost unit represents approximately one fictional metre.
            # This is solely a route-selection weight, not a speed, tick or ETA.
            edges = build_bp02_road_edges(
                graph.geography_payload,
                mode=self._MODES[mode],
                speed_metres_per_tick=1.0,
            )
            route = self._planner.plan(
                edges,
                origin_ref=origin_node,
                destination_ref=destination_node,
                graph_version=graph.graph_version,
            )
            segment_by_id = {str(item["id"]): item for item in segments}
            steps = []
            total_distance = 0.0
            for index, edge_ref in enumerate(route.edge_refs):
                segment_ref = edge_ref[:-8] if edge_ref.endswith(":reverse") else edge_ref
                segment = segment_by_id.get(segment_ref)
                if segment is None:
                    raise PlayerRoadNavigationUnavailable(
                        "The route references a road segment absent from the accepted graph."
                    )
                length = float(segment["length_m"])
                if length <= 0:
                    raise PlayerRoadNavigationUnavailable(
                        "A route segment has an invalid recorded length."
                    )
                total_distance += length
                record = segment.get("record") or {}
                label = (
                    record.get("road_name")
                    or record.get("name")
                    or segment.get("road_name")
                    or segment_ref
                )
                steps.append(PlayerRoadRouteStep(
                    index=index,
                    segment_ref=segment_ref,
                    from_node_ref=str(route.location_refs[index]),
                    to_node_ref=str(route.location_refs[index + 1]),
                    road_name=str(label),
                    distance_m=length,
                ))
            return PlayerRoadRoutePlan(
                mode=mode,
                origin_node_ref=str(origin_node),
                destination_node_ref=str(destination_node),
                release_id=str(graph.release_id),
                graph_version=str(graph.graph_version),
                distance_m=total_distance,
                steps=tuple(steps),
            )
        except PlayerRoadNavigationUnavailable:
            raise
        except PatrolRouteError as exc:
            if "no feasible route" in str(exc).casefold():
                raise PlayerRoadNavigationUnavailable(
                    "No feasible route exists between those endpoints for the selected mode."
                ) from exc
            raise PlayerRoadNavigationUnavailable(
                "The accepted BP02 road graph could not produce a safe route preview."
            ) from exc
        except Exception as exc:
            raise PlayerRoadNavigationUnavailable(
                "The accepted BP02 graph or approved endpoint mapping is unavailable. "
                "No route was guessed."
            ) from exc

    def preview(
        self,
        *,
        mode: str,
        origin_ref: str,
        destination_ref: str,
        effective_tick: int,
    ) -> str:
        """Return directions and provenance; do not mutate game state or time."""
        plan = self.plan_route(
            mode=mode,
            origin_ref=origin_ref,
            destination_ref=destination_ref,
            effective_tick=effective_tick,
        )
        lines = [
            "READ-ONLY ROAD ROUTE PREVIEW",
            f"Mode: {plan.mode}",
            f"Origin node: {plan.origin_node_ref}",
            f"Destination node: {plan.destination_node_ref}",
            f"Distance: {plan.distance_m:g} fictional metres",
            f"BP02 release: {plan.release_id}",
            f"Road graph version: {plan.graph_version}",
            "Route legs:",
        ]
        if plan.steps:
            lines.extend(
                f"{step.index + 1}. {step.road_name} [{step.segment_ref}] — "
                f"{step.from_node_ref} → {step.to_node_ref} — {step.distance_m:g} m"
                for step in plan.steps[:30]
            )
            if len(plan.steps) > 30:
                lines.append(f"… {len(plan.steps) - 30} additional legs omitted from this preview.")
        else:
            lines.append("Origin and destination resolve to the same road node; no road leg is required.")
        lines.extend((
            "No vehicle or pedestrian movement was started.",
            "No simulation time advanced. No traffic, live closure or ETA was inferred.",
        ))
        return "\n".join(lines)
