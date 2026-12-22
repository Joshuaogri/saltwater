"""Reconcile all 120 BP16 criteria into reproducible BP43 QA records."""
from datetime import datetime, timezone
from pathlib import Path
import re
import unittest

from runtime.bp43_quality_assurance import (
    QARegister, TestDefinition, TestResult, ResultStatus,
)

LEDGER = Path("docs/blueprint/divisions/BP-16-INV-AT-RECONCILIATION.md")
EVIDENCE = Path("docs/implementation/BP16-BP43-criterion-evidence-register-2026-12-09.md")

RUNS = {
    "51122979195": {
        "commit": "60005a370b569d79f2b0e69f40b8bffb9986776f",
        "environment": "current-main disposable PostgreSQL BP15/BP16 with all seven neutral NPC dialogue templates and identity-canary rejection",
        "executed_at": datetime(2026, 12, 22, 17, 27, 21, tzinfo=timezone.utc),
    },
    "51122491313": {
        "commit": "8be118ddeafb40b7cb10364f6960149f30839e3c",
        "environment": "current-main disposable PostgreSQL BP15/BP16 owner integration, 218 focused tests, exhaustive NPC dialogue identity noninterference, migration checksum verification",
        "executed_at": datetime(2026, 12, 22, 17, 25, 8, tzinfo=timezone.utc),
    },
    "51122290999": {
        "commit": "28fd5b55c76154934365d94bb1acef2df9e13bbe",
        "environment": "current-main disposable PostgreSQL BP15/BP16 plus neutral NPC dialogue and non-disclosure acceptance",
        "executed_at": datetime(2026, 12, 22, 17, 24, 14, tzinfo=timezone.utc),
    },
    "51120003882": {
        "commit": "3c6b3cf18ad0688063b47d40642be6b021c74a57",
        "environment": "current-main disposable PostgreSQL BP15/BP16 BP14 source exclusion, NPC injection eligibility and protected output boundary tests",
        "executed_at": datetime(2026, 12, 22, 17, 13, 56, tzinfo=timezone.utc),
    },
    "51119144540": {
        "commit": "74ac35a3ae1c5dbdb6f57476fcbb235ad24617df",
        "environment": "current-main disposable PostgreSQL BP15/BP16 plus full BP16 shared-output and cumulative-query access tests",
        "executed_at": datetime(2026, 12, 22, 17, 10, 10, tzinfo=timezone.utc),
    },
    "51117102938": {
        "commit": "1f20550967301f92871d9be0138aa486746df5d4",
        "environment": "current-main disposable PostgreSQL BP02 full package import, all-100 spatial identity resolution and idempotent repeat import",
        "executed_at": datetime(2026, 12, 22, 17, 1, 9, tzinfo=timezone.utc),
    },
    "51118069279": {
        "commit": "e1c107344fdb0e0575f44ae2d915c7afb174edda",
        "environment": "current-main disposable PostgreSQL BP15/BP16/BP03/BP42 event lineage, causation, correlation and replay acceptance",
        "executed_at": datetime(2026, 12, 22, 17, 5, 23, tzinfo=timezone.utc),
    },
    "51117270609": {
        "commit": "042b71c107ed208153a0c0dd630138ca90c4d852",
        "environment": "current-main disposable PostgreSQL BP15/BP16/BP03/BP42 integration with source-correction, event provenance and report-chain acceptance",
        "executed_at": datetime(2026, 12, 22, 17, 1, 53, tzinfo=timezone.utc),
    },
    "51116189998": {
        "commit": "72c4919caaba9fdcfdad1bc20d73198cda971afc",
        "environment": "current-main disposable PostgreSQL BP15/BP16 plus BP03/BP42 owner integration, handover restore and search safety",
        "executed_at": datetime(2026, 12, 22, 16, 57, 4, tzinfo=timezone.utc),
    },
    "51115313342": {
        "commit": "f1184ff728715ccfe61a0ae0f7ee175b2ecc609e",
        "environment": "current-main disposable PostgreSQL BP15/BP16 plus BP03 person-promotion and BP42 player-binding owner integration",
        "executed_at": datetime(2026, 12, 22, 16, 53, 6, tzinfo=timezone.utc),
    },
    "51108222514": {
        "commit": "3071b81dfcd8fae4674513ef301a599d70b10c13",
        "environment": "current-main disposable PostgreSQL BP15/BP16 correction, atomic rollback, canonical scene, multi-scene and source provenance acceptance",
        "executed_at": datetime(2026, 12, 22, 16, 21, 43, tzinfo=timezone.utc),
    },
    "51108068652": {
        "commit": "3477c3f0f3af6cb7bcb36648e3c282232e1e9b12",
        "environment": "current-main disposable PostgreSQL BP15/BP16 source-withdrawal policy and audit acceptance",
        "executed_at": datetime(2026, 12, 22, 16, 21, 4, tzinfo=timezone.utc),
    },
    "51106279481": {
        "commit": "2c557c8291d2124ea0ac0c3b627005979bfd3ac6",
        "environment": "current-main disposable PostgreSQL BP15/BP16 persistence and contradictory-time round-trip acceptance",
        "executed_at": datetime(2026, 12, 22, 16, 13, 21, tzinfo=timezone.utc),
    },
    "51105700451": {
        "commit": "01cee1302c73e8cc2fbb99985be3e7253c54ee1c",
        "environment": "current-main disposable PostgreSQL BP15/BP16 persistence, report provenance and compact evidence verification",
        "executed_at": datetime(2026, 12, 22, 16, 10, 53, tzinfo=timezone.utc),
    },
    "51103489411": {
        "commit": "208b09991e9c80e33d124185dba2eccb3f3ffc64",
        "environment": "current-main disposable PostgreSQL BP15/BP16 persistence and scene-location acceptance",
        "executed_at": datetime(2026, 12, 22, 16, 1, 19, tzinfo=timezone.utc),
    },
    "49656727537": {
        "commit": "be2aee4a36fc296c6b7f8d00cf090a62b4dcf7ab",
        "environment": "fast-investigation, fast-runtime-orchestration and NPC action tests",
        "executed_at": datetime(2026, 12, 15, 21, 53, 57, tzinfo=timezone.utc),
    },
    "49653250433": {
        "commit": "cd1f15723ccbfff073691635b81d392c9c8347cb",
        "environment": "fast-investigation and runtime-orchestration",
        "executed_at": datetime(2026, 12, 15, 21, 36, 31, tzinfo=timezone.utc),
    },
    "49653810950": {
        "commit": "d9a2f22d3a4709e967c6df89ac61fa8c983aa336",
        "environment": "BP41 focused mailbox verification",
        "executed_at": datetime(2026, 12, 15, 21, 38, 48, tzinfo=timezone.utc),
    },
    "48894116960": {
        "commit": "2798ac79f0f2e6ff59a8ff9e3fafb8d108f57c5f",
        "environment": "BP42-focused",
        "executed_at": datetime(2026, 12, 11, 23, 1, 18, tzinfo=timezone.utc),
    },
    "48892969385": {
        "commit": "d8ea907d7ce8d142407c2ce210b814236c7bff1d",
        "environment": "fast-investigation-job",
        "executed_at": datetime(2026, 12, 11, 22, 52, 45, tzinfo=timezone.utc),
    },
    "48888582106": {
        "commit": "12c3301dcfebd39d92d08c30f0ca42ce50503ead",
        "environment": "fast-feedback (fast-investigation and time-scheduling jobs)",
        "executed_at": datetime(2026, 12, 11, 22, 29, 13, tzinfo=timezone.utc),
    },
    "48426835038": {
        "commit": "6f44b926a900dc8f412b9c5e8e2f3165b65ea526",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 23, 6, 3, tzinfo=timezone.utc),
    },
    "48425386178": {
        "commit": "e9563b8fdaa481f91e8a8dc74b93b191851b001d",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 22, 56, 36, tzinfo=timezone.utc),
    },
    "48423925016": {
        "commit": "90aa0d15addd6f8c67a78c663bcaa191845e66a9",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 22, 48, 32, tzinfo=timezone.utc),
    },
    "48414981823": {
        "commit": "59d821b744e279ad3aa4eb725f9a12c5e985fad4",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 21, 58, 0, tzinfo=timezone.utc),
    },
        "48407186657": {
        "commit": "665b0ee97e4862bfe81bfec8cd9583f70179815a",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 21, 16, 16, tzinfo=timezone.utc),
    },
    "48406068536": {
        "commit": "b662d733af6a2008ae2fa79a287aaaf70ee976dc",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 21, 10, 32, tzinfo=timezone.utc),
    },
    "48397520072": {
        "commit": "9d6c7cbe33d318db15eb200ad6e248cda9c29098",
        "environment": "fast-investigation-job",
        "executed_at": datetime(2026, 12, 9, 20, 25, 42, tzinfo=timezone.utc),
    },
    "48394332141": {
        "commit": "0210762f77789073808fee1a6736e8a9648cd2b3",
        "environment": "fast-investigation-job",
        "executed_at": datetime(2026, 12, 9, 20, 9, 42, tzinfo=timezone.utc),
    },
    "48393669339": {
        "commit": "167f3d4614f6475c5d2bd3d49b39c76b101f13e8",
        "environment": "fast-investigation-job",
        "executed_at": datetime(2026, 12, 9, 20, 6, 14, tzinfo=timezone.utc),
    },
    "48391742860": {
        "commit": "12f73d2761a436cb54979dd64ac91734fd4e8803",
        "environment": "fast-investigation-job",
        "executed_at": datetime(2026, 12, 9, 19, 56, 21, tzinfo=timezone.utc),
    },
    "48388971191": {
        "commit": "06810936d333b7037a220e6eab25f757986e4a53",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 19, 42, 54, tzinfo=timezone.utc),
    },
    "48313713892": {
        "commit": "daed11416901d58d9879f550f8f694aec3525726",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 13, 34, 46, 276925, tzinfo=timezone.utc),
    },
    "48323605510": {
        "commit": "6a07f3561d3a8f5e326e4faa0f31f662238c0d66",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 14, 25, 14, tzinfo=timezone.utc),
    },
    "48324022268": {
        "commit": "f9abc5701cea5ab03a0a7535bcacc559fe6968bf",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 14, 27, 17, tzinfo=timezone.utc),
    },
    "48317298018": {
        "commit": "6c15a2dd0c93ff8c9c061eb5d7b380606a391615",
        "environment": "fast-feedback",
        "executed_at": datetime(2026, 12, 9, 13, 53, 9, tzinfo=timezone.utc),
    },
    "48317884172": {
        "commit": "49f70c70ae6d3be7e38310293e673a72f724d52e",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 13, 56, 16, tzinfo=timezone.utc),
    },
    "48379924388": {
        "commit": "cc1c17538c08c61d77ef8c00e2a318e704aa7ddf",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 18, 56, 41, tzinfo=timezone.utc),
    },
    "48381232274": {
        "commit": "14ed6edfacb289f26a6a56f95ad4c4a9b8fb3402",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 19, 3, 11, tzinfo=timezone.utc),
    },
    "48380502169": {
        "commit": "072f8fac1c63a90bedeb652793331eeb7bc046e8",
        "environment": "disposable-postgres",
        "executed_at": datetime(2026, 12, 9, 18, 59, 39, tzinfo=timezone.utc),
    },
    "48380256358": {
        "commit": "000fb9d888244e5a40ef9861cb1ca5da89822fb7",
        "environment": "fast-investigation-job",
        "executed_at": datetime(2026, 12, 9, 18, 58, 24, tzinfo=timezone.utc),
    },
}


def split_markdown_row(line):
    """Split a Markdown table row while respecting escaped literal pipes."""
    body = line.strip()
    if body.startswith("|"):
        body = body[1:]
    if body.endswith("|"):
        body = body[:-1]
    cells, current, escaped = [], [], False
    for char in body:
        if char == "|" and not escaped:
            cells.append("".join(current).strip())
            current = []
            continue
        current.append(char)
        if char == "\\" and not escaped:
            escaped = True
        else:
            escaped = False
    cells.append("".join(current).strip())
    return cells


def criterion_rows(path, prefix):
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.startswith("| " + prefix):
            continue
        cells = split_markdown_row(line)
        if len(cells) >= 5:
            rows.append(cells)
    return rows


def build_bp43_register():
    ledger_rows = criterion_rows(LEDGER, "INV-AT-")
    evidence_rows = criterion_rows(EVIDENCE, "BP43-BP16-INV-")
    if len(ledger_rows) != 120 or len(evidence_rows) != 120:
        raise AssertionError("BP16/BP43 evidence must cover exactly 120 criteria")

    ledger_by_id = {row[0]: row for row in ledger_rows}
    qa = QARegister()
    required = []
    for row in evidence_rows:
        evidence_id, criterion_cell, disposition, implementation, execution, reason = row[:6]
        criterion_id = criterion_cell.split(" — ", 1)[0]
        if criterion_id not in ledger_by_id:
            raise AssertionError(f"unknown BP16 criterion {criterion_id}")
        canonical = ledger_by_id[criterion_id]
        if disposition != canonical[2].replace("*", ""):
            raise AssertionError(f"{criterion_id} BP43 disposition differs from canonical ledger")
        test_id = evidence_id
        required.append(test_id)
        description = canonical[1]
        qa.register(TestDefinition(
            test_id=test_id,
            version="1",
            owner_division="BP16",
            requirement_refs=(criterion_id,),
            description=description,
        ))
        if disposition == "PASS":
            match = re.search(r"(?:runs/|run\s+)(\d+)", execution, re.IGNORECASE)
            if match is None or match.group(1) not in RUNS:
                raise AssertionError(f"{criterion_id} PASS lacks a known successful workflow run or passing focused job")
            run = RUNS[match.group(1)]
            result = TestResult(
                test_id=test_id, test_version="1", commit=run["commit"],
                environment=run["environment"], status=ResultStatus.PASS,
                expected="The complete criterion-specific behaviour is accepted.",
                actual="The criterion-specific test evidence passed.",
                evidence_ref=execution, actor="GitHub Actions",
                executed_at=run["executed_at"],
            )
        else:
            if not reason:
                raise AssertionError(f"{criterion_id} non-pass must state its scope or remaining work")
            status = (ResultStatus.PARTIAL if disposition == "PARTIAL"
                      else ResultStatus.NOT_APPLICABLE if disposition == "NOT APPLICABLE"
                      else ResultStatus.BLOCKED)
            result = TestResult(
                test_id=test_id, test_version="1",
                commit="07186e1099cd8ddde211d28129f0457c5ce1062f",
                environment="BP43-simplified-scope",
                status=status,
                expected="The simplified active criterion is implemented and reproducibly accepted.",
                actual=f"{disposition}: not recorded as a complete PASS.",
                evidence_ref=None, actor="BP43 scope reconciliation",
                executed_at=datetime(2026, 12, 9, 21, 35, tzinfo=timezone.utc),
                reason=reason,
            )
        qa.record(result)

    if len(set(required)) != 120:
        raise AssertionError("BP43 evidence IDs must be unique")
    summary = qa.summary(tuple(required))
    return qa, summary


class BP16BP43EvidenceReconciliationTests(unittest.TestCase):
    def test_every_original_criterion_has_a_bp43_record_and_explicit_disposition(self):
        qa, summary = build_bp43_register()
        self.assertEqual(summary.total, 120)
        self.assertEqual(summary.passed, 110)
        self.assertEqual(summary.partial, 1)
        self.assertEqual(summary.blocked, 0)
        self.assertEqual(summary.not_applicable, 9)
        self.assertEqual(summary.incomplete, 0)
        self.assertFalse(summary.release_ready)
        self.assertEqual(len(qa.results()), 120)

    def test_all_passes_reference_reproducible_successful_workflows(self):
        qa, _ = build_bp43_register()
        passed = [result for result in qa.results() if result.status == ResultStatus.PASS]
        self.assertEqual(len(passed), 110)
        self.assertTrue(all(result.evidence_ref and result.commit in {
            value["commit"] for value in RUNS.values()
        } for result in passed))

    def test_npc_dialogue_indirect_identity_noninterference_has_reproducible_evidence(self):
        row = next(x for x in criterion_rows(EVIDENCE, "BP43-BP16-INV-")
                   if x[0] == "BP43-BP16-INV-077")
        self.assertEqual(row[2], "PASS")
        self.assertIn("test_every_npc_dialogue_template_is_identity_noninterfering", row[3])
        self.assertIn("51122491313", row[4])
        qa, _ = build_bp43_register()
        result = next(x for x in qa.results() if x.test_id == "BP43-BP16-INV-077")
        self.assertEqual(result.status, ResultStatus.PASS)
        self.assertEqual(result.commit, RUNS["51122491313"]["commit"])

    def test_bp20_durable_authorised_progression_has_reproducible_evidence(self):
        row = next(x for x in criterion_rows(EVIDENCE, "BP43-BP16-INV-")
                   if x[0] == "BP43-BP16-INV-053")
        self.assertEqual(row[2], "PASS")
        self.assertIn("test_bp20_surveillance_progress_is_durable_authorised_and_coverage_bounded", row[3])
        self.assertIn("48426835038", row[4])
        qa, _ = build_bp43_register()
        result = next(x for x in qa.results() if x.test_id == "BP43-BP16-INV-053")
        self.assertEqual(result.status, ResultStatus.PASS)
        self.assertEqual(result.commit, RUNS["48426835038"]["commit"])

    def test_bp20_coverage_absence_boundary_has_reproducible_evidence(self):
        row = next(x for x in criterion_rows(EVIDENCE, "BP43-BP16-INV-")
                   if x[0] == "BP43-BP16-INV-054")
        self.assertEqual(row[2], "PASS")
        self.assertIn("test_bp20_coverage_reports_unknown_without_coverage_or_observation", row[3])
        self.assertIn("48425386178", row[4])
        qa, _ = build_bp43_register()
        result = next(x for x in qa.results() if x.test_id == "BP43-BP16-INV-054")
        self.assertEqual(result.status, ResultStatus.PASS)
        self.assertEqual(result.commit, RUNS["48425386178"]["commit"])

    def test_tick_based_deadline_criterion_has_reproducible_player_facing_evidence(self):
        row = next(x for x in criterion_rows(EVIDENCE, "BP43-BP16-INV-")
                   if x[0] == "BP43-BP16-INV-103")
        self.assertEqual(row[2], "PASS")
        self.assertIn("task_deadline_status", row[3])
        self.assertIn("test_show_uses_canonical_simulation_tick", row[3])
        self.assertIn("48423925016", row[4])
        qa, _ = build_bp43_register()
        result = next(x for x in qa.results() if x.test_id == "BP43-BP16-INV-103")
        self.assertEqual(result.status, ResultStatus.PASS)
        self.assertEqual(result.commit, RUNS["48423925016"]["commit"])

    def test_decision_owner_registry_reader_has_reproducible_typed_version_evidence(self):
        row = next(x for x in criterion_rows(EVIDENCE, "BP43-BP16-INV-")
                   if x[0] == "BP43-BP16-INV-031")
        self.assertEqual(row[2], "PASS")
        self.assertIn("make_decision_source_version_reader", row[3])
        self.assertIn("test_decision_source_version_reader_resolves_typed_bp17_bp27_owner_versions", row[3])
        self.assertIn("48892969385", row[4])

    def test_bp16_handover_pass_is_based_on_current_main_snapshot_restore_not_bp39_checkpoint(self):
        row = next(x for x in criterion_rows(EVIDENCE, "BP43-BP16-INV-")
                   if x[0] == "BP43-BP16-INV-099")
        self.assertEqual(row[2], "PASS")
        self.assertIn("51116189998", row[4])
        self.assertIn("BP39 world checkpoints are a separate owner feature", row[5])

    def test_partial_and_out_of_scope_criteria_are_not_promoted_to_pass(self):
        qa, _ = build_bp43_register()
        partial = [result for result in qa.results() if result.status == ResultStatus.PARTIAL]
        not_applicable = [result for result in qa.results() if result.status == ResultStatus.NOT_APPLICABLE]
        blocked = [result for result in qa.results() if result.status == ResultStatus.BLOCKED]
        self.assertEqual(len(partial), 1)
        self.assertEqual(len(not_applicable), 9)
        self.assertEqual(blocked, [])
        self.assertTrue(all(result.reason and not result.evidence_ref
            for result in (*partial, *not_applicable)))


if __name__ == "__main__":
    unittest.main()
