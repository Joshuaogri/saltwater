"""BP22 durable crime-scene adapter over the BP38 canonical record store.

BP22 owns scene lifecycle and payload semantics. BP38 owns append-only versions;
BP42 authorises every record lookup, read, create and correction.
"""
from __future__ import annotations

from dataclasses import asdict
from hashlib import sha256
import json
from typing import Any

from runtime.bp22_crime_scenes import (
    Scene, SceneEvent, SceneAccess, SearchArea, SceneNote,
    SceneBoundary, SceneHazard, SearchActivity, SceneRecoveryLink,
)


class BP22StoreError(ValueError):
    """Invalid or inaccessible durable BP22 crime-scene record."""


class PostgresBP22CrimeSceneStore:
    OWNER_DOMAIN = "investigations"
    RECORD_TYPE = "crime_scene.record"

    def __init__(self, record_store):
        required = ("create_record", "correct_record", "find_by_reference",
                    "list_records", "get_record")
        if any(not callable(getattr(record_store, name, None)) for name in required):
            raise BP22StoreError("BP38 record store does not support BP22 persistence")
        self._records = record_store

    @staticmethod
    def _reference(scene_id: str) -> str:
        if not isinstance(scene_id, str) or not scene_id.strip():
            raise BP22StoreError("scene_id is required")
        digest = sha256(scene_id.strip().encode("utf-8")).hexdigest()[:32]
        return f"bp22:scene:{digest}"

    @staticmethod
    def _decode(payload: dict[str, Any]) -> Scene:
        try:
            return Scene(
                scene_id=payload["scene_id"],
                scene_type=payload["scene_type"],
                location_ref=payload["location_ref"],
                case_refs=tuple(payload.get("case_refs", ())),
                incident_refs=tuple(payload.get("incident_refs", ())),
                authority_ref=payload["authority_ref"],
                purpose=payload["purpose"],
                status=payload["status"],
                created_tick=payload["created_tick"],
                access_log=tuple(SceneAccess(**value) for value in payload.get("access_log", ())),
                search_areas=tuple(SearchArea(**value) for value in payload.get("search_areas", ())),
                notes=tuple(SceneNote(**value) for value in payload.get("notes", ())),
                boundaries=tuple(
                    SceneBoundary(**{**value, "access_point_refs": tuple(value.get("access_point_refs", ()))})
                    for value in payload.get("boundaries", ())
                ),
                hazards=tuple(SceneHazard(**value) for value in payload.get("hazards", ())),
                search_activities=tuple(
                    SearchActivity(**{**value, "person_refs": tuple(value.get("person_refs", ()))})
                    for value in payload.get("search_activities", ())
                ),
                recovery_links=tuple(SceneRecoveryLink(**value) for value in payload.get("recovery_links", ())),
                recovery_refs=tuple(payload.get("recovery_refs", ())),
                events=tuple(SceneEvent(**value) for value in payload.get("events", ())),
            )
        except (KeyError, TypeError, ValueError) as exc:
            raise BP22StoreError("stored BP22 crime-scene record is invalid") from exc

    @staticmethod
    def _tick(scene: Scene) -> int:
        if not isinstance(scene, Scene):
            raise BP22StoreError("a valid BP22 Scene is required")
        return max([scene.created_tick, *(event.tick for event in scene.events)])

    def save_scene(self, scene: Scene, *, actor_ref: str) -> Scene:
        if not isinstance(scene, Scene):
            raise BP22StoreError("a valid BP22 Scene is required")
        reference = self._reference(scene.scene_id)
        payload = json.loads(json.dumps(asdict(scene), ensure_ascii=False, sort_keys=True))
        tick = self._tick(scene)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            self._records.create_record(
                owner_domain=self.OWNER_DOMAIN,
                record_type=self.RECORD_TYPE,
                schema_version=1,
                payload=payload,
                references=(reference,),
                source_ref=reference,
                actor_ref="player",
                authorization_actor_ref=actor_ref,
                recorded_tick=tick,
                idempotency_key=f"bp22:create:scene:{sha256(scene.scene_id.encode()).hexdigest()[:24]}",
            )
            return scene
        latest = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        if latest.payload() == payload:
            return scene
        self._records.correct_record(
            latest.record_id,
            payload=payload,
            references=(reference,),
            source_ref=reference,
            actor_ref="player",
            authorization_actor_ref=actor_ref,
            recorded_tick=tick,
            reason=f"BP22 scene {scene.scene_id} progression",
            idempotency_key=(
                f"bp22:save:scene:{sha256(scene.scene_id.encode()).hexdigest()[:20]}:"
                f"{latest.version + 1}"
            ),
        )
        return scene

    def get_scene(self, scene_id: str, *, actor_ref: str) -> Scene | None:
        reference = self._reference(scene_id)
        matches = self._records.find_by_reference(reference, actor_ref=actor_ref)
        if not matches:
            return None
        record = self._records.get_record(matches[-1].record_id, actor_ref=actor_ref)
        scene = self._decode(record.payload())
        if scene.scene_id != scene_id:
            raise BP22StoreError("stored BP22 scene identity does not match its reference")
        return scene

    def list_scenes(self, *, actor_ref: str) -> tuple[Scene, ...]:
        rows = self._records.list_records(
            self.OWNER_DOMAIN, self.RECORD_TYPE, actor_ref=actor_ref
        )
        scenes = tuple(self._decode(row.payload()) for row in rows)
        if len({scene.scene_id for scene in scenes}) != len(scenes):
            raise BP22StoreError("duplicate BP22 scene identities are present")
        return tuple(sorted(scenes, key=lambda scene: (scene.created_tick, scene.scene_id)))

def validate_bp22_checkpoint_records(connect, checkpoint_report: dict) -> dict:
    """Read-only BP22 owner check against the BP38 digest captured by BP39."""
    if not callable(connect) or not isinstance(checkpoint_report, dict):
        raise BP22StoreError("BP22 checkpoint validation requires a connector and BP39 report")
    checkpoint_id = checkpoint_report.get("checkpoint_id")
    if not isinstance(checkpoint_id, str) or not checkpoint_id.strip():
        raise BP22StoreError("BP39 checkpoint identity is missing")
    conn = connect()
    try:
        with conn:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT record_count,content_digest "
                    "FROM sw_runtime.checkpoint_domain_record_manifest "
                    "WHERE checkpoint_id=%s AND owner_domain=%s AND record_type=%s",
                    (checkpoint_id, PostgresBP22CrimeSceneStore.OWNER_DOMAIN,
                     PostgresBP22CrimeSceneStore.RECORD_TYPE),
                )
                captured = cur.fetchone()
                expected_count = int(captured[0]) if captured is not None else 0
                expected_digest = captured[1] if captured is not None else "d41d8cd98f00b204e9800998ecf8427e"
                cur.execute(
                    """
                    SELECT count(*)::bigint,
                           md5(COALESCE(string_agg(
                             r.record_id::text || ':' || r.content_digest || ':' ||
                             r.version::text || ':' || r.recorded_tick::text || ':' ||
                             COALESCE(r.supersedes_record_id::text,''),
                             '|' ORDER BY r.record_id
                           ),'')),
                           count(*) FILTER (WHERE NOT EXISTS (
                             SELECT 1 FROM sw_core.canonical_record_event e
                             WHERE e.record_id=r.record_id
                               AND e.event_type=CASE WHEN r.supersedes_record_id IS NULL
                                                     THEN 'RECORD_CREATED' ELSE 'RECORD_CORRECTED' END
                               AND e.idempotency_key=r.idempotency_key
                               AND e.actor_ref=r.actor_ref
                               AND e.recorded_tick=r.recorded_tick
                           )),
                           count(*) FILTER (WHERE
                             (SELECT count(*) FROM sw_core.canonical_record_event e
                              WHERE e.record_id=r.record_id)<>1
                           ),
                           count(*) FILTER (WHERE
                             (r.version=1 AND r.supersedes_record_id IS NOT NULL)
                             OR (r.version>1 AND (
                               r.supersedes_record_id IS NULL OR NOT EXISTS (
                                 SELECT 1 FROM sw_core.canonical_record parent
                                 WHERE parent.record_id=r.supersedes_record_id
                                   AND parent.owner_domain=r.owner_domain
                                   AND parent.record_type=r.record_type
                                   AND parent.version=r.version-1
                                   AND parent.recorded_tick<r.recorded_tick
                               )
                             ))
                           )
                    FROM sw_core.canonical_record r
                    WHERE r.owner_domain=%s AND r.record_type=%s
                    """,
                    (PostgresBP22CrimeSceneStore.OWNER_DOMAIN,
                     PostgresBP22CrimeSceneStore.RECORD_TYPE),
                )
                actual_count, actual_digest, missing_event, duplicate_events, broken_chain = cur.fetchone()
        passed = (
            actual_count == expected_count and actual_digest == expected_digest
            and missing_event == 0 and duplicate_events == 0 and broken_chain == 0
        )
        return {
            "status": "pass" if passed else "fail",
            "checkpoint_record_count": expected_count,
            "current_record_count": actual_count,
            "checkpoint_digest_matches": actual_digest == expected_digest,
            "records_without_matching_event": missing_event,
            "records_with_non_single_event_history": duplicate_events,
            "broken_version_links": broken_chain,
        }
    finally:
        conn.close()

