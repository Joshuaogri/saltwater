"""Read-only PostgreSQL adapter for BP12 incident location history."""
from __future__ import annotations

from typing import Any, Callable


class PostgresIncidentLocationHistoryReader:
    """Read event-backed incident location chronology without duplicating records."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    def read(self, incident_id: int) -> list[dict]:
        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("A positive incident ID is required.")
        try:
            with self._connect() as conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT * FROM sw_incident.incident_location_history(%s)",
                        (incident_id,),
                    )
                    columns = [item.name if hasattr(item, "name") else item[0]
                               for item in cur.description]
                    rows = cur.fetchall()
            return [dict(zip(columns, row, strict=True)) for row in rows]
        except ValueError:
            raise
        except Exception as exc:
            raise RuntimeError("Incident location history is unavailable.") from exc


_LOCATION_HISTORY_FIELDS = (
    "incident_location_id", "incident_id", "location_role", "location_type",
    "spatial_id", "location_ref", "raw_description", "confidence",
    "effective_tick", "source_event_id", "source_ref", "event_occurred_at",
    "event_source_ref",
)
_LOCATION_EVENT_ATTRIBUTE_FIELDS = (
    "location_role", "location_type", "location_ref", "spatial_id",
    "confidence", "authority_ref", "source_ref", "address_source_ref",
)


class PostgresAuthorisedIncidentLocationHistoryReader:
    """Officer-authorised, field-redacted boundary for BP12 location chronology."""

    def __init__(self, reader: Any, authorization: Any, principal_id: Any,
                 *, purpose: str = "police_workflow"):
        from uuid import UUID
        from runtime.security import AuthorizationService
        if not callable(getattr(reader, "read", None)):
            raise TypeError("reader must provide read")
        if not isinstance(authorization, AuthorizationService):
            raise TypeError("authorization must be an AuthorizationService")
        if not isinstance(principal_id, UUID):
            raise TypeError("principal_id must be a UUID")
        if purpose != "police_workflow":
            raise ValueError("incident location history purpose must be police_workflow")
        self._reader = reader
        self._authorization = authorization
        self._principal_id = principal_id
        self._purpose = purpose

    def read(self, credential: str, incident_id: int) -> list[dict]:
        from runtime.security import PrincipalKind
        from runtime.redaction import FieldAccessRule, redact_record

        if type(incident_id) is not int or incident_id < 1:
            raise ValueError("A positive incident ID is required.")
        decision = self._authorization.decide(
            credential,
            action="bp12.incident.location_history.read",
            resource=f"incident:{incident_id}/location_history",
            purpose=self._purpose,
            expected_principal_id=self._principal_id,
            expected_principal_kind=PrincipalKind.OFFICER,
        )
        if not decision.allowed:
            raise PermissionError("Access denied.")

        rows = self._reader.read(incident_id)
        result = []
        for row in rows:
            if not isinstance(row, dict):
                raise ValueError("Incident location history contains an invalid row.")
            if row.get("incident_id") != incident_id:
                raise ValueError("Incident location history contains a conflicting incident identity.")
            location_id = row.get("incident_location_id")
            if type(location_id) is not int or location_id < 1:
                raise ValueError("Incident location history identity is invalid.")
            resource = f"incident:{incident_id}/location:{location_id}"
            rules = {
                name: FieldAccessRule(action="bp12.incident.location_history.read_field")
                for name in _LOCATION_HISTORY_FIELDS
            }
            visible = redact_record(
                row, credential=credential, resource=resource,
                purpose=self._purpose, authorization=self._authorization,
                field_rules=rules,
            )
            attributes = row.get("event_attributes")
            if not isinstance(attributes, dict):
                raise ValueError("Incident location event attributes are invalid.")
            attribute_rules = {
                name: FieldAccessRule(
                    action="bp12.incident.location_history.read_field",
                    resource_suffix=f"attribute/{name}",
                )
                for name in _LOCATION_EVENT_ATTRIBUTE_FIELDS
            }
            visible_attributes = redact_record(
                attributes, credential=credential, resource=resource,
                purpose=self._purpose, authorization=self._authorization,
                field_rules=attribute_rules,
            )
            if visible_attributes:
                visible["event_attributes"] = visible_attributes
            result.append(visible)
        return result
