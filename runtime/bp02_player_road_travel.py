"""BP02 player road travel using the BP35/BP37 event stream and shared clock.

No movement table or second clock is created. Journey state is appended to the
existing simulation event log; each completed road segment is part of the
same CLOCK_ADVANCE event that commits its BP37 tick.
"""
from __future__ import annotations

import json
import logging
from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID

from runtime.bp02_player_road_navigation import BP02PlayerRoadNavigation


logger = logging.getLogger(__name__)

MAX_SEGMENTS_PER_COMMAND = 25
JOURNEY_EVENT = "PLAYER_ROAD_JOURNEY_STATE_CHANGED"


class PlayerRoadTravelUnavailable(RuntimeError):
    """The authenticated player cannot safely start or continue road travel."""


@dataclass(frozen=True, slots=True)
class PlayerRoadJourneySnapshot:
    journey_id: UUID
    plan: dict[str, Any]
    state: str
    state_tick: int
    last_movement: dict[str, Any] | None
    movement_tick: int | None


def _json_object(value: Any) -> dict[str, Any]:
    if isinstance(value, dict):
        return value
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (TypeError, ValueError):
            return {}
        return parsed if isinstance(parsed, dict) else {}
    return {}


class PostgresPlayerRoadTravelReader:
    """Read journey and position projections from the existing event ledger."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def latest_position(self, person_id: int) -> tuple[str, int] | None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT m.to_location_ref,m.occurred_tick
                       FROM sw_people.person_movement_event m
                       WHERE m.person_id=%s
                         AND m.source_ref LIKE 'player-road-step:%%'
                       ORDER BY m.occurred_tick DESC,m.movement_id DESC LIMIT 1""",
                    (person_id,),
                )
                row = cur.fetchone()
                if row is not None and row[0]:
                    return str(row[0]), int(row[1])
                cur.execute(
                    """SELECT e.attributes->'player_road_journey'->>'origin_node_ref',
                              e.world_tick
                       FROM sw_core.simulation_event e
                       WHERE e.subject_kind='person' AND e.subject_id=%s
                         AND e.attributes ? 'player_road_journey'
                       ORDER BY e.event_id DESC LIMIT 1""",
                    (person_id,),
                )
                row = cur.fetchone()
        if row is None or not row[0]:
            return None
        return str(row[0]), int(row[1])

    def latest_journey(self, person_id: int) -> PlayerRoadJourneySnapshot | None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT e.correlation_id
                       FROM sw_core.simulation_event e
                       WHERE e.subject_kind='person' AND e.subject_id=%s
                         AND e.attributes ? 'player_road_journey'
                       ORDER BY e.event_id DESC LIMIT 1""",
                    (person_id,),
                )
                row = cur.fetchone()
        if row is None or row[0] is None:
            return None
        return self.journey(person_id, row[0])

    def journey(self, person_id: int, journey_id: UUID) -> PlayerRoadJourneySnapshot | None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT e.attributes->'player_road_journey'
                       FROM sw_core.simulation_event e
                       WHERE e.subject_kind='person' AND e.subject_id=%s
                         AND e.correlation_id=%s
                         AND e.attributes ? 'player_road_journey'
                       ORDER BY e.event_id ASC LIMIT 1""",
                    (person_id, journey_id),
                )
                plan_row = cur.fetchone()
                if plan_row is None:
                    return None
                cur.execute(
                    """SELECT e.attributes->'player_road_journey_state',e.world_tick
                       FROM sw_core.simulation_event e
                       WHERE e.subject_kind='person' AND e.subject_id=%s
                         AND e.correlation_id=%s
                         AND e.attributes ? 'player_road_journey_state'
                       ORDER BY e.event_id DESC LIMIT 1""",
                    (person_id, journey_id),
                )
                state_row = cur.fetchone()
                cur.execute(
                    """SELECT e.attributes->'player_road_movement',e.world_tick
                       FROM sw_core.simulation_event e
                       WHERE e.subject_kind='person' AND e.subject_id=%s
                         AND e.correlation_id=%s
                         AND e.attributes ? 'player_road_movement'
                       ORDER BY e.event_id DESC LIMIT 1""",
                    (person_id, journey_id),
                )
                movement_row = cur.fetchone()

        plan = _json_object(plan_row[0])
        state_payload = _json_object(state_row[0]) if state_row else {}
        movement = _json_object(movement_row[0]) if movement_row else {}
        if not plan:
            return None
        try:
            parsed_id = UUID(str(plan["journey_id"]))
        except (KeyError, TypeError, ValueError):
            return None
        if parsed_id != journey_id:
            return None
        return PlayerRoadJourneySnapshot(
            journey_id=journey_id,
            plan=plan,
            state=str(state_payload.get("state", "active")),
            state_tick=int(state_row[1]) if state_row else 0,
            last_movement=movement or None,
            movement_tick=int(movement_row[1]) if movement_row else None,
        )


class PostgresPlayerRoadTravelService:
    """Move the authenticated player's canonical person along a BP02 route."""

    def __init__(
        self,
        *,
        kernel: Any,
        navigation: BP02PlayerRoadNavigation,
        tick_coordinator: Any,
        reader: PostgresPlayerRoadTravelReader,
        person_id: int,
        actor_ref: str | None = None,
    ):
        if not callable(getattr(kernel, "record", None)) or not callable(getattr(kernel, "status", None)):
            raise TypeError("kernel must provide record() and status()")
        if not callable(getattr(navigation, "plan_route", None)):
            raise TypeError("navigation must provide plan_route()")
        if not callable(getattr(tick_coordinator, "advance_one_tick", None)):
            raise TypeError("tick coordinator must provide advance_one_tick()")
        if not callable(getattr(reader, "latest_position", None)) or not callable(getattr(reader, "journey", None)):
            raise TypeError("reader must provide canonical journey and position reads")
        if type(person_id) is not int or person_id < 1:
            raise ValueError("the authenticated player's canonical person ID is required")
        self.kernel = kernel
        self.navigation = navigation
        self.tick_coordinator = tick_coordinator
        self.reader = reader
        self.person_id = person_id
        self.actor_ref = actor_ref or f"player:person:{person_id}"
        if not isinstance(self.actor_ref, str) or not self.actor_ref.startswith("player:") or len(self.actor_ref) > 120:
            raise ValueError("a trusted authenticated player actor reference is required")

    def start(self, *, mode: str, origin_ref: str, destination_ref: str, journey_id: UUID) -> str:
        if not isinstance(journey_id, UUID):
            raise PlayerRoadTravelUnavailable("A valid journey reference is required.")
        latest = self.reader.latest_journey(self.person_id)
        if latest is not None and latest.journey_id == journey_id:
            if latest.state == "active":
                return self._advance(latest)
            raise PlayerRoadTravelUnavailable(f"That journey is already {latest.state}; use a new journey reference.")
        if latest is not None and latest.state == "active":
            raise PlayerRoadTravelUnavailable(
                "A road journey is already active. Continue it or stop it before starting another."
            )

        effective_tick = self.kernel.status().world_tick
        plan = self.navigation.plan_route(
            mode=mode, origin_ref=origin_ref, destination_ref=destination_ref,
            effective_tick=effective_tick,
        )
        position = self.reader.latest_position(self.person_id)
        if position is not None and position[0] != plan.origin_node_ref:
            raise PlayerRoadTravelUnavailable(
                f"Your current position is {position[0]}. Set Point A to that junction; travel cannot teleport you."
            )

        route_steps = [
            {
                "index": step.index,
                "segment_ref": step.segment_ref,
                "from_node_ref": step.from_node_ref,
                "to_node_ref": step.to_node_ref,
                "road_name": step.road_name,
                "distance_m": step.distance_m,
            }
            for step in plan.steps
        ]
        journey_payload = {
            "journey_id": str(journey_id),
            "mode": mode,
            "origin_node_ref": plan.origin_node_ref,
            "destination_node_ref": plan.destination_node_ref,
            "release_id": plan.release_id,
            "graph_version": plan.graph_version,
            "distance_m": plan.distance_m,
            "steps": route_steps,
        }
        self.kernel.record(
            JOURNEY_EVENT,
            idempotency_key=f"player-road-journey:{journey_id}:started",
            correlation_id=journey_id,
            subject_kind="person",
            subject_id=self.person_id,
            source_ref=f"player-road-journey:{journey_id}",
            attributes={
                "player_road_journey": journey_payload,
                "player_road_journey_state": {
                    "journey_id": str(journey_id),
                    "state": "active",
                    "changed_tick": effective_tick,
                },
            },
        )
        snapshot = self.reader.journey(self.person_id, journey_id)
        if snapshot is None:
            raise PlayerRoadTravelUnavailable("The journey record could not be verified.")
        if not route_steps:
            self._record_state(journey_id, "completed")
            return self._summary(snapshot, state="completed", current_position=plan.origin_node_ref, progress=0,
                                 world_tick=self.kernel.status().world_tick,
                                 note="You are already at the selected destination. No time advanced.")
        return self._advance(snapshot)

    def continue_journey(self, journey_id: UUID) -> str:
        snapshot = self.reader.journey(self.person_id, journey_id)
        if snapshot is None:
            raise PlayerRoadTravelUnavailable("That road journey was not found for your player.")
        if snapshot.state != "active":
            raise PlayerRoadTravelUnavailable(f"That road journey is {snapshot.state}; it cannot be continued.")
        return self._advance(snapshot)

    def stop(self, journey_id: UUID) -> str:
        snapshot = self.reader.journey(self.person_id, journey_id)
        if snapshot is None:
            raise PlayerRoadTravelUnavailable("That road journey was not found for your player.")
        if snapshot.state != "active":
            raise PlayerRoadTravelUnavailable(f"That road journey is already {snapshot.state}.")
        self._record_state(journey_id, "stopped")
        position = self.reader.latest_position(self.person_id)
        current = position[0] if position else snapshot.plan["origin_node_ref"]
        return (
            "ROAD JOURNEY STOPPED\n"
            f"Current position: {current}\n"
            f"World tick: {self.kernel.status().world_tick}\n"
            "Your position remains at the last completed junction; no teleport or extra tick occurred."
        )

    def status(self) -> str:
        position = self.reader.latest_position(self.person_id)
        snapshot = self.reader.latest_journey(self.person_id)
        if snapshot is None:
            return (
                "ROAD TRAVEL STATUS\n"
                f"Current position: {position[0] if position else 'not set'}\n"
                "No road journey has been recorded."
            )
        steps = snapshot.plan.get("steps", [])
        completed = int(snapshot.last_movement.get("step_index", -1)) + 1 if snapshot.last_movement else 0
        current = position[0] if position else snapshot.plan["origin_node_ref"]
        return self._summary(
            snapshot, state=snapshot.state, current_position=current,
            progress=completed, world_tick=self.kernel.status().world_tick, note=None,
        )

    def _advance(self, snapshot: PlayerRoadJourneySnapshot) -> str:
        steps = snapshot.plan.get("steps", [])
        completed = int(snapshot.last_movement.get("step_index", -1)) + 1 if snapshot.last_movement else 0
        current = (
            str(snapshot.last_movement["to_node_ref"])
            if snapshot.last_movement else str(snapshot.plan["origin_node_ref"])
        )
        if snapshot.state != "active":
            raise PlayerRoadTravelUnavailable(f"That road journey is {snapshot.state}; it cannot be continued.")
        if completed > len(steps):
            raise PlayerRoadTravelUnavailable("The stored journey progress is inconsistent with its route.")
        if completed and steps[completed - 1]["to_node_ref"] != current:
            raise PlayerRoadTravelUnavailable("The stored player position does not match the last completed route leg.")

        processed = 0
        note = None
        for step in steps[completed:completed + MAX_SEGMENTS_PER_COMMAND]:
            if step["from_node_ref"] != current:
                raise PlayerRoadTravelUnavailable("The next route leg does not begin at the player's current junction.")
            movement = {
                "journey_id": str(snapshot.journey_id),
                "step_index": int(step["index"]),
                "segment_ref": str(step["segment_ref"]),
                "from_node_ref": str(step["from_node_ref"]),
                "to_node_ref": str(step["to_node_ref"]),
                "road_name": str(step["road_name"]),
                "distance_m": float(step["distance_m"]),
                "mode": str(snapshot.plan["mode"]),
                "release_id": str(snapshot.plan["release_id"]),
                "graph_version": str(snapshot.plan["graph_version"]),
            }
            try:
                self.tick_coordinator.advance_one_tick(
                    idempotency_key=f"player-road-step:{snapshot.journey_id}:{step['index']}",
                    event_metadata={
                        "correlation_id": snapshot.journey_id,
                        "subject_kind": "person",
                        "subject_id": self.person_id,
                        "source_ref": f"player-road-journey:{snapshot.journey_id}",
                        "attributes": {
                            "player_road_movement": movement,
                            "bp03_movement": {
                                "from_location_ref": movement["from_node_ref"],
                                "to_location_ref": movement["to_node_ref"],
                                "movement_kind": "estimated",
                                "travel_mode": "driving" if movement["mode"] == "car" else "walking",
                                "confidence": 0.8,
                                "occurred_tick": self.kernel.status().world_tick + 1,
                                "source_ref": f"player-road-step:{snapshot.journey_id}:{step['index']}",
                                "actor_ref": self.actor_ref,
                                "reason": "Player road travel on the accepted BP02 road graph",
                            },
                        },
                    },
                )
                current = movement["to_node_ref"]
                processed += 1
            except Exception:
                logger.exception(
                    "BP02 road step blocked before commit: journey=%s step=%s segment=%s",
                    snapshot.journey_id, step["index"], step["segment_ref"],
                )
                refreshed = self.reader.journey(self.person_id, snapshot.journey_id)
                last = refreshed.last_movement if refreshed else None
                if last and int(last.get("step_index", -1)) >= int(step["index"]):
                    current = str(last["to_node_ref"])
                    processed += 1
                    note = (
                        f"Road step {step['index']} was committed, but a follow-up operation failed. "
                        "The saved position and clock tick are preserved; the error is in the runtime log."
                    )
                else:
                    note = (
                        f"Road step {step['index']} failed before it was committed. "
                        "The last committed junction and clock tick are preserved; "
                        "the error is in the runtime log."
                    )
                break

        completed = int(snapshot.last_movement.get("step_index", -1)) + 1 if snapshot.last_movement else 0
        latest = self.reader.journey(self.person_id, snapshot.journey_id)
        if latest is not None and latest.last_movement:
            completed = int(latest.last_movement.get("step_index", -1)) + 1
            current = str(latest.last_movement["to_node_ref"])
        if completed >= len(steps) and latest is not None and latest.state == "active":
            self._record_state(snapshot.journey_id, "completed")
            latest = self.reader.journey(self.person_id, snapshot.journey_id) or latest
            state = "completed"
        else:
            state = latest.state if latest is not None else snapshot.state
        if note is None and state == "active" and processed >= MAX_SEGMENTS_PER_COMMAND:
            note = f"Continue with: travel continue {snapshot.journey_id}"
        return self._summary(latest or snapshot, state=state, current_position=current,
                             progress=completed, world_tick=self.kernel.status().world_tick, note=note)

    def _record_state(self, journey_id: UUID, state: str) -> None:
        current_tick = self.kernel.status().world_tick
        self.kernel.record(
            JOURNEY_EVENT,
            idempotency_key=f"player-road-journey:{journey_id}:{state}",
            correlation_id=journey_id,
            subject_kind="person",
            subject_id=self.person_id,
            source_ref=f"player-road-journey:{journey_id}",
            attributes={
                "player_road_journey_state": {
                    "journey_id": str(journey_id),
                    "state": state,
                    "changed_tick": current_tick,
                }
            },
        )

    @staticmethod
    def _summary(snapshot: PlayerRoadJourneySnapshot, *, state: str,
                 current_position: str, progress: int, world_tick: int,
                 note: str | None) -> str:
        steps = snapshot.plan.get("steps", [])
        lines = [
            "ROAD TRAVEL",
            f"Journey: {snapshot.journey_id}",
            f"State: {state}",
            f"Mode: {snapshot.plan.get('mode')}",
            f"Current position: {current_position}",
            f"Destination: {snapshot.plan.get('destination_node_ref')}",
            f"Progress: {progress}/{len(steps)} road segments",
            f"Distance: {float(snapshot.plan.get('distance_m', 0)):g} fictional metres",
            f"BP02 release: {snapshot.plan.get('release_id')}",
            f"Road graph version: {snapshot.plan.get('graph_version')}",
            f"World tick: {world_tick}",
        ]
        if note:
            lines.append(note)
        elif state == "active":
            lines.append(f"Continue with: travel continue {snapshot.journey_id}")
        elif state == "completed":
            lines.append("You have arrived at the selected destination.")
        return "\n".join(lines)
