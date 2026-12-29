#!/usr/bin/env python3
"""Audit active population-admission ceilings across Saltwater's tracked repository.

Immutable historical records are retained and classified, not treated as active
policy. The legacy BP03 bootstrap is accepted only when the subsequent BP03 and
SW_CORE retirement migrations neutralise its former ceiling.
"""
import json
import re
import subprocess
from pathlib import Path

TEXT_EXTENSIONS = {
    ".md", ".py", ".sql", ".json", ".jsonc", ".yml", ".yaml", ".ts",
    ".tsx", ".js", ".mjs", ".sh", ".toml", ".ini", ".txt", ".csv",
    ".html", ".css",
}
LEGACY = "db/migrations/0009_bp03_person_population_foundation.sql"
BP03_RETIRE = "db/migrations/0028_bp03_uncapped_population.sql"
CORE_RETIRE = "db/migrations/0029_sw_core_uncapped_population_configuration.sql"
POLICY = "docs/blueprint/decisions/SW-CANON-003-uncapped-population-policy.md"
ACTIVE_ROOTS = ("api/", "runtime/", "scripts/", "db/domain-migrations/", "db/migrations/", "tests/", ".github/workflows/")
FORBIDDEN = [
    re.compile(r"adjusted_count\s*>\s*10_?000", re.I),
    re.compile(r"CREATE\s+TRIGGER\s+population_cap_guard", re.I),
    re.compile(r"CREATE\s+FUNCTION\s+sw_people\.enforce_population_cap", re.I),
    re.compile(r"(?:population|resident|living_person)_count\s*>=?\s*10_?000", re.I),
    re.compile(r"10_?000\s*<=?\s*(?:population|resident|living_person)_count", re.I),
]
CLAIM = re.compile(
    r"(?:population|living people|living person|residents?).{0,100}"
    r"(?:cap|ceiling|maximum|limit|hard stop).{0,100}(?:10,000|10000|10_000)"
    r"|(?:cap|ceiling|maximum|limit|hard stop).{0,100}"
    r"(?:10,000|10000|10_000).{0,100}(?:population|living people|living person|residents?)",
    re.I,
)
HISTORICAL = re.compile(
    r"\b(former|formerly|historical|superseded|legacy|obsolete|retired|"
    r"no longer applies|not current|old rule)\b", re.I
)
NEGATED = re.compile(
    r"\b(no|not|without|does not|do not|never|cannot|can't|must not|neither)\b"
    r".{0,70}\b(cap|ceiling|maximum|limit|hard stop)\b|\b(uncapped|unlimited admission)\b",
    re.I,
)


def main():
    names = [n for n in subprocess.check_output(
        ["git", "ls-files", "-z"], text=True
    ).split("\0") if n]
    contents, scanned = {}, 0
    for name in names:
        path = Path(name)
        if path.suffix.lower() not in TEXT_EXTENSIONS:
            continue
        try:
            contents[name] = path.read_text(encoding="utf-8")
            scanned += 1
        except (UnicodeDecodeError, OSError):
            continue

    migration_checks = {
        "legacy_bootstrap_is_present": LEGACY in contents,
        "bp03_removes_old_counter_check": "DROP CONSTRAINT IF EXISTS population_counter_living_included_check" in contents.get(BP03_RETIRE, ""),
        "bp03_removes_old_trigger_and_function": (
            "DROP TRIGGER IF EXISTS population_cap_guard" in contents.get(BP03_RETIRE, "")
            and "DROP FUNCTION IF EXISTS sw_people.enforce_population_cap()" in contents.get(BP03_RETIRE, "")
        ),
        "sw_core_retires_legacy_limit": (
            "ALTER COLUMN living_population_limit DROP NOT NULL" in contents.get(CORE_RETIRE, "")
            and "SET living_population_limit=NULL" in contents.get(CORE_RETIRE, "")
        ),
        "binding_policy_is_uncapped": "no population admission cap of any kind" in contents.get(POLICY, "").lower(),
    }

    active_code = []
    for name, content in contents.items():
        if not name.startswith(ACTIVE_ROOTS) or name in {LEGACY, BP03_RETIRE, CORE_RETIRE, "scripts/audit_population_cap_policy.py"}:
            continue
        for line_no, line in enumerate(content.splitlines(), 1):
            if "assertNotIn(" in line or "assert_not_in(" in line:
                continue
            if any(pattern.search(line) for pattern in FORBIDDEN):
                active_code.append({"path": name, "line": line_no, "text": line.strip()[:400]})

    doc_conflicts = []
    for name, content in contents.items():
        if not (name.startswith(("docs/", "website/")) or name == "README.md"):
            continue
        lines = content.splitlines()
        for index, line in enumerate(lines):
            if not CLAIM.search(line):
                continue
            context = "\n".join(lines[max(0, index - 2):min(len(lines), index + 3)])
            if HISTORICAL.search(context) or NEGATED.search(context):
                continue
            doc_conflicts.append({
                "path": name, "line": index + 1, "text": line.strip()[:500],
                "context": [x.strip()[:500] for x in lines[max(0, index - 2):min(len(lines), index + 3)]],
            })

    errors = []
    if not all(migration_checks.values()):
        errors.append({"type": "migration_chain", "checks": migration_checks})
    if active_code:
        errors.append({"type": "active_code_enforcement", "findings": active_code})
    if doc_conflicts:
        errors.append({"type": "unqualified_document_claims", "findings": doc_conflicts})

    report = {
        "policy": "No population admission cap of any kind",
        "branch": subprocess.check_output(["git", "branch", "--show-current"], text=True).strip(),
        "tracked_text_files_scanned": scanned,
        "legacy_migration_0009": "immutable historical bootstrap; its cap is removed by migration 0028",
        "migration_chain_checks": migration_checks,
        "active_code_enforcement_count": len(active_code),
        "unqualified_document_cap_claim_count": len(doc_conflicts),
        "error_count": len(errors),
        "errors": errors,
    }
    out = Path("build/population-policy-audit")
    out.mkdir(parents=True, exist_ok=True)
    (out / "population-policy-audit.json").write_text(
        json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )
    print(json.dumps({k: report[k] for k in (
        "policy", "branch", "tracked_text_files_scanned", "legacy_migration_0009",
        "migration_chain_checks", "active_code_enforcement_count",
        "unqualified_document_cap_claim_count", "error_count",
    )}, indent=2))
    if errors:
        for error in errors:
            print(json.dumps(error, ensure_ascii=False))
        raise SystemExit(1)


if __name__ == "__main__":
    main()
