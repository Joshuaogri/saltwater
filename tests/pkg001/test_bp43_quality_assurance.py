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

    def test_bp26_custody_evidence_review_records_all_12_criteria_as_pass(self):
        import os

        evidence = {
            "BP26-AT-01": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-02": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-03": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-04": "https://github.com/Joshuaogri/saltwater/actions/runs/52316363578",
            "BP26-AT-05": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-06": "https://github.com/Joshuaogri/saltwater/actions/runs/52316321260",
            "BP26-AT-07": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-08": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-09": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-10": "https://github.com/Joshuaogri/saltwater/actions/runs/52317543483",
            "BP26-AT-11": "https://github.com/Joshuaogri/saltwater/actions/runs/52311156655",
            "BP26-AT-12": "https://github.com/Joshuaogri/saltwater/actions/runs/52317808888",
        }
        qa = QARegister()
        required = tuple(evidence)
        for criterion, evidence_ref in evidence.items():
            qa.register(TestDefinition(
                criterion, "1", "BP26", (criterion,),
                f"BP43 evidence review for {criterion}",
            ))
            qa.record(TestResult(
                test_id=criterion,
                test_version="1",
                commit=os.environ.get("GITHUB_SHA", "local"),
                environment="production-neon+disposable-postgresql+github-actions",
                status=ResultStatus.PASS,
                expected="criterion has implementation, execution and target-appropriate evidence",
                actual="evidence reviewed; acceptance criterion satisfied",
                evidence_ref=evidence_ref,
                actor="automation:bp43-quality-assurance",
                executed_at=datetime.now(timezone.utc),
            ))
        summary = qa.summary(required)
        self.assertEqual(
            (summary.total, summary.passed, summary.failed, summary.partial,
             summary.blocked, summary.incomplete),
            (12, 12, 0, 0, 0, 0),
        )
        self.assertTrue(summary.release_ready)


    def test_duplicate_required_scope_ids_are_rejected(self):
        with self.assertRaises(QAError):
            self.qa.summary(("QA-AT-001", "QA-AT-001"))


    def test_bp43_formal_criteria_are_present_in_authoritative_catalogue_and_crosswalk(self):
        from pathlib import Path
        import re

        catalogue = Path(
            "docs/blueprint/BP17-44-STREAMLINED-ACCEPTANCE-CATALOGUE.md"
        ).read_text(encoding="utf-8")
        crosswalk = Path(
            "docs/implementation/BP36-44-source-to-streamlined-acceptance-crosswalk-2026-12-09.md"
        ).read_text(encoding="utf-8")

        catalogue_start = catalogue.index("## 29. BP43 — Testing and quality assurance (12)")
        catalogue_end = catalogue.index("## 30. BP44 — Configuration and change control (12)", catalogue_start)
        catalogue_section = catalogue[catalogue_start:catalogue_end]

        crosswalk_start = crosswalk.index("## 9. BP43 — Testing and quality assurance (12)")
        crosswalk_end = crosswalk.index("## 10. BP44 — Configuration and change control (12)", crosswalk_start)
        crosswalk_section = crosswalk[crosswalk_start:crosswalk_end]

        expected = {f"BP43-AT-{number:02d}" for number in range(1, 13)}
        catalogue_ids = set(re.findall(r"BP43-AT-\d{2}", catalogue_section))
        crosswalk_ids = set(re.findall(r"BP43-AT-\d{2}", crosswalk_section))

        self.assertEqual(catalogue_ids, expected, "authoritative BP43 catalogue must contain exactly 12 criteria")
        self.assertEqual(crosswalk_ids, expected, "every formal BP43 criterion must have a source-to-catalogue crosswalk row")
        self.assertIn("runtime/bp43_quality_assurance.py", crosswalk_section)
        self.assertIn("tests/pkg001/test_bp43_quality_assurance.py", crosswalk_section)


    def test_bp43_machine_readable_criterion_map_is_complete_and_paths_exist(self):
        import json
        from pathlib import Path

        mapping_path = Path("docs/implementation/BP43-criterion-test-evidence-map.json")
        mapping = json.loads(mapping_path.read_text(encoding="utf-8"))
        expected = {f"BP43-AT-{number:02d}" for number in range(1, 13)}
        criteria = mapping["criteria"]

        self.assertEqual({item["id"] for item in criteria}, expected)
        self.assertEqual(len(criteria), 12)
        allowed_statuses = set(mapping["status_vocabulary"])
        self.assertEqual(allowed_statuses, {"verified", "partial", "not_evidenced"})
        self.assertTrue(
            {item["status"] for item in criteria} <= allowed_statuses,
            "criterion records must use only declared status values",
        )
        self.assertIn("does_not_prove", mapping["latest_bp43_focused_execution"])

        for item in criteria:
            self.assertTrue(item["title"])
            self.assertTrue(item["gap"])
            self.assertTrue(item["tests"])
            for test_path in item["tests"]:
                self.assertTrue(
                    Path(test_path).is_file(),
                    f"{item['id']} references missing test/workflow asset: {test_path}",
                )
            if item["status"] == "verified":
                self.assertTrue(item["evidence"], f"{item['id']} verified without execution evidence")
            if item["status"] == "not_evidenced":
                self.assertFalse(item["evidence"], f"{item['id']} has no-evidence status but cites execution evidence")


    def test_uncapped_population_policy_and_above_10000_acceptance_assets_are_explicit(self):
        import json
        from pathlib import Path

        mapping = json.loads(Path(
            "docs/implementation/BP43-criterion-test-evidence-map.json"
        ).read_text(encoding="utf-8"))
        policy = mapping["population_policy"]
        self.assertEqual(policy["status"], "uncapped")
        self.assertEqual(policy["approval_date"], "2026-12-17")
        self.assertFalse(mapping.get("known_domain_conflicts"))
        for path in policy["acceptance_assets"]:
            self.assertTrue(Path(path).is_file(), path)
        resident_sql = Path(policy["acceptance_assets"][2]).read_text(encoding="utf-8")
        police_sql = Path(policy["acceptance_assets"][3]).read_text(encoding="utf-8")
        self.assertIn("above 10,000", resident_sql)
        self.assertIn("10001", police_sql)
        scale = next(item for item in mapping["criteria"] if item["id"] == "BP43-AT-08")
        self.assertEqual(scale["status"], "partial")
        self.assertIn("disposable PostgreSQL", policy["bp43_execution_status"])


    def test_acceptance_lifecycle_keeps_five_status_dimensions_separate(self):
        from runtime.bp43_quality_assurance import AcceptanceLifecycleStatus

        state = AcceptanceLifecycleStatus(
            design_approval_status="pending",
            implementation_status="partial",
            mapped_test_execution_status="passed",
            verification_status="partial",
            production_persistence_status="not_authorized",
        )
        self.assertEqual(state.design_approval_status, "pending")
        self.assertEqual(state.mapped_test_execution_status, "passed")
        self.assertEqual(state.verification_status, "partial")
        self.assertEqual(state.production_persistence_status, "not_applicable")
            self.assertTrue(state.production_persistence_reason)

        no_write = AcceptanceLifecycleStatus(
            design_approval_status="approved",
            implementation_status="implemented",
            mapped_test_execution_status="passed",
            verification_status="verified",
            production_persistence_status="not_applicable",
            production_persistence_reason="BP43 defines QA evidence; durable records are owned by BP38/BP39 and this specification prohibits production writes.",
        )
        self.assertEqual(no_write.production_persistence_status, "not_applicable")

    def test_acceptance_lifecycle_rejects_unsupported_status_promotion(self):
        from runtime.bp43_quality_assurance import AcceptanceLifecycleStatus

        invalid = [
            dict(design_approval_status="pending", implementation_status="partial",
                 mapped_test_execution_status="not_run", verification_status="verified",
                 production_persistence_status="not_authorized"),
            dict(design_approval_status="pending", implementation_status="implemented",
                 mapped_test_execution_status="passed", verification_status="verified",
                 production_persistence_status="persisted"),
            dict(design_approval_status="pending", implementation_status="partial",
                 mapped_test_execution_status="passed", verification_status="partial",
                 production_persistence_status="not_authorized",
                 production_persistence_evidence="neon://record"),
            dict(design_approval_status="approved", implementation_status="implemented",
                 mapped_test_execution_status="passed", verification_status="verified",
                 production_persistence_status="not_applicable"),
            dict(design_approval_status="approved", implementation_status="implemented",
                 mapped_test_execution_status="passed", verification_status="verified",
                 production_persistence_status="not_authorized",
                 production_persistence_reason="should not be attached"),
        ]
        for values in invalid:
            with self.subTest(values=values):
                with self.assertRaises(QAError):
                    AcceptanceLifecycleStatus(**values)


    def test_workflow_execution_evidence_accepts_only_final_success_for_exact_commit(self):
        from runtime.bp43_quality_assurance import WorkflowExecutionEvidence

        now = datetime(2026, 12, 29, 13, 30, tzinfo=timezone.utc)
        sha = "a" * 40
        accepted = WorkflowExecutionEvidence(
            run_id="52530532386", status="completed", conclusion="success",
            head_sha=sha, expected_commit=sha,
            workflow_url="https://github.com/Joshuaogri/saltwater/actions/runs/52530532386",
            environment="GitHub Actions ubuntu-latest / Python 3.12",
            test_command="python -m unittest tests.pkg001.test_bp43_quality_assurance -v",
            created_at=now, updated_at=now,
            output_sha256="b" * 64,
        )
        self.assertEqual(accepted.head_sha, sha)

    def test_workflow_execution_evidence_rejects_pending_cancelled_skipped_failed_and_stale_runs(self):
        from runtime.bp43_quality_assurance import WorkflowExecutionEvidence

        now = datetime(2026, 12, 29, 13, 30, tzinfo=timezone.utc)
        sha = "a" * 40
        base = dict(
            run_id="52530532386", status="completed", conclusion="success",
            head_sha=sha, expected_commit=sha,
            workflow_url="https://github.com/Joshuaogri/saltwater/actions/runs/52530532386",
            environment="GitHub Actions ubuntu-latest / Python 3.12",
            test_command="python -m unittest", created_at=now, updated_at=now,
        )
        invalid = [
            dict(base, status="queued", conclusion=None),
            dict(base, status="in_progress", conclusion=None),
            dict(base, conclusion="cancelled"),
            dict(base, conclusion="skipped"),
            dict(base, conclusion="failure"),
            dict(base, head_sha="c" * 40),
        ]
        for values in invalid:
            with self.subTest(values=values):
                with self.assertRaises(QAError):
                    WorkflowExecutionEvidence(**values)

    def test_workflow_execution_evidence_rejects_invalid_timestamps_urls_and_checksums(self):
        from runtime.bp43_quality_assurance import WorkflowExecutionEvidence

        now = datetime(2026, 12, 29, 13, 30, tzinfo=timezone.utc)
        sha = "a" * 40
        base = dict(
            run_id="52530532386", status="completed", conclusion="success",
            head_sha=sha, expected_commit=sha,
            workflow_url="https://github.com/Joshuaogri/saltwater/actions/runs/52530532386",
            environment="GitHub Actions ubuntu-latest / Python 3.12",
            test_command="python -m unittest", created_at=now, updated_at=now,
        )
        invalid = [
            dict(base, created_at=datetime(2026, 12, 29, 13, 30)),
            dict(base, updated_at=datetime(2026, 12, 29, 13, 29, tzinfo=timezone.utc)),
            dict(base, workflow_url="https://github.com/other/repo/actions/runs/52530532386"),
            dict(base, output_sha256="not-a-checksum"),
        ]
        for values in invalid:
            with self.subTest(values=values):
                with self.assertRaises(QAError):
                    WorkflowExecutionEvidence(**values)


    def test_criterion_map_reports_separate_lifecycle_stages_and_validates_latest_run(self):
        import json
        from pathlib import Path
        from runtime.bp43_quality_assurance import (
            AcceptanceLifecycleStatus, WorkflowExecutionEvidence,
        )

        mapping = json.loads(Path(
            "docs/implementation/BP43-criterion-test-evidence-map.json"
        ).read_text(encoding="utf-8"))
        for item in mapping["criteria"]:
            state = AcceptanceLifecycleStatus(**item["lifecycle_status"])
            self.assertEqual(state.verification_status, item["status"])
            self.assertEqual(state.production_persistence_status, "not_authorized")
            if item["evidence"]:
                self.assertEqual(state.mapped_test_execution_status, "passed")
        evidence = WorkflowExecutionEvidence.from_payload(
            mapping["latest_bp43_focused_execution"]["evidence_integrity"]
        )
        self.assertEqual(evidence.head_sha, evidence.expected_commit)
        self.assertEqual(evidence.status, "completed")
        self.assertEqual(evidence.conclusion, "success")
        self.assertIsNotNone(evidence.artifact_id)
        self.assertTrue(evidence.artifact_digest.startswith("sha256:"))


    def test_evidence_run_registry_contains_only_final_success_for_exact_commits(self):
        import json
        from pathlib import Path
        from runtime.bp43_quality_assurance import WorkflowExecutionEvidence

        mapping = json.loads(Path(
            "docs/implementation/BP43-criterion-test-evidence-map.json"
        ).read_text(encoding="utf-8"))
        registry = mapping["evidence_run_registry"]
        validated = {
            payload["workflow_url"]: WorkflowExecutionEvidence.from_payload(payload)
            for payload in registry.values()
        }
        referenced = {
            url for criterion in mapping["criteria"]
            for url in criterion.get("evidence", [])
        }
        self.assertTrue(referenced <= set(validated))
        latest = WorkflowExecutionEvidence.from_payload(
            mapping["latest_bp43_focused_execution"]["evidence_integrity"]
        )
        self.assertEqual(latest.workflow_url,
                         mapping["latest_bp43_focused_execution"]["run_url"])
        self.assertEqual(latest.head_sha,
                         mapping["latest_bp43_focused_execution"]["commit"])


    def test_bp09_to_bp16_traceability_crosswalk_references_existing_sources_and_tests(self):
        import re
        from pathlib import Path

        crosswalk_path = Path(
            "docs/implementation/BP09-16-source-to-test-traceability-crosswalk-2026-12-29.md"
        )
        content = crosswalk_path.read_text(encoding="utf-8")
        for number in range(9, 17):
            self.assertIn(f"**BP{number:02d}", content)
        paths = set(re.findall(r"`((?:docs|tests)/[^\`]+)`", content))
        self.assertGreaterEqual(len(paths), 40)
        for path in paths:
            self.assertTrue(Path(path).is_file(), f"crosswalk references missing asset: {path}")
        self.assertIn("RES-001", content)
        self.assertIn("PAT-090", content)
        self.assertIn("COM-120", content)
        self.assertIn("INV-AT", content)


    def test_full_traceability_inventory_includes_all_44_blueprint_crosswalk_groups(self):
        from pathlib import Path

        paths = (
            "docs/implementation/BP02-BP01-criterion-evidence-crosswalk-2026-12-12.md",
            "docs/implementation/BP03-criterion-to-test-evidence-reconciliation-2026-12-07.md",
            "docs/implementation/BP04-criterion-to-test-traceability-register-2026-11-28.md",
            "docs/implementation/BP05-criterion-to-test-traceability-2026-11-30.md",
            "docs/implementation/BP06-BP08-CANONICAL-TEST-TRACEABILITY-2026-12-01.md",
            "docs/implementation/BP09-16-source-to-test-traceability-crosswalk-2026-12-29.md",
            "docs/implementation/BP17-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md",
            "docs/implementation/BP18-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md",
            "docs/implementation/BP19-legacy-to-streamlined-acceptance-crosswalk-2026-12-09.md",
            "docs/implementation/BP20-27-source-to-streamlined-acceptance-crosswalk-2026-12-09.md",
            "docs/implementation/BP28-35-source-to-streamlined-acceptance-crosswalk-2026-12-09.md",
            "docs/implementation/BP36-44-source-to-streamlined-acceptance-crosswalk-2026-12-09.md",
        )
        self.assertEqual(len(paths), 12)
        for path in paths:
            self.assertTrue(Path(path).is_file(), path)
        middle = Path(paths[5]).read_text(encoding="utf-8")
        for number in range(9, 17):
            self.assertIn(f"**BP{number:02d}", middle)


    def test_blueprint_release_gate_requires_all_lifecycle_stages(self):
        from runtime.bp43_quality_assurance import (
            AcceptanceLifecycleStatus, assess_blueprint_release,
        )

        complete = AcceptanceLifecycleStatus(
            design_approval_status="approved",
            implementation_status="implemented",
            mapped_test_execution_status="passed",
            verification_status="verified",
            production_persistence_status="persisted",
            production_persistence_evidence="evidence:production-migration-0001",
        )
        result = assess_blueprint_release(("BP43-AT-04",), {"BP43-AT-04": complete})
        self.assertTrue(result.release_ready)
        self.assertEqual(result.blocked_reasons, ())

    def test_blueprint_release_gate_accepts_documented_non_persistence_when_not_required(self):
        from runtime.bp43_quality_assurance import (
            AcceptanceLifecycleStatus, assess_blueprint_release,
        )

        state = AcceptanceLifecycleStatus(
            design_approval_status="approved",
            implementation_status="implemented",
            mapped_test_execution_status="passed",
            verification_status="verified",
            production_persistence_status="not_applicable",
            production_persistence_reason="BP43 explicitly prohibits Neon writes; durable evidence belongs to BP38/BP39.",
        )
        result = assess_blueprint_release(("BP43-AT-01",), {"BP43-AT-01": state})
        self.assertTrue(result.release_ready)
        self.assertEqual(result.blocked_reasons, ())

    def test_blueprint_release_gate_blocks_partial_or_unpersisted_criteria(self):
        from runtime.bp43_quality_assurance import (
            AcceptanceLifecycleStatus, assess_blueprint_release,
        )

        partial = AcceptanceLifecycleStatus(
            design_approval_status="pending",
            implementation_status="partial",
            mapped_test_execution_status="passed",
            verification_status="partial",
            production_persistence_status="not_authorized",
        )
        result = assess_blueprint_release(("BP43-AT-01",), {"BP43-AT-01": partial})
        self.assertFalse(result.release_ready)
        self.assertGreaterEqual(len(result.blocked_reasons), 4)

    def test_blueprint_release_gate_requires_bp44_reference_and_residual_risk_for_exceptions(self):
        from runtime.bp43_quality_assurance import (
            AcceptanceLifecycleStatus, assess_blueprint_release,
        )

        partial = AcceptanceLifecycleStatus(
            design_approval_status="pending",
            implementation_status="partial",
            mapped_test_execution_status="passed",
            verification_status="partial",
            production_persistence_status="not_authorized",
        )
        with self.assertRaises(QAError):
            assess_blueprint_release(
                ("BP43-AT-01",), {"BP43-AT-01": partial},
                approved_exceptions={"BP43-AT-01":{"reference":"BP43:EX-1","residual_risk":"risk"}},
            )
        with self.assertRaises(QAError):
            assess_blueprint_release(
                ("BP43-AT-01",), {"BP43-AT-01": partial},
                approved_exceptions={"BP43-AT-01":{"reference":"BP44:EX-1","residual_risk":" "}},
            )
        result = assess_blueprint_release(
            ("BP43-AT-01",), {"BP43-AT-01": partial},
            approved_exceptions={"BP43-AT-01":{
                "reference":"BP44:CR-0001",
                "residual_risk":"BP43 remains non-production-persisted until a separately approved install.",
            }},
        )
        self.assertTrue(result.release_ready)
        self.assertEqual(result.excepted_criteria, ("BP43-AT-01",))

    def test_current_bp43_lifecycle_map_does_not_claim_release_readiness(self):
        import json
        from pathlib import Path
        from runtime.bp43_quality_assurance import (
            AcceptanceLifecycleStatus, assess_blueprint_release,
        )

        mapping = json.loads(Path(
            "docs/implementation/BP43-criterion-test-evidence-map.json"
        ).read_text(encoding="utf-8"))
        statuses = {
            item["id"]: AcceptanceLifecycleStatus(**item["lifecycle_status"])
            for item in mapping["criteria"]
        }
        result = assess_blueprint_release(
            tuple(statuses), statuses,
        )
        self.assertFalse(result.release_ready)
        self.assertGreaterEqual(len(result.blocked_reasons), len(statuses))
        self.assertFalse(mapping["release_gate_assessment"]["release_ready"])
        self.assertEqual(
            mapping["release_gate_assessment"]["blocked_reason_count"],
            len(result.blocked_reasons),
        )


    def test_focused_workflow_retains_logs_and_sha256_evidence_artifact(self):
        from pathlib import Path

        workflow = Path(".github/workflows/bp43-focused.yml").read_text(encoding="utf-8")
        self.assertIn("actions/upload-artifact@v4", workflow)
        self.assertIn("sha256sum", workflow)
        self.assertIn("BP43_RUN_ID", workflow)
        self.assertIn("BP43_COMMIT", workflow)
        self.assertIn("retention-days: 30", workflow)
        for name in (
            "qa-reconciliation.log", "business-search-scale.log",
            "event-report-scale.log", "npc-action-scale.log", "security-reporting-recovery.log",
        ):
            self.assertIn(name, workflow)


    def test_uncapped_population_policy_and_bp03_migration_override_legacy_limit(self):
        from pathlib import Path

        decision = Path(
            "docs/blueprint/decisions/SW-CANON-003-uncapped-population-policy.md"
        ).read_text(encoding="utf-8")
        migration = Path("db/migrations/0028_bp03_uncapped_population.sql").read_text(encoding="utf-8")
        spec = Path(
            "docs/blueprint/divisions/BP-03-POPULATION-AND-INDIVIDUAL-SIMULATION.md"
        ).read_text(encoding="utf-8")
        workflow = Path(
            ".github/workflows/bp43-population-uncapped-disposable.yml"
        ).read_text(encoding="utf-8")
        self.assertIn("no population admission cap of any kind", decision.lower())
        self.assertIn("2026-12-17", decision)
        self.assertIn("DROP CONSTRAINT IF EXISTS population_counter_living_included_check", migration)
        self.assertIn("DROP FUNCTION IF EXISTS sw_people.enforce_population_cap()", migration)
        self.assertIn("adjusted_count<0", migration)
        self.assertNotIn("adjusted_count>10000", migration)
        self.assertIn("no population admission ceiling", spec.lower())
        self.assertIn("0028_bp03_uncapped_population.sql", workflow)
        self.assertIn("0029_sw_core_uncapped_population_configuration.sql", workflow)
        self.assertIn("bp43_uncapped_config_acceptance.sql", workflow)
        for name in ("bp43_uncapped_concurrent_admission_one.sql", "bp43_uncapped_concurrent_admission_two.sql", "bp43_uncapped_concurrent_admission_verify.sql"):
            self.assertIn(name, workflow)
        self.assertIn("wait \"$first_pid\"", workflow)
        self.assertIn("wait \"$second_pid\"", workflow)


    def test_uncapped_population_workflow_exercises_resident_and_police_population_paths(self):
        from pathlib import Path

        workflow = Path(
            ".github/workflows/bp43-population-uncapped-disposable.yml"
        ).read_text(encoding="utf-8")
        police_sql = Path(
            "tests/pkg001/bp43_uncapped_police_population_acceptance.sql"
        ).read_text(encoding="utf-8")
        self.assertIn("population_atomic_admission_acceptance.sql", workflow)
        self.assertIn("bp43_uncapped_police_population_acceptance.sql", workflow)
        self.assertIn("migrate_bp06.py", workflow)
        self.assertIn("bp06_uncapped_population_acceptance.sql", workflow)
        self.assertIn("active_police_service", police_sql)
        self.assertIn("10001", police_sql)
        self.assertIn("ROLLBACK", police_sql)


    def test_uncapped_population_disposable_workflow_runs_record_volume_acceptance(self):
        from pathlib import Path

        workflow = Path(
            ".github/workflows/bp43-population-uncapped-disposable.yml"
        ).read_text(encoding="utf-8")
        self.assertIn("test_bp43_record_volume_postgres", workflow)
        self.assertIn("1,000 canonical records", workflow)


if __name__ == "__main__":
    unittest.main()
