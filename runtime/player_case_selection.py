"""Session-scoped UI selection for the player's current case.

This is navigation context, not authoritative case data or a gameplay event.
The runtime shares one store across per-command application compositions.
"""
from __future__ import annotations

from threading import RLock


class InMemoryPlayerCaseSelectionStore:
    """Small thread-safe store for the currently selected case per session."""

    def __init__(self) -> None:
        self._selected_by_key: dict[str, str] = {}
        self._lock = RLock()

    @staticmethod
    def _key(value: str) -> str:
        if not isinstance(value, str) or not value.strip():
            raise ValueError("case selection key must be non-empty text")
        return value.strip()

    @staticmethod
    def _case_id(value: str) -> str:
        if not isinstance(value, str) or not value.strip() or len(value) > 128:
            raise ValueError("selected case ID must be non-empty text of at most 128 characters")
        return value.strip()

    def get_selected(self, selection_key: str) -> str | None:
        key = self._key(selection_key)
        with self._lock:
            return self._selected_by_key.get(key)

    def select(self, selection_key: str, case_id: str) -> None:
        key = self._key(selection_key)
        selected = self._case_id(case_id)
        with self._lock:
            self._selected_by_key[key] = selected

    def clear(self, selection_key: str) -> None:
        key = self._key(selection_key)
        with self._lock:
            self._selected_by_key.pop(key, None)
