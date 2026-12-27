import unittest
from unittest.mock import patch

from scripts.neon_target_guard import (
    EXPECTED_BRANCH_ID, EXPECTED_ENDPOINT_ID, EXPECTED_PROJECT_ID,
    TargetGuardError, verify_provider_target,
)


class Response:
    def __init__(self, payload):
        import json
        self.payload = json.dumps(payload).encode()
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def read(self):
        return self.payload


class NeonTargetGuardTests(unittest.TestCase):
    def setUp(self):
        self.database_url = (
            "postgresql://migration:secret@ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech/neondb"
            "?sslmode=require"
        )
        self.branch = {
            "branch": {
                "id": EXPECTED_BRANCH_ID,
                "project_id": EXPECTED_PROJECT_ID,
                "name": "production",
                "current_state": "ready",
            }
        }
        self.endpoints = {
            "endpoints": [{
                "id": EXPECTED_ENDPOINT_ID,
                "project_id": EXPECTED_PROJECT_ID,
                "branch_id": EXPECTED_BRANCH_ID,
                "host": "ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech",
                "type": "read_write",
                "current_state": "active",
                "disabled": False,
                "pooler_enabled": False,
            }]
        }

    def test_accepts_exact_provider_attested_direct_production_target(self):
        responses = [Response(self.branch), Response(self.endpoints)]
        def opener(*args, **kwargs):
            return responses.pop(0)
        result = verify_provider_target(self.database_url, "not-a-real-key", opener)
        self.assertEqual(result["branch_id"], EXPECTED_BRANCH_ID)
        self.assertEqual(result["endpoint_id"], EXPECTED_ENDPOINT_ID)
        self.assertEqual(result["connection_mode"], "direct")

    def test_accepts_provider_endpoint_when_compute_is_idle_or_suspended(self):
        idle = {"endpoints": [{**self.endpoints["endpoints"][0], "current_state": "idle"}]}
        responses = [Response(self.branch), Response(idle)]
        result = verify_provider_target(
            self.database_url, "not-a-real-key",
            lambda *args, **kwargs: responses.pop(0),
        )
        self.assertEqual(result["connection_mode"], "direct")

    def test_accepts_exact_provider_attested_libpq_connection_string(self):
        dsn = (
            "host=ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech "
            "dbname=neondb user=migration password=secret sslmode=require"
        )
        responses = [Response(self.branch), Response(self.endpoints)]
        result = verify_provider_target(
            dsn, "not-a-real-key", lambda *args, **kwargs: responses.pop(0)
        )
        self.assertEqual(result["database"], "neondb")
        self.assertEqual(result["endpoint_id"], EXPECTED_ENDPOINT_ID)

    def test_rejects_pooled_libpq_connection_string(self):
        dsn = (
            "host=ep-rough-shadow-bdexbsy3-pooler.c-8.us-east-2.aws.neon.tech "
            "dbname=neondb user=migration password=secret sslmode=require"
        )
        with self.assertRaisesRegex(TargetGuardError, "Pooled"):
            verify_provider_target(dsn, "not-a-real-key")

    def test_rejects_libpq_connection_without_required_tls(self):
        dsn = (
            "host=ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech "
            "dbname=neondb user=migration password=secret sslmode=prefer"
        )
        with self.assertRaisesRegex(TargetGuardError, "require TLS"):
            verify_provider_target(dsn, "not-a-real-key")

    def test_rejects_unavailable_endpoint_state(self):
        unavailable = {"endpoints": [{**self.endpoints["endpoints"][0], "current_state": "stopped"}]}
        responses = [Response(self.branch), Response(unavailable)]
        with self.assertRaisesRegex(TargetGuardError, "active or idle state"):
            verify_provider_target(
                self.database_url, "not-a-real-key",
                lambda *args, **kwargs: responses.pop(0),
            )

    def test_rejects_pooled_connection(self):
        with self.assertRaisesRegex(TargetGuardError, "Pooled"):
            verify_provider_target(
                self.database_url.replace("ep-rough-shadow-bdexbsy3.", "ep-rough-shadow-bdexbsy3-pooler."),
                "not-a-real-key",
            )

    def test_rejects_wrong_database_in_connection_url(self):
        with self.assertRaisesRegex(TargetGuardError, "database must be neondb"):
            verify_provider_target(self.database_url.replace("/neondb", "/otherdb"), "not-a-real-key")

    def test_rejects_provider_branch_identity_mismatch(self):
        bad = {"branch": {**self.branch["branch"], "id": "br-other"}}
        responses = [Response(bad)]
        with self.assertRaisesRegex(TargetGuardError, "exact ready production branch"):
            verify_provider_target(
                self.database_url, "not-a-real-key",
                lambda *args, **kwargs: responses.pop(0),
            )

    def test_rejects_connection_host_not_matching_provider_endpoint(self):
        bad_endpoint = {"endpoints": [{**self.endpoints["endpoints"][0], "host": "other.neon.tech"}]}
        responses = [Response(self.branch), Response(bad_endpoint)]
        with self.assertRaisesRegex(TargetGuardError, "host does not match"):
            verify_provider_target(
                self.database_url, "not-a-real-key",
                lambda *args, **kwargs: responses.pop(0),
            )


if __name__ == "__main__":
    unittest.main()
