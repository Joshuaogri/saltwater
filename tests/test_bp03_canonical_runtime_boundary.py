from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
SCAN_ROOTS = ("runtime", "api", "mcp-worker/src")
LEGACY_FIXTURE_ALLOWLIST = {
    "runtime/sw_db_001_resident_residence_materializer.py",
}


class BP03CanonicalRuntimeBoundaryTests(unittest.TestCase):
    def test_active_runtime_sources_do_not_query_legacy_people_schema(self):
        violations = []
        for root_name in SCAN_ROOTS:
            root = ROOT / root_name
            if not root.exists():
                continue
            for path in root.rglob("*"):
                if not path.is_file() or path.suffix not in {".py", ".ts", ".js"}:
                    continue
                relative = path.relative_to(ROOT).as_posix()
                if relative in LEGACY_FIXTURE_ALLOWLIST:
                    continue
                source = path.read_text(encoding="utf-8", errors="replace")
                for line_number, line in enumerate(source.splitlines(), 1):
                    if "sw_people." in line:
                        violations.append(f"{relative}:{line_number}: {line.strip()}")
        self.assertEqual(
            violations,
            [],
            "Active runtime code must use canonical BP03; only the disposable SW-DB-001 fixture is allowlisted:\n"
            + "\n".join(violations),
        )


if __name__ == "__main__":
    unittest.main()
