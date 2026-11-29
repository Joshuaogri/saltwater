"""Recipient-specific field redaction at the authoritative read boundary.

Call this after record-level authorization and before data enters a response,
cache, queue, export, map, notification, or other recipient-visible surface.
Unknown fields are omitted by default. Authorized values are deep-copied so a
recipient cannot mutate nested objects retained by the source record.
"""
from __future__ import annotations

from copy import deepcopy
from dataclasses import dataclass
from typing import Mapping, Any

from runtime.security import AuthorizationService


@dataclass(frozen=True, slots=True)
class FieldAccessRule:
    """Authorization request required before one top-level field is disclosed."""

    action: str = "read_field"
    purpose: str | None = None
    resource_suffix: str | None = None

    def __post_init__(self) -> None:
        if not isinstance(self.action, str) or not self.action.strip():
            raise ValueError("field access action is required")
        if self.purpose is not None and (
            not isinstance(self.purpose, str) or not self.purpose.strip()
        ):
            raise ValueError("field access purpose must be non-empty when supplied")
        if self.resource_suffix is not None and (
            not isinstance(self.resource_suffix, str)
            or not self.resource_suffix.strip()
            or self.resource_suffix.startswith("/")
            or "\\" in self.resource_suffix
            or any(part in {"", ".", ".."} for part in self.resource_suffix.split("/"))
        ):
            raise ValueError("field resource suffix must be a safe relative path")


def redact_record(
    record: Mapping[str, Any],
    *,
    credential: str,
    resource: str,
    purpose: str,
    authorization: AuthorizationService,
    field_rules: Mapping[str, FieldAccessRule],
    now=None,
) -> dict[str, Any]:
    """Return only explicitly configured and authorized top-level fields.

    The record-level read must already have been authorized by the owning
    service. Each configured field receives an independent authorization
    decision and audit event. Unknown fields are omitted, not copied through.
    The request purpose is the default; a field rule may explicitly override it.
    """
    if not isinstance(record, Mapping):
        raise TypeError("record must be a mapping")
    if not isinstance(field_rules, Mapping):
        raise TypeError("field_rules must be a mapping")
    if not isinstance(credential, str) or not credential:
        return {}
    if not isinstance(resource, str) or not resource.strip():
        return {}
    if not isinstance(purpose, str) or not purpose.strip():
        return {}

    result: dict[str, Any] = {}
    for field_name, rule in field_rules.items():
        if not isinstance(field_name, str) or not field_name.strip():
            continue
        if not isinstance(rule, FieldAccessRule) or field_name not in record:
            continue
        field_resource = (
            f"{resource}/{rule.resource_suffix}"
            if rule.resource_suffix is not None
            else f"{resource}/field/{field_name}"
        )
        decision = authorization.decide(
            credential,
            action=rule.action,
            resource=field_resource,
            purpose=rule.purpose if rule.purpose is not None else purpose,
            now=now,
        )
        if decision.allowed:
            result[field_name] = deepcopy(record[field_name])
    return result
