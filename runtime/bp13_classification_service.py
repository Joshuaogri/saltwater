"""Durable BP13 classification service for the Saltwater single-player game.

The service accepts explicit category codes only. It never classifies narrative
text, reads BP14 hidden occurrence truth, or decides guilt.
"""
from __future__ import annotations

from typing import Any, Callable

from runtime.bp13_crime_classification import (
    CRIME_CATEGORIES, NON_CRIME_CATEGORIES, classify,
)
from runtime.bp42_game_access import (
    GameAccessPolicy, GameActor, GameActorKind, GameGrant,
    InMemoryGameAccessAudit, is_hidden_truth_resource,
)


def bp13_classification_access_policy() -> GameAccessPolicy:
    """Default-deny policy for the one player and NPC Director."""
    return GameAccessPolicy((
        GameGrant(GameActorKind.PLAYER, "read", "crime_classification:*",
                  "review_classification"),
        GameGrant(GameActorKind.PLAYER, "write", "crime_classification:*",
                  "classify_incident"),
        GameGrant(GameActorKind.NPC_DIRECTOR, "write", "crime_classification:*",
                  "npc_classification"),
        GameGrant(GameActorKind.NPC_DIRECTOR, "read", "crime_classification:*",
                  "npc_classification"),
    ), InMemoryGameAccessAudit(), "saltwater-bp13-classification-v1")


class BP13ClassificationServiceError(RuntimeError):
    """A BP13 classification operation could not be completed."""


class PostgresBP13ClassificationService:
    """Append-only BP13 classification persistence over BP12 incident references."""

    def __init__(self, connect: Callable[[], Any],
                 access_policy: GameAccessPolicy | None = None):
        if not callable(connect):
            raise TypeError("trusted PostgreSQL connection factory required")
        self._connect = connect
        self._policy = access_policy or bp13_classification_access_policy()

    def bind_access_policy(self, access_policy: GameAccessPolicy) -> None:
        """Bind the trusted shared BP42 policy before the service is used."""
        if not isinstance(access_policy, GameAccessPolicy):
            raise TypeError("a trusted GameAccessPolicy is required")
        self._policy = access_policy

    @staticmethod
    def catalogue() -> dict[str, Any]:
        """Return native Saltwater selectable categories and families."""
        from runtime.bp13_game_crime_hierarchy import (
            game_crime_hierarchy, game_crime_hierarchy_summary,
        )
        return {
            "crime_categories": [
                {"code": code, "label": item["label"],
                 "offence_concept_code": item["offence_concept_code"]}
                for code, item in CRIME_CATEGORIES.items()
            ],
            "non_crime_categories": [
                {"code": code, "label": item["label"]}
                for code, item in NON_CRIME_CATEGORIES.items()
            ],
            "families": game_crime_hierarchy(),
            "summary": {
                **game_crime_hierarchy_summary(),
                "gameplay_families": game_crime_hierarchy_summary()["families"],
            },
        }

    @staticmethod
    def _validate_source(source_type: str, source_ref: str,
                         incident_id: int | None) -> None:
        if source_type not in {"incident", "occurrence", "other"}:
            raise ValueError("unsupported BP13 source type")
        if not isinstance(source_ref, str) or not source_ref.strip():
            raise ValueError("a canonical source reference is required")
        if is_hidden_truth_resource("source:" + source_ref):
            raise PermissionError("BP14 hidden occurrence truth is not a classification source")
        if source_type == "incident":
            if type(incident_id) is not int or incident_id < 1:
                raise ValueError("a canonical BP12 incident ID is required")
            if source_ref not in {f"incident:{incident_id}"}:
                raise ValueError("incident source reference must match its BP12 identity")
        elif incident_id is not None:
            raise ValueError("non-incident classification cannot carry a BP12 incident ID")

    def record_player_incident(
        self, *, decision_ref: str, incident_id: int,
        category_code: str | None, family_code: str | None = None,
        status: str = "PROVISIONAL", reason: str, effective_tick: int,
        supersedes_decision_ref: str | None = None,
    ) -> dict[str, Any]:
        """Record the player's reviewed classification for one BP12 incident."""
        actor = GameActor("player:single-player", GameActorKind.PLAYER)
        self._policy.require(actor, action="write",
            resource=f"crime_classification:incident:{incident_id}",
            purpose="classify_incident")
        return self._record(
            decision_ref=decision_ref, source_type="incident",
            source_ref=f"incident:{incident_id}", incident_id=incident_id,
            category_code=category_code, family_code=family_code,
            status=status, actor_ref="player", reason=reason, effective_tick=effective_tick,
            supersedes_decision_ref=supersedes_decision_ref,
        )

    def record_npc_decision(
        self, *, decision_ref: str, actor_ref: str, source_type: str,
        source_ref: str, category_code: str | None, family_code: str | None = None,
        status: str = "PROVISIONAL", reason: str,
        effective_tick: int, incident_id: int | None = None,
        supersedes_decision_ref: str | None = None,
    ) -> dict[str, Any]:
        """Record an explicit NPC Director decision; no truth/narrative input accepted."""
        actor = GameActor(actor_ref, GameActorKind.NPC_DIRECTOR)
        self._policy.require(actor, action="write",
            resource=f"crime_classification:{source_type}:{source_ref}",
            purpose="npc_classification")
        return self._record(
            decision_ref=decision_ref, source_type=source_type,
            source_ref=source_ref, incident_id=incident_id,
            category_code=category_code, family_code=family_code,
            status=status, actor_ref=actor_ref, reason=reason, effective_tick=effective_tick,
            supersedes_decision_ref=supersedes_decision_ref,
        )

    def _record(self, *, decision_ref: str, source_type: str,
                source_ref: str, incident_id: int | None,
                category_code: str | None, family_code: str | None,
                status: str, actor_ref: str, reason: str, effective_tick: int,
                supersedes_decision_ref: str | None) -> dict[str, Any]:
        self._validate_source(source_type, source_ref, incident_id)
        if type(effective_tick) is not int or effective_tick < 0:
            raise ValueError("effective game tick must be non-negative")
        decision = classify(
            decision_id=decision_ref, source_ref=source_ref,
            actor_ref=actor_ref, reason=reason, category_code=category_code,
            status=status, supersedes_decision_id=supersedes_decision_ref,
        )
        if family_code is not None:
            if category_code is None:
                raise ValueError("a gameplay family requires a crime category")
            from runtime.bp13_game_crime_hierarchy import crime_families_for_category
            if family_code not in {item["code"] for item in crime_families_for_category(category_code)}:
                raise ValueError("gameplay family does not belong to the selected crime category")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT * FROM sw_crime.record_classification(
                            %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s
                        )""",
                        (decision_ref, source_type, source_ref, incident_id,
                         category_code, family_code, status, actor_ref, reason,
                         effective_tick, supersedes_decision_ref),
                    )
                    row = cur.fetchone()
                    if row is None or len(row) < 12:
                        raise BP13ClassificationServiceError(
                            "Classification writer returned no durable decision."
                        )
                    conn.commit()
            return {
                "decision_ref": decision.decision_id,
                "source_ref": decision.source_ref,
                "category_code": decision.category_code,
                "family_code": family_code,
                "category_label": decision.category_label,
                "classification_kind": decision.kind,
                "status": decision.status,
                "actor_ref": decision.actor_ref,
                "reason": decision.reason,
                "effective_tick": effective_tick,
                "supersedes_decision_ref": supersedes_decision_ref,
                "decision_id": row[0],
            }
        except (ValueError, PermissionError):
            raise
        except BP13ClassificationServiceError:
            raise
        except Exception as exc:
            raise BP13ClassificationServiceError(
                "Classification decision was not committed."
            ) from exc

    def get_decision(self, decision_ref: str) -> dict[str, Any] | None:
        """Read one decision by its stable idempotency reference."""
        if not isinstance(decision_ref, str) or not decision_ref.strip():
            raise ValueError("decision reference is required")
        actor = GameActor("npc-director:main", GameActorKind.NPC_DIRECTOR)
        self._policy.require(actor, action="read",
            resource=f"crime_classification:decision:{decision_ref}",
            purpose="npc_classification")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT decision_ref,source_type,source_ref,incident_id,
                                  category_code,family_code,status,actor_ref,reason,effective_tick
                           FROM sw_crime.classification_history WHERE decision_ref=%s""",
                        (decision_ref,),
                    )
                    row = cur.fetchone()
            if row is None:
                return None
            keys = ("decision_ref","source_type","source_ref","incident_id",
                    "category_code","family_code","status","actor_ref","reason","effective_tick")
            return dict(zip(keys, row))
        except ValueError:
            raise
        except Exception as exc:
            raise BP13ClassificationServiceError("Classification decision lookup is unavailable.") from exc

    def incident_history(self, incident_id: int, *, player_review: bool = True) -> list[dict[str, Any]]:
        """Read the immutable classification history for one canonical incident."""
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("a positive BP12 incident ID is required")
        if player_review:
            actor = GameActor("player:single-player", GameActorKind.PLAYER)
            self._policy.require(actor, action="read",
                resource=f"crime_classification:incident:{incident_id}",
                purpose="review_classification")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT decision_ref,category_code,family_code,category_label,family_label,
                                  classification_kind,status,actor_ref,reason,
                                  effective_tick,supersedes_decision_id,decision_id
                           FROM sw_crime.classification_history
                           WHERE source_type='incident' AND incident_id=%s
                           ORDER BY decision_id""",
                        (incident_id,),
                    )
                    rows = cur.fetchall()
            keys = ("decision_ref","category_code","family_code","category_label","family_label",
                    "classification_kind","status","actor_ref","reason",
                    "effective_tick","supersedes_decision_id","decision_id")
            return [dict(zip(keys, row)) for row in rows]
        except (ValueError, PermissionError):
            raise
        except Exception as exc:
            raise BP13ClassificationServiceError(
                "Classification history is unavailable."
            ) from exc
