"""BP42 security incident lifecycle reference model.

The model stores only incident metadata and evidence references. Durable
PostgreSQL persistence, alert ingestion and operational response execution
remain separate adapters.
"""
from __future__ import annotations

from dataclasses import dataclass, replace


class SecurityIncidentError(ValueError):
    pass


CATEGORIES = frozenset({
    "confirmed_compromise", "suspicious_activity", "policy_denial", "routine_failure",
})
SEVERITIES = frozenset({"low", "medium", "high", "critical"})
REVIEW_OUTCOMES = frozenset({"confirmed", "false_positive", "contained_and_recovered"})


def _required(value: str, field: str, limit: int = 200) -> str:
    if not isinstance(value, str) or not value.strip() or len(value) > limit:
        raise SecurityIncidentError(f"{field} is required")
    return value.strip()


def _actor(value: str) -> str:
    actor = _required(value, "actor reference")
    if not actor.startswith(("player:", "npc-director:", "service:")):
        raise SecurityIncidentError("incident actor must be a player, NPC Director or named service")
    return actor


@dataclass(frozen=True, slots=True)
class SecurityIncidentEvent:
    event_id: str
    phase: str
    actor_ref: str
    tick: int
    reason: str
    evidence_ref: str


@dataclass(frozen=True, slots=True)
class SecurityIncident:
    incident_id: str
    category: str
    severity: str
    description: str
    status: str
    events: tuple[SecurityIncidentEvent, ...]


def _append(
    incident: SecurityIncident, *, event_id: str, phase: str,
    actor_ref: str, tick: int, reason: str, evidence_ref: str,
) -> SecurityIncident:
    event_id = _required(event_id, "event ID")
    actor_ref = _actor(actor_ref)
    reason = _required(reason, "reason", 1000)
    evidence_ref = _required(evidence_ref, "evidence reference")
    if type(tick) is not int or tick < 0:
        raise SecurityIncidentError("incident tick must be a non-negative integer")
    last_tick = incident.events[-1].tick
    if tick < last_tick:
        raise SecurityIncidentError("incident event ticks must be monotonic")
    if any(event.event_id == event_id for event in incident.events):
        raise SecurityIncidentError("incident event IDs must be unique")
    event = SecurityIncidentEvent(event_id, phase, actor_ref, tick, reason, evidence_ref)
    return replace(incident, events=incident.events + (event,))


def open_security_incident(
    *, incident_id: str, category: str, severity: str, description: str,
    actor_ref: str, tick: int, event_id: str, reason: str, evidence_ref: str,
) -> SecurityIncident:
    incident_id = _required(incident_id, "incident ID")
    if category not in CATEGORIES:
        raise SecurityIncidentError("unsupported security incident category")
    if severity not in SEVERITIES:
        raise SecurityIncidentError("unsupported security incident severity")
    description = _required(description, "incident description", 1000)
    incident = SecurityIncident(incident_id, category, severity, description, "discovered", ())
    incident = _append(
        incident, event_id=event_id, phase="discovery", actor_ref=actor_ref,
        tick=tick, reason=reason, evidence_ref=evidence_ref,
    )
    return incident


def record_containment(
    incident: SecurityIncident, *, actor_ref: str, tick: int,
    event_id: str, reason: str, evidence_ref: str,
) -> SecurityIncident:
    if incident.status != "discovered":
        raise SecurityIncidentError("containment requires a discovered incident")
    updated = _append(
        incident, event_id=event_id, phase="containment", actor_ref=actor_ref,
        tick=tick, reason=reason, evidence_ref=evidence_ref,
    )
    return replace(updated, status="contained")


def record_recovery(
    incident: SecurityIncident, *, actor_ref: str, tick: int,
    event_id: str, reason: str, evidence_ref: str,
) -> SecurityIncident:
    if incident.status != "contained":
        raise SecurityIncidentError("recovery requires a contained incident")
    updated = _append(
        incident, event_id=event_id, phase="recovery", actor_ref=actor_ref,
        tick=tick, reason=reason, evidence_ref=evidence_ref,
    )
    return replace(updated, status="recovered")


def record_incident_review(
    incident: SecurityIncident, *, reviewer_ref: str, tick: int,
    event_id: str, outcome: str, reason: str, evidence_ref: str,
) -> SecurityIncident:
    if incident.status != "recovered":
        raise SecurityIncidentError("review requires a recovered incident")
    reviewer = _actor(reviewer_ref)
    prior_actors = {event.actor_ref for event in incident.events}
    if reviewer in prior_actors:
        raise SecurityIncidentError("incident reviewer must be independent of prior responders")
    if outcome not in REVIEW_OUTCOMES:
        raise SecurityIncidentError("unsupported incident review outcome")
    updated = _append(
        incident, event_id=event_id, phase="review", actor_ref=reviewer,
        tick=tick, reason=f"{outcome}: {_required(reason, 'review reason', 1000)}",
        evidence_ref=evidence_ref,
    )
    return replace(updated, status="reviewed")
