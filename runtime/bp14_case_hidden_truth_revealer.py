"""Trusted BP14 case-scoped hidden-truth read adapter.

The only SQL surface used here is sw_crime.reveal_case_truth(session_id, player_id, case_id).
That owner-controlled SECURITY DEFINER function must verify the active BP42 session,
the exact player principal and reveal grant, the case-to-occurrence link, and append
a metadata-only BP14 reveal event. It must use a fixed search_path and be executable
only by the trusted sw_game_command role. No runtime role receives direct SELECT
on sw_crime.hidden_truth.

The function is intentionally not part of the current production schema yet.
Until the BP03/BP12/BP14/BP15/BP42 owner migrations install it, calls fail closed.
"""
from __future__ import annotations

import json
from typing import Any, Callable


class CaseHiddenTruthRevealError(RuntimeError):
    """A case-scoped hidden-truth read could not be completed safely."""


class PostgresCaseHiddenTruthRevealer:
    """Reveal only the hidden occurrence truth linked to one selected case."""

    _SQL = """
        SELECT occurrence_id, perpetrator_person_id, victim_person_id,
               motive, method_pattern_code, chronology, solution_fixed_tick
        FROM sw_crime.reveal_case_truth(%s, %s, %s)
        ORDER BY occurrence_id
    """

    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    @staticmethod
    def _required_text(value: object, field: str, maximum: int = 200) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > maximum:
            raise ValueError(f"{field} must be non-empty text of at most {maximum} characters")
        return value.strip()

    @staticmethod
    def _render_row(row: object, case_id: str) -> str:
        if not isinstance(row, (tuple, list)) or len(row) != 7:
            raise ValueError("reveal function returned an invalid row shape")
        occurrence_id, perpetrator_id, victim_id, motive, method_code, chronology, fixed_tick = row
        occurrence_id = PostgresCaseHiddenTruthRevealer._required_text(
            occurrence_id, "occurrence_id", 120
        )
        if (type(perpetrator_id) is not int or perpetrator_id < 1
                or type(victim_id) is not int or victim_id < 1
                or perpetrator_id == victim_id):
            raise ValueError("reveal function returned invalid person identities")
        motive = PostgresCaseHiddenTruthRevealer._required_text(motive, "motive", 2000)
        method_code = PostgresCaseHiddenTruthRevealer._required_text(
            method_code, "method_pattern_code", 160
        )
        if isinstance(chronology, str):
            chronology = json.loads(chronology)
        if not isinstance(chronology, list):
            raise ValueError("reveal function returned invalid chronology")
        if type(fixed_tick) is not int or fixed_tick < 0:
            raise ValueError("reveal function returned an invalid solution tick")

        lines = [
            f"Hidden truth — case {case_id}",
            f"Occurrence: {occurrence_id}",
            f"Perpetrator person ID: {perpetrator_id}",
            f"Victim person ID: {victim_id}",
            f"Motive: {motive}",
            f"Method pattern: {method_code}",
            "Chronology:",
        ]
        if chronology:
            for item in chronology:
                if not isinstance(item, dict):
                    raise ValueError("reveal function returned an invalid chronology item")
                event = PostgresCaseHiddenTruthRevealer._required_text(
                    item.get("event"), "chronology event", 200
                )
                tick = item.get("tick")
                if type(tick) is not int or tick < 0:
                    raise ValueError("reveal function returned an invalid chronology tick")
                lines.append(f"- {event} (tick {tick})")
        else:
            lines.append("- No chronology recorded.")
        lines.append(f"Solution fixed at tick: {fixed_tick}")
        return "\n".join(lines)

    def __call__(self, player_id: str, case_id: str, session_id) -> str:
        from uuid import UUID
        player_id = self._required_text(player_id, "player_id", 128)
        case_id = self._required_text(case_id, "case_id", 128)
        if not isinstance(session_id, UUID):
            raise ValueError("session_id must be the verified BP42 session UUID")
        try:
            with self._connect() as conn:
                with conn.cursor() as cursor:
                    cursor.execute(self._SQL, (session_id, player_id, case_id))
                    rows = cursor.fetchall()
            if not rows:
                return ""
            if not isinstance(rows, (tuple, list)):
                raise ValueError("reveal function returned an invalid result set")
            return "\n\n".join(self._render_row(row, case_id) for row in rows)
        except CaseHiddenTruthRevealError:
            raise
        except Exception as exc:
            raise CaseHiddenTruthRevealError(
                "case-specific hidden truth is unavailable"
            ) from exc
