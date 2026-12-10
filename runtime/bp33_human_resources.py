"""BP33 compact HR administration for fictional Saltwater; reference-only IDs, no I/O."""
from dataclasses import dataclass, replace


class HRError(ValueError):
    pass


def _required(value, name):
    if not isinstance(value, str) or not value.strip():
        raise HRError(f"{name} is required")
    return value.strip()


def _actor(value):
    value = _required(value, "actor_ref")
    if value == "player" or (value.startswith("npc-director:") and value[13:].strip()):
        return value
    raise PermissionError("HR actions must be attributed to the player or NPC Director")


@dataclass(frozen=True, slots=True)
class HREvent:
    event_id: str
    kind: str
    actor_ref: str
    tick: int
    reason: str


@dataclass(frozen=True, slots=True)
class LeaveRecord:
    leave_ref: str
    employment_ref: str
    category: str
    status: str
    start_tick: int
    end_tick: int
    authority_ref: str
    policy_ref: str
    cancelled_tick: int | None
    events: tuple[HREvent, ...]


@dataclass(frozen=True, slots=True)
class AttendanceRecord:
    attendance_ref: str
    employment_ref: str
    shift_ref: str
    status: str
    verification: str
    actual_start_tick: int | None
    actual_end_tick: int | None
    events: tuple[HREvent, ...]


def _event(events, event_id, kind, actor_ref, tick, reason):
    eid, actor, why = _required(event_id, "event_id"), _actor(actor_ref), _required(reason, "reason")
    if type(tick) is not int or tick < 0 or (events and tick < events[-1].tick):
        raise HRError("tick must be non-negative and monotonic")
    if any(e.event_id == eid for e in events):
        raise HRError("event ID already exists")
    return events + (HREvent(eid, kind, actor, tick, why),)


def decide_leave(*, leave_ref, employment_ref, category, decision,
                 start_tick, end_tick, authority_ref, policy_ref,
                 actor_ref, tick, event_id, reason):
    categories = {"annual", "personal", "training", "public_service", "other"}
    if category not in categories or decision not in {"APPROVED", "DECLINED"}:
        raise HRError("invalid leave category or decision")
    if type(start_tick) is not int or type(end_tick) is not int or start_tick < 0 or end_tick <= start_tick:
        raise HRError("leave interval must be a valid half-open tick interval")
    record = LeaveRecord(_required(leave_ref, "leave_ref"),
        _required(employment_ref, "employment_ref"), category, decision,
        start_tick, end_tick, _required(authority_ref, "authority_ref"),
        _required(policy_ref, "policy_ref"), None, ())
    ev = _event((), event_id, "LEAVE_" + decision, actor_ref, tick, reason)
    return replace(record, events=ev)


def cancel_leave(record, *, authority_ref, actor_ref, tick, event_id, reason):
    if record.status != "APPROVED" or record.cancelled_tick is not None:
        raise HRError("only approved, active leave can be cancelled")
    _required(authority_ref, "authority_ref")
    if tick >= record.end_tick:
        raise HRError("leave has already ended")
    ev = _event(record.events, event_id, "LEAVE_CANCELLED", actor_ref, tick, reason)
    return replace(record, cancelled_tick=tick, events=ev)


def leave_is_active(record, *, tick):
    if type(tick) is not int or tick < 0:
        raise HRError("tick must be non-negative")
    return (record.status == "APPROVED" and record.cancelled_tick is None
        and record.start_tick <= tick < record.end_tick)


def record_attendance(*, attendance_ref, employment_ref, shift_ref, status,
                      verification, actual_start_tick=None, actual_end_tick=None,
                      actor_ref, tick, event_id, reason):
    statuses = {"present", "late", "early_departure", "absent", "excused", "unverified"}
    verifications = {"reported", "verified", "disputed", "unverified"}
    if status not in statuses or verification not in verifications:
        raise HRError("invalid attendance or verification status")
    if (actual_start_tick is None) != (actual_end_tick is None):
        raise HRError("actual start and end must be supplied together")
    if actual_start_tick is not None:
        if type(actual_start_tick) is not int or type(actual_end_tick) is not int or actual_start_tick < 0 or actual_end_tick < actual_start_tick:
            raise HRError("invalid actual attendance interval")
    if status in {"present", "late", "early_departure"} and actual_start_tick is None:
        raise HRError("worked attendance requires actual start and end ticks")
    record = AttendanceRecord(_required(attendance_ref, "attendance_ref"),
        _required(employment_ref, "employment_ref"), _required(shift_ref, "shift_ref"),
        status, verification, actual_start_tick, actual_end_tick, ())
    ev = _event((), event_id, "ACTUAL_ATTENDANCE_RECORDED", actor_ref, tick, reason)
    return replace(record, events=ev)


def attendance_available_for_payroll(record):
    """BP34 may consume verified records; BP33 never calculates or posts pay."""
    return record.verification == "verified"



class BP33AccessError(PermissionError):
    """HR record disclosure was denied."""


def prepare_hr_output(policy, *, actor, record,
                      action: str, purpose: str,
                      fields: tuple[str, ...]) -> dict:
    """Project BP33 leave/attendance records through BP42 record/source/field checks."""
    from dataclasses import asdict
    from runtime.bp42_game_access import (
        GameAccessError, GameAccessPolicy, GameActor,
    )
    if not isinstance(policy, GameAccessPolicy) or not isinstance(actor, GameActor):
        raise BP33AccessError("canonical BP42 policy and actor are required")
    if not isinstance(record, (LeaveRecord, AttendanceRecord)):
        raise BP33AccessError("a canonical BP33 HR record is required")
    if action not in {"read", "export"}:
        raise BP33AccessError("unsupported HR output action")
    if not isinstance(purpose, str) or not purpose.strip():
        raise BP33AccessError("a declared HR access purpose is required")
    if not isinstance(fields, tuple) or not fields or len(set(fields)) != len(fields):
        raise BP33AccessError("an explicit unique field projection is required")
    record_ref = record.leave_ref if isinstance(record, LeaveRecord) else record.attendance_ref
    record_type = "leave" if isinstance(record, LeaveRecord) else "attendance"
    sources = [record.employment_ref]
    if isinstance(record, LeaveRecord):
        sources.extend((record.authority_ref, record.policy_ref))
    else:
        sources.append(record.shift_ref)
    payload = asdict(record)
    if any(name not in payload for name in fields):
        raise BP33AccessError("requested HR field is not part of the record")
    try:
        policy.require(actor, action=action,
                       resource=f"hr:{record_type}:{record_ref}", purpose=purpose)
        policy.require_sources(
            actor, tuple(sources), action="read", purpose=f"{purpose}:source",
        )
        return policy.filter_fields(
            actor, {name: payload[name] for name in fields},
            action="hr.read_field",
            resource=f"hr:{record_type}:{record_ref}", purpose=purpose,
        )
    except GameAccessError as exc:
        raise BP33AccessError("BP42 denied HR record disclosure") from exc
