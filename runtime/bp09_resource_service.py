"""BP09 officer-facing police resource readiness and inventory reads."""
from __future__ import annotations

from typing import Any, Callable
from uuid import UUID

from runtime.security import AuthorizationService, PrincipalKind
from runtime.redaction import FieldAccessRule, redact_record


_READINESS_FIELDS = (
    "unit_id", "resources_ready", "requirement_count", "satisfied_requirements",
)
_INVENTORY_FIELDS = (
    "resource_model_id", "model_name", "minimum_quantity",
    "allocated_quantity", "serviceable_quantity",
)


def _field_rules(fields: tuple[str, ...]) -> dict[str, FieldAccessRule]:
    return {
        field: FieldAccessRule(action="bp09.resources.read_field")
        for field in fields
    }


_READINESS_FIELD_RULES = _field_rules(_READINESS_FIELDS)
_INVENTORY_FIELD_RULES = _field_rules(_INVENTORY_FIELDS)


class ResourceServiceError(RuntimeError):
    """Police resource data could not be read."""


class PostgresResourceReadinessService:
    """Read-only unit resource view; never allocates or changes asset state."""

    def __init__(
        self,
        connect: Callable[[], Any],
        authorization: AuthorizationService,
        principal_id: UUID,
        *,
        purpose: str = "police_workflow",
    ):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("resource service purpose must be police_workflow")
        self._connect = connect
        self._authorization = authorization
        self._principal_id = principal_id
        self._purpose = purpose

    @staticmethod
    def _unit_id(unit_id: str) -> str:
        if not isinstance(unit_id, str) or not unit_id or len(unit_id) > 120:
            raise ValueError("A valid unit ID is required.")
        return unit_id

    def _require(self, credential: str, unit_id: str) -> None:
        decision = self._authorization.decide(
            credential,
            action="bp09.resources.unit.read",
            resource=f"police-resources:unit:{unit_id}",
            purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")

    def unit_readiness(self, credential: str, unit_id: str) -> dict:
        """Return requirement counts and whether mandatory resources are ready."""
        unit_id = self._unit_id(unit_id)
        self._require(credential, unit_id)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT unit_id, resources_ready, requirement_count,
                               satisfied_requirements
                        FROM sw_police.unit_resource_readiness_projection
                        WHERE unit_id=%s
                        """,
                        (unit_id,),
                    )
                    row = cur.fetchone()
            if row is None:
                raise LookupError("Unit resource readiness was not found.")
            keys = ("unit_id", "resources_ready", "requirement_count",
                    "satisfied_requirements")
            record = dict(zip(keys, row, strict=True))
            return redact_record(
                record,
                credential=credential,
                resource=f"police-resources:unit:{unit_id}",
                purpose=self._purpose,
                authorization=self._authorization,
                field_rules=_READINESS_FIELD_RULES,
            )
        except (PermissionError, LookupError):
            raise
        except Exception as exc:
            raise ResourceServiceError("Unit resource readiness is unavailable.") from exc

    def unit_inventory(self, credential: str, unit_id: str) -> list[dict]:
        """Return per-model required, allocated and serviceable quantities."""
        unit_id = self._unit_id(unit_id)
        self._require(credential, unit_id)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """
                        SELECT resource_model_id, model_name, minimum_quantity,
                               allocated_quantity, serviceable_quantity
                        FROM sw_police.unit_resource_inventory
                        WHERE unit_id=%s
                        ORDER BY model_name, resource_model_id
                        """,
                        (unit_id,),
                    )
                    rows = cur.fetchall()
            keys = ("resource_model_id", "model_name", "minimum_quantity",
                    "allocated_quantity", "serviceable_quantity")
            records = [dict(zip(keys, row, strict=True)) for row in rows]
            return [
                redact_record(
                    record,
                    credential=credential,
                    resource=(
                        f"police-resources:unit:{unit_id}/"
                        f"model:{record['resource_model_id']}"
                    ),
                    purpose=self._purpose,
                    authorization=self._authorization,
                    field_rules=_INVENTORY_FIELD_RULES,
                )
                for record in records
            ]
        except PermissionError:
            raise
        except Exception as exc:
            raise ResourceServiceError("Unit resource inventory is unavailable.") from exc


class PostgresPlayerResourceReadService:
    """Read-only BP09 projections for players with explicit BP42 grants.

    This adapter has no writer methods and never reads base allocation or asset
    tables directly. The caller must apply BP42 unit and field-level decisions.
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted connection factory")
        self._connect = connect

    @staticmethod
    def _unit_id(unit_id: str) -> str:
        import re
        if (not isinstance(unit_id, str)
                or re.fullmatch(r"[A-Z0-9][A-Z0-9_-]{0,119}", unit_id) is None):
            raise ValueError("A canonical unit ID is required.")
        return unit_id

    def unit_readiness(self, unit_id: str) -> dict:
        unit_id = self._unit_id(unit_id)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT unit_id, resources_ready, requirement_count,
                                  satisfied_requirements
                           FROM sw_police.unit_resource_readiness_projection
                           WHERE unit_id=%s""",
                        (unit_id,),
                    )
                    row = cur.fetchone()
            if row is None:
                raise LookupError("Unit resource readiness was not found.")
            return dict(zip(
                ("unit_id", "resources_ready", "requirement_count",
                 "satisfied_requirements"), row, strict=True
            ))
        except (LookupError, ValueError):
            raise
        except Exception as exc:
            raise ResourceServiceError("Unit resource readiness is unavailable.") from exc

    def unit_inventory(self, unit_id: str) -> list[dict]:
        unit_id = self._unit_id(unit_id)
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        """SELECT resource_model_id, model_name, minimum_quantity,
                                  allocated_quantity, serviceable_quantity
                           FROM sw_police.unit_resource_inventory
                           WHERE unit_id=%s
                           ORDER BY model_name, resource_model_id""",
                        (unit_id,),
                    )
                    rows = cur.fetchall()
            return [
                dict(zip(
                    ("resource_model_id", "model_name", "minimum_quantity",
                     "allocated_quantity", "serviceable_quantity"),
                    row, strict=True
                ))
                for row in rows
            ]
        except ValueError:
            raise
        except Exception as exc:
            raise ResourceServiceError("Unit resource inventory is unavailable.") from exc
