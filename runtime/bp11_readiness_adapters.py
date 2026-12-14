"""Live BP11 readiness adapters over BP08, BP09, BP04 and BP10/BP12.

The adapters are read-only and fail closed. Their SQL contract is supplied by
proposal 0208; no migration is applied by constructing these providers.
"""
from __future__ import annotations

import re
from typing import Any, Callable
from uuid import UUID

_PERSON = re.compile(r"^officer-person:([1-9][0-9]*)$")


class PostgresBP11Readiness:
    def __init__(self, connect: Callable[[], Any]):
        if not callable(connect):
            raise TypeError("connect must be a trusted PostgreSQL connection factory")
        self._connect = connect

    @staticmethod
    def _person(actor_ref: str) -> int:
        match = _PERSON.fullmatch(actor_ref or "")
        if match is None:
            raise PermissionError("readiness requires a canonical officer identity")
        return int(match.group(1))

    @staticmethod
    def _tick(tick: int) -> int:
        if type(tick) is not int or tick < 0:
            raise ValueError("effective_tick must be a non-negative integer")
        return tick

    def _check(self, sql: str, params: tuple, message: str) -> bool:
        conn = self._connect()
        try:
            with conn.cursor() as cur:
                cur.execute(sql, params)
                row = cur.fetchone()
            if row is None or row[0] is not True:
                raise PermissionError(message)
            return True
        except PermissionError:
            raise
        except Exception as exc:
            raise PermissionError(
                "BP11 readiness source is unavailable; access is denied until its approved schema is available"
            ) from exc
        finally:
            conn.close()

    def assert_action_available(self, actor_ref: str, *, action_code: str, effective_tick: int) -> bool:
        return self._check(
            "SELECT sw_police.bp11_operator_action_ready(%s,%s::bigint,%s)",
            (self._person(actor_ref), self._tick(effective_tick), action_code),
            "BP08 duty, staffing, qualification or workload readiness blocks this action",
        )

    def assert_console_available(self, console_ref: str, *, actor_ref: str, effective_tick: int) -> bool:
        self._person(actor_ref)
        return self._check(
            "SELECT sw_police.bp11_console_ready(%s,%s::bigint)",
            (console_ref, self._tick(effective_tick)),
            "BP09 console device or facility is not operationally ready",
        )

    def assert_fallback_console_available(
        self, primary_console_ref: str, *, actor_ref: str, effective_tick: int
    ) -> bool:
        self._person(actor_ref)
        return self._check(
            "SELECT sw_police.bp11_fallback_console_ready(%s,%s::bigint)",
            (primary_console_ref, self._tick(effective_tick)),
            "BP09 has no operational same-centre fallback console for the unavailable primary",
        )

    def assert_fallback_console_mapping_ready(
        self, primary_console_ref: str, fallback_console_ref: str, *,
        actor_ref: str, effective_tick: int,
    ) -> bool:
        self._person(actor_ref)
        return self._check(
            "SELECT sw_police.bp11_fallback_console_mapping_ready(%s,%s,%s::bigint)",
            (
                primary_console_ref, fallback_console_ref,
                self._tick(effective_tick),
            ),
            "BP09 has no ready, enabled mapping from the unavailable primary to this exact fallback console",
        )

    def assert_channel_ready(self, channel_ref: str, *, actor_ref: str, effective_tick: int) -> bool:
        self._person(actor_ref)
        return self._check(
            "SELECT sw_police.bp11_channel_ready(%s,%s::bigint)",
            (channel_ref, self._tick(effective_tick)),
            "BP09 communications channel or entitlement is not ready",
        )

    def assert_recipient_configured(self, recipient_ref: str, *, actor_ref: str, effective_tick: int) -> bool:
        self._person(actor_ref)
        return self._check(
            "SELECT sw_police.bp11_channel_recipient_configured(%s,%s::bigint)",
            (recipient_ref, self._tick(effective_tick)),
            "BP09 communications recipient is not configured",
        )

    def assert_service_available(self, service_ref: str, *, actor_ref: str, effective_tick: int) -> bool:
        self._person(actor_ref)
        return self._check(
            "SELECT sw_comms.bp11_interagency_service_available(%s,%s::bigint)",
            (service_ref, self._tick(effective_tick)),
            "BP04 interagency service is unregistered or unavailable",
        )

    def assert_operator_can_sign_off(self, actor_ref: str, *, session_id: UUID, effective_tick: int) -> bool:
        if not isinstance(session_id, UUID):
            raise ValueError("session_id must be a UUID")
        return self._check(
            "SELECT sw_police.bp11_operator_can_sign_off(%s,%s,%s::bigint)",
            (self._person(actor_ref), session_id, self._tick(effective_tick)),
            "BP10/BP12 outstanding work requires completion or acknowledged handover before sign-off",
        )
