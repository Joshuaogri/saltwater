"""Verify BP43's registered GitHub Actions evidence against the live GitHub API."""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

API_ROOT = "https://api.github.com/repos/Joshuaogri/saltwater"


def get_json(url: str, token: str) -> dict:
    request = Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "Authorization": f"Bearer {token}",
            "X-GitHub-Api-Version": "2022-11-28",
            "User-Agent": "saltwater-bp43-evidence-verifier",
        },
    )
    try:
        with urlopen(request, timeout=30) as response:
            return json.load(response)
    except (HTTPError, URLError, TimeoutError) as exc:
        raise RuntimeError(f"GitHub evidence request failed for {url}: {exc}") from exc


def verify_registry(registry: dict, token: str) -> dict:
    verified = []
    for run_id, expected in sorted(registry.items(), key=lambda item: int(item[0])):
        run = get_json(f"{API_ROOT}/actions/runs/{run_id}", token)
        checks = {
            "run_id": str(run.get("id")) == run_id,
            "completed": run.get("status") == "completed",
            "success": run.get("conclusion") == "success",
            "main_branch": run.get("head_branch") == "main",
            "commit": run.get("head_sha") == expected.get("expected_commit") == expected.get("head_sha"),
            "url": run.get("html_url") == expected.get("workflow_url"),
            "created_at": run.get("created_at") == expected.get("created_at"),
            "updated_at": run.get("updated_at") == expected.get("updated_at"),
        }
        if not all(checks.values()):
            failed = [name for name, passed in checks.items() if not passed]
            raise RuntimeError(f"BP43 run {run_id} failed live evidence checks: {', '.join(failed)}")

        artifact_verified = False
        if expected.get("artifact_id") is not None:
            artifact_payload = get_json(
                f"{API_ROOT}/actions/runs/{run_id}/artifacts?per_page=100", token
            )
            matches = [
                item for item in artifact_payload.get("artifacts", [])
                if item.get("id") == expected["artifact_id"]
            ]
            if len(matches) != 1:
                raise RuntimeError(f"BP43 run {run_id} artifact ID is missing or ambiguous")
            artifact = matches[0]
            artifact_checks = {
                "name": artifact.get("name") == expected.get("artifact_name"),
                "digest": artifact.get("digest") == expected.get("artifact_digest"),
                "not_expired": artifact.get("expired") is False,
                "expiry": artifact.get("expires_at") == expected.get("artifact_expires_at"),
                "nonempty": int(artifact.get("size_in_bytes", 0)) > 0,
            }
            if not all(artifact_checks.values()):
                failed = [name for name, passed in artifact_checks.items() if not passed]
                raise RuntimeError(
                    f"BP43 run {run_id} artifact failed live checks: {', '.join(failed)}"
                )
            artifact_verified = True

        verified.append({
            "run_id": run_id,
            "commit": run["head_sha"],
            "verified": True,
            "artifact_verified": artifact_verified,
        })

    return {
        "repository": "Joshuaogri/saltwater",
        "verified_run_count": len(verified),
        "artifact_verified_run_count": sum(item["artifact_verified"] for item in verified),
        "results": verified,
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--map",
        default="docs/implementation/BP43-criterion-test-evidence-map.json",
    )
    parser.add_argument("--output", default="build/bp43-evidence/live-evidence-verification.json")
    args = parser.parse_args()

    token = os.environ.get("GH_TOKEN")
    if not token:
        raise SystemExit("GH_TOKEN is required for live GitHub evidence verification")

    data = json.loads(Path(args.map).read_text(encoding="utf-8"))
    report = verify_registry(data["evidence_run_registry"], token)
    output = Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(
        f"Verified {report['verified_run_count']} successful workflow runs; "
        f"{report['artifact_verified_run_count']} retained artifacts verified."
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
