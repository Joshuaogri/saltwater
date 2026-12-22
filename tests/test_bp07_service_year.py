from __future__ import annotations

from types import SimpleNamespace
from uuid import uuid4

from runtime.bp07_service_year import PostgresServiceYearReader
from runtime.temporal import (
    CalendarDefinition,
    TemporalConfiguration,
    TimeZoneDefinition,
)


class _Cursor:
    def __init__(self, rows, *, credit_ledger=False):
        self.rows = rows
        self.credit_ledger = credit_ledger
        self._result = []
        self._one = None

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def execute(self, query, params=None):
        if "SELECT e.appointment_id" in query:
            self._result = self.rows
            self._one = None
        elif "to_regclass('sw_police.service_credit_decision_current')" in query:
            self._one = (self.credit_ledger,)
            self._result = []
        else:
            raise AssertionError(f"unexpected service-year query: {query}")

    def fetchall(self):
        return self._result

    def fetchone(self):
        return self._one


class _Connection:
    def __init__(self, rows, *, credit_ledger=False):
        self.cursor_value = _Cursor(rows, credit_ledger=credit_ledger)
        self.closed = False

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False

    def cursor(self):
        return self.cursor_value

    def close(self):
        self.closed = True


def _reader(rows, *, tick=10, credit_ledger=False):
    calendar = CalendarDefinition(
        calendar_id="test-calendar",
        version=1,
        epoch_year=2026,
        month_cycle=((30,) * 12,),
    )
    timezone = TimeZoneDefinition(
        timezone_id="test-zone",
        version=1,
        initial_offset_ticks=0,
    )
    configuration = TemporalConfiguration(
        configuration_id="test-temporal",
        version=1,
        epoch_tick=0,
        ticks_per_day=24,
        calendar=calendar,
        timezone=timezone,
    )
    temporal_store = SimpleNamespace(
        load_active=lambda: SimpleNamespace(configuration=configuration)
    )
    runtime = SimpleNamespace(status=lambda: SimpleNamespace(world_tick=tick))
    connection = _Connection(rows, credit_ledger=credit_ledger)
    reader = PostgresServiceYearReader(lambda: connection, temporal_store, runtime)
    return reader, connection


def _appointment_row(personnel_id, appointment_id, service_event_id, *, event_kind="appointed",
                     new_state="active", effective_tick=0, source_ref="BP06:APPOINTMENT:1"):
    return (
        appointment_id,
        "sworn_officer",
        "regular",
        True,
        0,
        source_ref,
        service_event_id,
        event_kind,
        new_state,
        effective_tick,
        source_ref if event_kind == "appointed" else f"{source_ref}:event:{service_event_id}",
    )


def test_service_year_reader_uses_bp06_service_event_identity_not_missing_core_event_columns():
    personnel_id = uuid4()
    appointment_id = uuid4()
    row = _appointment_row(personnel_id, appointment_id, 1)
    reader, connection = _reader([row])

    result = reader.read(personnel_id)

    assert connection.closed
    assert result.status == "resolved"
    assert result.service_state == "active"
    assert result.appointment_id == appointment_id
    assert result.projection is not None
    assert result.projection.completed_service_years == 0
    assert result.projection.retirement_due is False
    assert result.projection.thirty_fifth_anniversary_tick == 302400


def test_service_year_reader_rejects_unsupported_service_state_events():
    personnel_id = uuid4()
    appointment_id = uuid4()
    rows = [
        _appointment_row(personnel_id, appointment_id, 1),
        _appointment_row(
            personnel_id, appointment_id, 2,
            event_kind="service_state_changed",
            new_state="suspended",
            effective_tick=5,
        ),
    ]
    reader, _ = _reader(rows, tick=10)

    result = reader.read(personnel_id)

    assert result.status == "unresolved"
    assert "unsupported state 'suspended'" in result.reason


def test_service_year_reader_does_not_guess_across_multiple_engagements():
    personnel_id = uuid4()
    rows = [
        _appointment_row(personnel_id, uuid4(), 1, source_ref="BP06:APPOINTMENT:1"),
        _appointment_row(personnel_id, uuid4(), 2, source_ref="BP06:APPOINTMENT:2"),
    ]
    reader, _ = _reader(rows)

    result = reader.read(personnel_id)

    assert result.status == "unresolved"
    assert "multiple prior service engagements" in result.reason


def test_service_year_reader_rejects_mismatched_appointment_event_provenance():
    personnel_id = uuid4()
    appointment_id = uuid4()
    row = (
        appointment_id,"sworn_officer","regular",True,0,"BP06:APPOINTMENT:1",
        1,"appointed","active",0,"different-source-ref"
    )
    reader, _ = _reader([row])

    result = reader.read(personnel_id)

    assert result.status == "unresolved"
    assert "lacks one matching append-only BP06 appointed event" in result.reason
