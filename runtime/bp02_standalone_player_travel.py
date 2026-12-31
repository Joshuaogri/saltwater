"""BP02 road travel for a standalone player who has not joined the police.

Player movement is persisted in the existing BP35 simulation event stream.
No canonical person, personnel record, career episode, or second clock is
created. Each completed road segment advances the shared runtime clock once.
"""
from __future__ import annotations

import json
from dataclasses import dataclass
from typing import Any, Callable
from uuid import UUID

from runtime.bp02_player_road_travel import (
    JOURNEY_EVENT,
    MAX_SEGMENTS_PER_COMMAND,
    PlayerRoadTravelUnavailable,
)


def _object(value: Any) -> dict[str, Any]:
    if isinstance(value, dict):
        return value
    if isinstance(value, str):
        try:
            parsed = json.loads(value)
        except (TypeError, ValueError):
            return {}
        return parsed if isinstance(parsed, dict) else {}
    return {}


@dataclass(frozen=True, slots=True)
class StandaloneJourneySnapshot:
    journey_id: UUID
    plan: dict[str, Any]
    state: str
    state_tick: int
    last_movement: dict[str, Any] | None
    movement_tick: int | None


class PostgresStandaloneRoadTravelReader:
    """Read only the current player's journey events from the shared event log."""

    def __init__(self, connect: Callable[[], Any], player_record_id: int):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        if type(player_record_id) is not int or player_record_id < 1:
            raise ValueError("a positive standalone player record ID is required")
        self._connect = connect
        self.player_record_id = player_record_id

    def latest_position(self) -> tuple[str, int] | None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT attributes->'player_road_movement'->>'to_node_ref',
                              world_tick
                       FROM sw_core.simulation_event
                       WHERE subject_kind='player' AND subject_id=%s
                         AND attributes ? 'player_road_movement'
                       ORDER BY event_id DESC LIMIT 1""",
                    (self.player_record_id,),
                )
                row = cur.fetchone()
        if row is None or not row[0]:
            return None
        return str(row[0]), int(row[1])

    def latest_journey(self) -> StandaloneJourneySnapshot | None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT correlation_id
                       FROM sw_core.simulation_event
                       WHERE subject_kind='player' AND subject_id=%s
                         AND attributes ? 'player_road_journey'
                       ORDER BY event_id DESC LIMIT 1""",
                    (self.player_record_id,),
                )
                row = cur.fetchone()
        if row is None or row[0] is None:
            return None
        return self.journey(row[0])

    def journey(self, journey_id: UUID) -> StandaloneJourneySnapshot | None:
        with self._connect() as conn:
            with conn.cursor() as cur:
                cur.execute(
                    """SELECT attributes->'player_road_journey'
                       FROM sw_core.simulation_event
                       WHERE subject_kind='player' AND subject_id=%s
                         AND correlation_id=%s
                         AND attributes ? 'player_road_journey'
                       ORDER BY event_id ASC LIMIT 1""",
                    (self.player_record_id, journey_id),
                )
                plan_row = cur.fetchone()
                if plan_row is None:
                    return None
                cur.execute(
                    """SELECT attributes->'player_road_journey_state',world_tick
                       FROM sw_core.simulation_event
                       WHERE subject_kind='player' AND subject_id=%s
                         AND correlation_id=%s
                         AND attributes ? 'player_road_journey_state'
                       ORDER BY event_id DESC LIMIT 1""",
                    (self.player_record_id, journey_id),
                )
                state_row = cur.fetchone()
                cur.execute(
                    """SELECT attributes->'player_road_movement',world_tick
                       FROM sw_core.simulation_event
                       WHERE subject_kind='player' AND subject_id=%s
                         AND correlation_id=%s
                         AND attributes ? 'player_road_movement'
                       ORDER BY event_id DESC LIMIT 1""",
                    (self.player_record_id, journey_id),
                )
                movement_row = cur.fetchone()

        plan = _object(plan_row[0])
        state_payload = _object(state_row[0]) if state_row else {}
        movement = _object(movement_row[0]) if movement_row else {}
        try:
            stored_id = UUID(str(plan["journey_id"]))
        except (KeyError, TypeError, ValueError):
            return None
        if stored_id != journey_id:
            return None
        return StandaloneJourneySnapshot(
            journey_id=journey_id,
            plan=plan,
            state=str(state_payload.get("state", "active")),
            state_tick=int(state_row[1]) if state_row else 0,
            last_movement=movement or None,
            movement_tick=int(movement_row[1]) if movement_row else None,
        )


class PostgresStandalonePlayerRoadTravelService:
    """Move a standalone player over BP02 without inventing a person identity."""

    def __init__(
        self,
        *,
        kernel: Any,
        navigation: Any,
        reader: PostgresStandaloneRoadTravelReader,
        player_record_id: int,
        player_id: str,
    ):
        if not callable(getattr(kernel, "record", None)) or not callable(getattr(kernel, "advance_tick", None)):
            raise TypeError("kernel must provide record() and advance_tick()")
        if not callable(getattr(navigation, "plan_route", None)):
            raise TypeError("navigation must provide plan_route()")
        if not all(callable(getattr(reader, name, None)) for name in ("latest_position","latest_journey","journey")):
            raise TypeError("reader must provide latest_position(), latest_journey() and journey()")
        if type(player_record_id) is not int or player_record_id < 1:
            raise ValueError("a positive standalone player record ID is required")
        if not isinstance(player_id, str) or not player_id.strip() or len(player_id) > 80:
            raise ValueError("a bounded player ID is required")
        self.kernel = kernel
        self.navigation = navigation
        self.reader = reader
        self.player_record_id = player_record_id
        self.player_id = player_id

    def start(self, *, mode: str, origin_ref: str, destination_ref: str, journey_id: UUID) -> str:
        if not isinstance(journey_id, UUID):
            raise PlayerRoadTravelUnavailable("A valid journey reference is required.")
        latest = self.reader.latest_journey()
        if latest is not None and latest.journey_id == journey_id:
            if latest.state == "active":
                return self._advance(latest)
            raise PlayerRoadTravelUnavailable(
                f"That journey is already {latest.state}; use a new journey reference."
            )
        if latest is not None and latest.state == "active":
            raise PlayerRoadTravelUnavailable(
                "A road journey is already active. Continue it or stop it before starting another."
            )

        tick = self.kernel.status().world_tick
        plan = self.navigation.plan_route(
            mode=mode, origin_ref=origin_ref, destination_ref=destination_ref,
            effective_tick=tick,
        )
        position = self.reader.latest_position()
        if position is not None and position[0] != plan.origin_node_ref:
            raise PlayerRoadTravelUnavailable(
                f"Your current position is {position[0]}. Set Point A to that junction; travel cannot teleport you."
            )

        steps = [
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
        payload = {
            "journey_id": str(journey_id),
            "player_id": self.player_id,
            "mode": mode,
            "origin_node_ref": plan.origin_node_ref,
            "destination_node_ref": plan.destination_node_ref,
            "release_id": plan.release_id,
            "graph_version": plan.graph_version,
            "distance_m": plan.distance_m,
            "steps": steps,
        }
        self.kernel.record(
            JOURNEY_EVENT,
            idempotency_key=f"player-road-journey:{journey_id}:started",
            correlation_id=journey_id,
            subject_kind="player",
            subject_id=self.player_record_id,
            source_ref=f"player-road-journey:{journey_id}",
            attributes={
                "player_road_journey": payload,
                "player_road_journey_state": {
                    "journey_id": str(journey_id),
                    "state": "active",
                    "changed_tick": tick,
                },
            },
        )
        snapshot = self.reader.journey(journey_id)
        if snapshot is None:
            raise PlayerRoadTravelUnavailable("The journey record could not be verified.")
        if not steps:
            self._record_state(journey_id, "completed")
            return self._summary(snapshot, "completed", plan.origin_node_ref, 0,
                                 "You are already at the selected destination. No time advanced.")
        return self._advance(snapshot)

    def continue_journey(self, journey_id: UUID) -> str:
        snapshot = self.reader.journey(journey_id)
        if snapshot is None:
            raise PlayerRoadTravelUnavailable("That road journey was not found for your player.")
        if snapshot.state != "active":
            raise PlayerRoadTravelUnavailable(f"That road journey is {snapshot.state}; it cannot be continued.")
        return self._advance(snapshot)

    def stop(self, journey_id: UUID) -> str:
        snapshot = self.reader.journey(journey_id)
        if snapshot is None:
            raise PlayerRoadTravelUnavailable("That road journey was not found for your player.")
        if snapshot.state != "active":
            raise PlayerRoadTravelUnavailable(f"That road journey is already {snapshot.state}.")
        self._record_state(journey_id, "stopped")
        position = self.reader.latest_position()
        current = position[0] if position else snapshot.plan["origin_node_ref"]
        return (
            "ROAD JOURNEY STOPPED\n"
            f"Current position: {current}\n"
            f"World tick: {self.kernel.status().world_tick}\n"
            "Your position remains at the last completed junction; no teleport or extra tick occurred."
        )

    def status(self) -> str:
        position = self.reader.latest_position()
        snapshot = self.reader.latest_journey()
        if snapshot is None:
            return (
                "ROAD TRAVEL STATUS\n"
                f"Current position: {position[0] if position else 'not set'}\n"
                "No road journey has been recorded."
            )
        completed = int(snapshot.last_movement.get("step_index", -1)) + 1 if snapshot.last_movement else 0
        current = position[0] if position else snapshot.plan["origin_node_ref"]
        return self._summary(snapshot, snapshot.state, current, completed, None)

    def _record_state(self, journey_id: UUID, state: str) -> None:
        self.kernel.record(
            JOURNEY_EVENT,
            idempotency_key=f"player-road-journey:{journey_id}:state:{state}",
            correlation_id=journey_id,
            subject_kind="player",
            subject_id=self.player_record_id,
            source_ref=f"player-road-journey:{journey_id}",
            attributes={
                "player_road_journey_state": {
                    "journey_id": str(journey_id),
                    "state": state,
                    "changed_tick": self.kernel.status().world_tick,
                }
            },
        )

    def _advance(self, snapshot: StandaloneJourneySnapshot) -> str:
        steps = snapshot.plan.get("steps", [])
        completed = int(snapshot.last_movement.get("step_index", -1)) + 1 if snapshot.last_movement else 0
        current = (
            str(snapshot.last_movement["to_node_ref"])
            if snapshot.last_movement else str(snapshot.plan["origin_node_ref"])
        )
        if snapshot.state != "active" or completed > len(steps):
            raise PlayerRoadTravelUnavailable("The stored road journey state is inconsistent.")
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
                self.kernel.advance_tick(
                    idempotency_key=f"player-road-step:{snapshot.journey_id}:{step['index']}",
                    correlation_id=snapshot.journey_id,
                    subject_kind="player",
                    subject_id=self.player_record_id,
                    source_ref=f"player-road-journey:{snapshot.journey_id}",
                    attributes={"player_road_movement": movement},
                )
                current = movement["to_node_ref"]
            except Exception:
                refreshed = self.reader.journey(snapshot.journey_id)
                last = refreshed.last_movement if refreshed else None
                if last and int(last.get("step_index", -1)) >= int(step["index"]):
                    current = str(last["to_node_ref"])
                else:
                    note = (
                        f"Road step {step['index']} could not be confirmed. "
                        "The last committed junction and its clock tick have been preserved; "
                        "the underlying error is recorded in the runtime log."
                    )
                    latest = refreshed or snapshot
                    count = int(last.get("step_index", -1)) + 1 if last else completed
                    return self._summary(latest, latest.state, current, count, note)
        latest = self.reader.journey(snapshot.journey_id)
        if latest is None:
            raise PlayerRoadTravelUnavailable("The journey state could not be verified after movement.")
        completed = int(latest.last_movement.get("step_index", -1)) + 1 if latest.last_movement else 0
        current = str(latest.last_movement["to_node_ref"]) if latest.last_movement else latest.plan["origin_node_ref"]
        if completed >= len(steps) and latest.state == "active":
            self._record_state(snapshot.journey_id, "completed")
            latest = self.reader.journey(snapshot.journey_id) or latest
        return self._summary(latest, latest.state, current, completed, None)

    def _summary(self, snapshot, state, current, completed, note):
        steps = snapshot.plan.get("steps", [])
        total = len(steps)
        distance = sum(float(step.get("distance_m", 0)) for step in steps[:completed])
        lines = [
            "ROAD JOURNEY " + state.upper(),
            f"Mode: {snapshot.plan.get('mode')}",
            f"Current position: {current}",
            f"Destination: {snapshot.plan.get('destination_node_ref')}",
            f"Progress: {completed}/{total} road segments",
            f"Distance travelled: {distance:g} m / {float(snapshot.plan.get('distance_m', 0)):g} m",
            f"World tick: {self.kernel.status().world_tick}",
            "Player identity: standalone; no police person or career is assigned.",
        ]
        if note:
            lines.append(note)
        return "\n".join(lines)
