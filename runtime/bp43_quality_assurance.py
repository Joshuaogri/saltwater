"""BP43 compact, evidence-first QA records for the Saltwater game repository.

This module records test evidence; it never executes tests or upgrades a result based
on a commit, file, workflow queue state, or assertion without execution evidence.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
from enum import StrEnum
from threading import RLock


class QAError(ValueError):
    pass


class ResultStatus(StrEnum):
    PASS = "pass"
    FAIL = "fail"
    BLOCKED = "blocked"
    PARTIAL = "partial"
    SKIPPED = "skipped"
    NOT_APPLICABLE = "not_applicable"


@dataclass(frozen=True, slots=True)
class TestDefinition:
    test_id: str
    version: str
    owner_division: str
    requirement_refs: tuple[str, ...]
    description: str

    def __post_init__(self):
        if not all((self.test_id, self.version, self.owner_division, self.description)):
            raise QAError("test identity, owner and description are required")
        if not self.requirement_refs or any(not ref for ref in self.requirement_refs):
            raise QAError("at least one requirement reference is required")


@dataclass(frozen=True, slots=True)
class TestResult:
    test_id: str
    test_version: str
    commit: str
    environment: str
    status: ResultStatus
    expected: str
    actual: str
    evidence_ref: str | None
    actor: str
    executed_at: datetime
    reason: str | None = None
    exception_ref: str | None = None

    def __post_init__(self):
        if not all((self.test_id, self.test_version, self.commit, self.environment,
                    self.expected, self.actual, self.actor)):
            raise QAError("execution provenance and outcomes are required")
        if self.executed_at.tzinfo is None:
            raise QAError("execution time must include a timezone")
        if self.status == ResultStatus.PASS and not self.evidence_ref:
            raise QAError("a pass requires an execution evidence reference")
        if self.status in (ResultStatus.PARTIAL, ResultStatus.BLOCKED, ResultStatus.SKIPPED,
                           ResultStatus.NOT_APPLICABLE) and not self.reason:
            raise QAError("blocked, skipped and not-applicable results require a reason")


@dataclass(frozen=True, slots=True)
class QualitySummary:
    total: int
    passed: int
    failed: int
    partial: int
    blocked: int
    skipped: int
    not_applicable: int
    incomplete: int
    release_ready: bool


class QARegister:
    """Thread-safe append-only definitions and execution results."""

    def __init__(self):
        self._definitions: dict[str, TestDefinition] = {}
        self._results: list[TestResult] = []
        self._lock = RLock()

    def register(self, definition: TestDefinition) -> None:
        with self._lock:
            previous = self._definitions.get(definition.test_id)
            if previous is not None and previous != definition:
                raise QAError("test IDs are immutable; use a new ID for a new test")
            self._definitions[definition.test_id] = definition

    def record(self, result: TestResult) -> None:
        with self._lock:
            definition = self._definitions.get(result.test_id)
            if definition is None:
                raise QAError("test definition must be registered before execution")
            if result.test_version != definition.version:
                raise QAError("result must reference the registered test version")
            self._results.append(result)

    def results(self, test_id: str | None = None) -> tuple[TestResult, ...]:
        with self._lock:
            return tuple(r for r in self._results if test_id is None or r.test_id == test_id)

    def summary(self, required_test_ids: tuple[str, ...]) -> QualitySummary:
        if len(set(required_test_ids)) != len(required_test_ids):
            raise QAError("required test IDs must be unique")
        with self._lock:
            latest: dict[str, TestResult] = {}
            for result in self._results:
                if result.test_id in required_test_ids:
                    latest[result.test_id] = result
            counts = {status: 0 for status in ResultStatus}
            incomplete = 0
            for test_id in required_test_ids:
                result = latest.get(test_id)
                if result is None:
                    incomplete += 1
                else:
                    counts[result.status] += 1
            unapproved_not_applicable = sum(
                1 for test_id in required_test_ids
                if latest.get(test_id) is not None
                and latest[test_id].status == ResultStatus.NOT_APPLICABLE
                and not (latest[test_id].exception_ref or "").startswith("BP44:")
            )
            blocked_gate = (counts[ResultStatus.FAIL] + counts[ResultStatus.PARTIAL] + counts[ResultStatus.BLOCKED]
                            + counts[ResultStatus.SKIPPED] + incomplete + unapproved_not_applicable)
            return QualitySummary(
                total=len(required_test_ids),
                passed=counts[ResultStatus.PASS],
                failed=counts[ResultStatus.FAIL],
                partial=counts[ResultStatus.PARTIAL],
                blocked=counts[ResultStatus.BLOCKED],
                skipped=counts[ResultStatus.SKIPPED],
                not_applicable=counts[ResultStatus.NOT_APPLICABLE],
                incomplete=incomplete,
                release_ready=blocked_gate == 0,
            )
