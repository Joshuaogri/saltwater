import unittest
from datetime import datetime, timezone

from runtime.bp43_quality_assurance import (
    QAError, QARegister, ResultStatus, TestDefinition, TestResult,
)


class BP43QualityAssuranceTests(unittest.TestCase):
    def setUp(self):
        self.qa = QARegister()
        self.definition = TestDefinition("QA-AT-001", "1", "BP43", ("S50.T01",),
                                         "Acceptance criteria have traceable tests")
        self.qa.register(self.definition)

    def result(self, status=ResultStatus.PASS, evidence="run://ci/1", reason=None):
        return TestResult("QA-AT-001", "1", "abc123", "disposable-ci", status,
                          "one traceable test", "one traceable test" if status == ResultStatus.PASS else "not met",
                          evidence, "github-actions", datetime.now(timezone.utc), reason)

    def test_registered_definition_requires_requirement_and_owner(self):
        with self.assertRaises(QAError):
            TestDefinition("QA-X", "1", "BP43", (), "missing trace")

    def test_pass_requires_execution_evidence(self):
        with self.assertRaises(QAError):
            self.result(evidence=None)

    def test_definition_must_exist_and_version_must_match(self):
        with self.assertRaises(QAError):
            self.qa.record(TestResult("UNKNOWN", "1", "abc", "ci", ResultStatus.PASS,
                "expected", "actual", "run://1", "ci", datetime.now(timezone.utc)))
        with self.assertRaises(QAError):
            self.qa.record(TestResult("QA-AT-001", "2", "abc", "ci", ResultStatus.PASS,
                "expected", "actual", "run://1", "ci", datetime.now(timezone.utc)))

    def test_test_id_cannot_be_redefined(self):
        with self.assertRaises(QAError):
            self.qa.register(TestDefinition("QA-AT-001", "2", "BP43", ("S50.T01",), "changed test"))

    def test_blocked_skipped_and_not_applicable_need_reasons(self):
        for status in (ResultStatus.BLOCKED, ResultStatus.SKIPPED, ResultStatus.NOT_APPLICABLE):
            with self.assertRaises(QAError):
                self.qa.record(self.result(status=status, evidence=None))
            self.qa.record(self.result(status=status, evidence=None, reason="documented"))

    def test_execution_provenance_requires_timezone(self):
        with self.assertRaises(QAError):
            TestResult("QA-AT-001", "1", "abc", "ci", ResultStatus.FAIL,
                "expected", "actual", "run://1", "ci", datetime(2026, 1, 1))

    def test_missing_or_failed_tests_block_release(self):
        self.assertFalse(self.qa.summary(("QA-AT-001",)).release_ready)
        self.qa.record(self.result(ResultStatus.FAIL, "run://ci/fail"))
        summary = self.qa.summary(("QA-AT-001",))
        self.assertEqual(summary.failed, 1)
        self.assertFalse(summary.release_ready)

    def test_pass_with_evidence_and_complete_scope_opens_gate(self):
        self.qa.record(self.result())
        summary = self.qa.summary(("QA-AT-001",))
        self.assertEqual((summary.total, summary.passed, summary.incomplete), (1, 1, 0))
        self.assertTrue(summary.release_ready)

    def test_retries_append_and_preserve_original_failure(self):
        self.qa.record(self.result(ResultStatus.FAIL, "run://ci/first"))
        self.qa.record(self.result(ResultStatus.PASS, "run://ci/retest"))
        history = self.qa.results("QA-AT-001")
        self.assertEqual([r.status for r in history], [ResultStatus.FAIL, ResultStatus.PASS])
        self.assertEqual(history[0].evidence_ref, "run://ci/first")
        self.assertTrue(self.qa.summary(("QA-AT-001",)).release_ready)

    def test_not_applicable_requires_bp44_exception_to_open_release_gate(self):
        self.qa.record(self.result(ResultStatus.NOT_APPLICABLE, evidence=None,
                                   reason="not applicable; no approved BP44 exception supplied"))
        summary = self.qa.summary(("QA-AT-001",))
        self.assertEqual(summary.not_applicable, 1)
        self.assertFalse(summary.release_ready)

        approved = TestResult("QA-AT-001", "1", "abc123", "disposable-ci",
            ResultStatus.NOT_APPLICABLE, "not applicable", "approved exception",
            None, "github-actions", datetime.now(timezone.utc),
            "BP44-approved scope exception", "BP44:CHANGE-001")
        self.qa.record(approved)
        self.assertTrue(self.qa.summary(("QA-AT-001",)).release_ready)

    def test_duplicate_required_scope_ids_are_rejected(self):
        with self.assertRaises(QAError):
            self.qa.summary(("QA-AT-001", "QA-AT-001"))


if __name__ == "__main__":
    unittest.main()
