"""Configurable, deterministic calendar and civil-time primitives for BP-37.

This module deliberately defines no Saltwater calendar, timezone, epoch, or
clock rate. A caller must supply a complete, versioned configuration.
"""
from __future__ import annotations

from dataclasses import dataclass
import hashlib
import json
from typing import Any, Callable


class TemporalError(ValueError):
    """A temporal value or configuration violates a declared invariant."""


@dataclass(frozen=True, slots=True)
class CalendarDate:
    year: int
    month: int
    day: int


@dataclass(frozen=True, slots=True)
class CivilDateTime:
    date: CalendarDate
    tick_of_day: int


@dataclass(frozen=True, slots=True)
class ZoneTransition:
    """An offset change effective at an absolute canonical UTC tick."""

    at_utc_tick: int
    offset_after_ticks: int


@dataclass(frozen=True, slots=True)
class CalendarDefinition:
    """A versioned calendar described by a repeating cycle of year shapes.

    Each cycle entry is a tuple of month lengths. This represents fixed-month
    calendars and arbitrary deterministic leap cycles without selecting a
    particular calendar or leap-year convention for Saltwater.
    """

    calendar_id: str
    version: int
    epoch_year: int
    month_cycle: tuple[tuple[int, ...], ...]
    weekday_names: tuple[str, ...] = ()
    weekday_epoch_index: int | None = None

    def __post_init__(self) -> None:
        if not self.calendar_id.strip() or self.version < 1:
            raise TemporalError("calendar identity and positive version are required")
        if not self.month_cycle or any(not year for year in self.month_cycle):
            raise TemporalError("calendar requires a non-empty year cycle")
        if any(length < 1 for year in self.month_cycle for length in year):
            raise TemporalError("month lengths must be positive")
        if len(set(self.weekday_names)) != len(self.weekday_names):
            raise TemporalError("weekday names must be unique")
        if self.weekday_names:
            if self.weekday_epoch_index is None:
                raise TemporalError("weekday epoch index is required when weekdays are configured")
            if not 0 <= self.weekday_epoch_index < len(self.weekday_names):
                raise TemporalError("weekday epoch index is outside the weekday catalogue")
        elif self.weekday_epoch_index is not None:
            raise TemporalError("weekday epoch index requires a weekday catalogue")

    @property
    def cycle_days(self) -> int:
        return sum(sum(year) for year in self.month_cycle)

    def _year_start_day(self, year: int) -> int:
        offset = year - self.epoch_year
        cycles, remainder = divmod(offset, len(self.month_cycle))
        return cycles * self.cycle_days + sum(
            sum(shape) for shape in self.month_cycle[:remainder]
        )

    def date_to_day_index(self, value: CalendarDate) -> int:
        if not isinstance(value.year, int):
            raise TemporalError("calendar year must be an integer")
        shape = self.month_cycle[(value.year - self.epoch_year) % len(self.month_cycle)]
        if not 1 <= value.month <= len(shape):
            raise TemporalError("month is outside the configured calendar year")
        month_length = shape[value.month - 1]
        if not 1 <= value.day <= month_length:
            raise TemporalError("day is outside the configured month")
        return self._year_start_day(value.year) + sum(shape[: value.month - 1]) + value.day - 1

    def day_index_to_date(self, day_index: int) -> CalendarDate:
        if not isinstance(day_index, int):
            raise TemporalError("day index must be an integer")
        cycles, remainder = divmod(day_index, self.cycle_days)
        year = self.epoch_year + cycles * len(self.month_cycle)
        while True:
            shape = self.month_cycle[(year - self.epoch_year) % len(self.month_cycle)]
            year_length = sum(shape)
            if remainder < year_length:
                break
            remainder -= year_length
            year += 1
        for month, month_length in enumerate(shape, start=1):
            if remainder < month_length:
                return CalendarDate(year, month, remainder + 1)
            remainder -= month_length
        raise TemporalError("calendar conversion failed")

    def weekday_for_day_index(self, day_index: int) -> str | None:
        if not self.weekday_names:
            return None
        assert self.weekday_epoch_index is not None
        return self.weekday_names[(self.weekday_epoch_index + day_index) % len(self.weekday_names)]


@dataclass(frozen=True, slots=True)
class TimeZoneDefinition:
    """Versioned offset history; transitions use canonical UTC ticks."""

    timezone_id: str
    version: int
    initial_offset_ticks: int
    transitions: tuple[ZoneTransition, ...] = ()

    def __post_init__(self) -> None:
        if not self.timezone_id.strip() or self.version < 1:
            raise TemporalError("timezone identity and positive version are required")
        prior: int | None = None
        for transition in self.transitions:
            if prior is not None and transition.at_utc_tick <= prior:
                raise TemporalError("timezone transitions must be strictly increasing")
            prior = transition.at_utc_tick

    def offset_at_utc_tick(self, utc_tick: int) -> int:
        offset = self.initial_offset_ticks
        for transition in self.transitions:
            if utc_tick < transition.at_utc_tick:
                break
            offset = transition.offset_after_ticks
        return offset

    def utc_to_local_tick(self, utc_tick: int) -> int:
        return utc_tick + self.offset_at_utc_tick(utc_tick)

    def local_to_utc_candidates(self, local_tick: int) -> tuple[int, ...]:
        """Return zero, one, or multiple valid instants; never guess DST policy."""
        offsets = {self.initial_offset_ticks}
        offsets.update(item.offset_after_ticks for item in self.transitions)
        candidates = {
            local_tick - offset
            for offset in offsets
            if self.offset_at_utc_tick(local_tick - offset) == offset
        }
        return tuple(sorted(candidates))


@dataclass(frozen=True, slots=True)
class TemporalConfiguration:
    """Complete, explicit mapping from canonical ticks to local civil time."""

    configuration_id: str
    version: int
    epoch_tick: int
    ticks_per_day: int
    calendar: CalendarDefinition
    timezone: TimeZoneDefinition

    def canonical_payload(self) -> str:
        """Return a stable JSON representation suitable for durable checkpointing."""
        payload = {
            "format": "saltwater.temporal-configuration",
            "format_version": 1,
            "configuration_id": self.configuration_id,
            "configuration_version": self.version,
            "epoch_tick": self.epoch_tick,
            "ticks_per_day": self.ticks_per_day,
            "calendar": {
                "calendar_id": self.calendar.calendar_id,
                "version": self.calendar.version,
                "epoch_year": self.calendar.epoch_year,
                "month_cycle": [list(year) for year in self.calendar.month_cycle],
                "weekday_names": list(self.calendar.weekday_names),
                "weekday_epoch_index": self.calendar.weekday_epoch_index,
            },
            "timezone": {
                "timezone_id": self.timezone.timezone_id,
                "version": self.timezone.version,
                "initial_offset_ticks": self.timezone.initial_offset_ticks,
                "transitions": [
                    {
                        "at_utc_tick": item.at_utc_tick,
                        "offset_after_ticks": item.offset_after_ticks,
                    }
                    for item in self.timezone.transitions
                ],
            },
        }
        return json.dumps(payload, ensure_ascii=False, sort_keys=True, separators=(",", ":"))

    @property
    def sha256(self) -> str:
        """Content identity for checkpoint references; never a substitute for version IDs."""
        return hashlib.sha256(self.canonical_payload().encode("utf-8")).hexdigest()

    def __post_init__(self) -> None:
        if not self.configuration_id.strip() or self.version < 1:
            raise TemporalError("temporal configuration identity and version are required")
        if self.ticks_per_day < 1:
            raise TemporalError("ticks per day must be positive")
        offsets = [self.timezone.initial_offset_ticks]
        offsets.extend(item.offset_after_ticks for item in self.timezone.transitions)
        if any(abs(offset) >= self.ticks_per_day for offset in offsets):
            raise TemporalError("timezone offsets must be smaller than one configured day")

    def to_local(self, utc_tick: int) -> CivilDateTime:
        local_tick = self.timezone.utc_to_local_tick(utc_tick)
        day_index, tick_of_day = divmod(local_tick - self.epoch_tick, self.ticks_per_day)
        return CivilDateTime(self.calendar.day_index_to_date(day_index), tick_of_day)

    def weekday_at_utc_tick(self, utc_tick: int) -> str | None:
        """Return the configured weekday for an instant, or None if undefined."""
        local = self.to_local(utc_tick)
        day_index = self.calendar.date_to_day_index(local.date)
        return self.calendar.weekday_for_day_index(day_index)

    def anniversary_tick(self, utc_tick: int, years: int) -> int:
        """Resolve the same local month/day/time after a calendar-year interval.

        Active calendar and timezone rules determine the result. Invalid dates
        and ambiguous/nonexistent local times fail closed; no fixed
        ticks-per-year approximation or substitute date is inferred.
        """
        if type(utc_tick) is not int or utc_tick < 0:
            raise TemporalError("anniversary source tick must be a non-negative integer")
        if type(years) is not int or years < 1:
            raise TemporalError("anniversary interval must be a positive whole number of years")
        source = self.to_local(utc_tick)
        target = CivilDateTime(
            CalendarDate(source.date.year + years, source.date.month, source.date.day),
            source.tick_of_day,
        )
        candidates = self.resolve_local(target)
        if len(candidates) != 1:
            raise TemporalError("calendar anniversary resolves to a nonexistent or ambiguous local instant")
        if candidates[0] <= utc_tick:
            raise TemporalError("calendar anniversary did not advance beyond its source tick")
        return candidates[0]

    def resolve_local(self, value: CivilDateTime) -> tuple[int, ...]:
        if not 0 <= value.tick_of_day < self.ticks_per_day:
            raise TemporalError("tick of day is outside the configured day")
        day_index = self.calendar.date_to_day_index(value.date)
        local_tick = self.epoch_tick + day_index * self.ticks_per_day + value.tick_of_day
        return self.timezone.local_to_utc_candidates(local_tick)


def temporal_configuration_from_payload(payload: dict[str, Any]) -> TemporalConfiguration:
    """Build the calendar engine configuration from a persisted JSON payload."""
    if not isinstance(payload, dict):
        raise TemporalError("persisted temporal payload must be an object")
    if payload.get("format") != "saltwater.temporal-configuration" or payload.get("format_version") != 1:
        raise TemporalError("unsupported persisted temporal configuration format")
    try:
        calendar_data = payload["calendar"]
        timezone_data = payload["timezone"]
        if not isinstance(calendar_data, dict) or not isinstance(timezone_data, dict):
            raise TypeError("calendar and timezone must be objects")
        transitions_data = timezone_data.get("transitions", [])
        if not isinstance(transitions_data, list):
            raise TypeError("timezone transitions must be a list")
        transitions = tuple(
            ZoneTransition(
                at_utc_tick=item["at_utc_tick"],
                offset_after_ticks=item["offset_after_ticks"],
            )
            for item in transitions_data
            if isinstance(item, dict)
        )
        if len(transitions) != len(transitions_data):
            raise TypeError("each timezone transition must be an object")
        month_cycle_data = calendar_data["month_cycle"]
        if not isinstance(month_cycle_data, list) or any(not isinstance(year, list) for year in month_cycle_data):
            raise TypeError("calendar month_cycle must be a list of month-length lists")
        weekday_names = calendar_data.get("weekday_names", [])
        if not isinstance(weekday_names, list) or any(not isinstance(name, str) for name in weekday_names):
            raise TypeError("weekday_names must be a list of strings")
        calendar = CalendarDefinition(
            calendar_id=calendar_data["calendar_id"],
            version=calendar_data["version"],
            epoch_year=calendar_data["epoch_year"],
            month_cycle=tuple(tuple(year) for year in month_cycle_data),
            weekday_names=tuple(weekday_names),
            weekday_epoch_index=calendar_data.get("weekday_epoch_index"),
        )
        timezone = TimeZoneDefinition(
            timezone_id=timezone_data["timezone_id"],
            version=timezone_data["version"],
            initial_offset_ticks=timezone_data["initial_offset_ticks"],
            transitions=transitions,
        )
        return TemporalConfiguration(
            configuration_id=payload["configuration_id"],
            version=payload["configuration_version"],
            epoch_tick=payload["epoch_tick"],
            ticks_per_day=payload["ticks_per_day"],
            calendar=calendar,
            timezone=timezone,
        )
    except (KeyError, TypeError, ValueError) as exc:
        if isinstance(exc, TemporalError):
            raise
        raise TemporalError(f"invalid persisted temporal configuration: {exc}") from exc


@dataclass(frozen=True, slots=True)
class ActiveTemporalConfiguration:
    configuration: TemporalConfiguration
    content_sha256: str
    activated_tick: int
    activation_event_id: int


class PostgresTemporalConfigurationStore:
    """Read the verified active calendar from the durable game database."""

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a PostgreSQL connection factory")
        self._connect = connect

    def load_active(self) -> ActiveTemporalConfiguration:
        conn = self._connect()
        try:
            with conn:
                with conn.cursor() as cur:
                    cur.execute(
                        "SELECT configuration_id,configuration_version,payload,content_sha256,"
                        "activated_tick,activation_event_id,canonical_payload "
                        "FROM sw_runtime.get_active_temporal_configuration()"
                    )
                    row = cur.fetchone()
                    if row is None:
                        raise TemporalError("no active temporal configuration is selected")
                    config_id, version, payload, fingerprint, activated_tick, event_id, canonical = row
                    if not isinstance(canonical, str) or not isinstance(fingerprint, str):
                        raise TemporalError("persisted temporal configuration fingerprint is unavailable")
                    actual = hashlib.sha256(canonical.encode("utf-8")).hexdigest()
                    if actual != fingerprint:
                        raise TemporalError("persisted temporal configuration fingerprint does not match")
                    configuration = temporal_configuration_from_payload(payload)
                    if (configuration.configuration_id, configuration.version) != (config_id, version):
                        raise TemporalError("active temporal configuration identity does not match its payload")
                    return ActiveTemporalConfiguration(
                        configuration=configuration,
                        content_sha256=fingerprint,
                        activated_tick=activated_tick,
                        activation_event_id=event_id,
                    )
        finally:
            conn.close()


@dataclass(frozen=True, slots=True)
class RuntimeClockSnapshot:
    """Read-only civil-time projection of one committed runtime snapshot."""

    world_tick: int
    lifecycle: str
    player_present: bool
    active: bool
    civil_time: CivilDateTime
    weekday_name: str | None
    timezone_offset_ticks: int
    calendar_id: str
    calendar_version: int
    timezone_id: str
    timezone_version: int
    configuration_id: str
    configuration_version: int
    configuration_sha256: str


class PostgresRuntimeTemporalClock:
    """Resolve the active persisted calendar on every snapshot."""

    def __init__(self, runtime, store: PostgresTemporalConfigurationStore):
        if not callable(getattr(runtime, "status", None)):
            raise TemporalError("runtime must provide a status snapshot")
        if not isinstance(store, PostgresTemporalConfigurationStore):
            raise TypeError("store must be a PostgresTemporalConfigurationStore")
        self._runtime = runtime
        self._store = store

    def snapshot(self) -> RuntimeClockSnapshot:
        active = self._store.load_active()
        return RuntimeTemporalClock(
            self._runtime,
            active.configuration,
            configuration_sha256=active.content_sha256,
        ).snapshot()


class RuntimeTemporalClock:
    """Project the authoritative runtime tick into configured local civil time.

    This adapter is intentionally read-only. It never advances, persists, or
    reconstructs elapsed time. BP-35/runtime lifecycle remains authoritative
    for whether the world may advance; this class only reports that status.
    """

    def __init__(self, runtime, configuration: TemporalConfiguration, configuration_sha256: str | None = None):
        if not callable(getattr(runtime, "status", None)):
            raise TemporalError("runtime must provide a status snapshot")
        self._runtime = runtime
        self._configuration = configuration
        self._configuration_sha256 = configuration_sha256 or configuration.sha256

    def snapshot(self) -> RuntimeClockSnapshot:
        state = self._runtime.status()
        lifecycle = getattr(state.lifecycle, "value", str(state.lifecycle))
        active = lifecycle == "running" and bool(state.player_present)
        tick = state.world_tick
        local = self._configuration.to_local(tick)
        return RuntimeClockSnapshot(
            world_tick=tick,
            lifecycle=lifecycle,
            player_present=bool(state.player_present),
            active=active,
            civil_time=local,
            weekday_name=self._configuration.weekday_at_utc_tick(tick),
            timezone_offset_ticks=self._configuration.timezone.offset_at_utc_tick(tick),
            calendar_id=self._configuration.calendar.calendar_id,
            calendar_version=self._configuration.calendar.version,
            timezone_id=self._configuration.timezone.timezone_id,
            timezone_version=self._configuration.timezone.version,
            configuration_id=self._configuration.configuration_id,
            configuration_version=self._configuration.version,
            configuration_sha256=self._configuration_sha256,
        )
