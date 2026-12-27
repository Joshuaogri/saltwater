import unittest
from urllib.parse import urlparse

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


class FakeCursor:
    def __init__(self, database, ssl):
        self.database, self.ssl = database, ssl
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def execute(self, sql):
        self.sql = sql
    def fetchone(self):
        return (self.database,)


class FakeConnection:
    def __init__(self, host, database, ssl=True):
        self.info = type("Info", (), {"host": host})()
        self.pgconn = type("PGconn", (), {"ssl_in_use": ssl})()
        self.database, self.ssl = database, ssl
    def __enter__(self):
        return self
    def __exit__(self, *args):
        return False
    def cursor(self):
        return FakeCursor(self.database, self.ssl)


class NeonTargetGuardTests(unittest.TestCase):
    def setUp(self):
        self.database_url = (
            "host=ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech "
            "port=5432 dbname=neondb user=migration password=secret sslmode=require"
        )
        self.host = "ep-rough-shadow-bdexbsy3.c-8.us-east-2.aws.neon.tech"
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
                "host": self.host,
                "type": "read_write",
                "current_state": "active",
                "disabled": False,
                "pooler_enabled": False,
            }]
        }

    def verify(self, database_url=None, branch=None, endpoints=None, host=None,
               database="neondb", ssl=True):
        responses = [Response(branch or self.branch), Response(endpoints or self.endpoints)]
        def opener(*args, **kwargs):
            return responses.pop(0)
        def connect(*args, **kwargs):
            return FakeConnection(host or self.host, database, ssl)
        return verify_provider_target(
            database_url or self.database_url, "not-a-real-key", opener, connect
        )

    def test_accepts_exact_provider_attested_direct_production_target(self):
        result = self.verify()
        self.assertEqual(result["branch_id"], EXPECTED_BRANCH_ID)
        self.assertEqual(result["endpoint_id"], EXPECTED_ENDPOINT_ID)
        self.assertEqual(result["connection_mode"], "direct")

    def test_accepts_provider_endpoint_when_compute_is_idle(self):
        idle = {"endpoints": [{**self.endpoints["endpoints"][0], "current_state": "idle"}]}
        result = self.verify(endpoints=idle)
        self.assertEqual(result["connection_mode"], "direct")

    def test_rejects_unavailable_endpoint_state(self):
        unavailable = {"endpoints": [{**self.endpoints["endpoints"][0], "current_state": "stopped"}]}
        with self.assertRaisesRegex(TargetGuardError, "active or idle state"):
            self.verify(endpoints=unavailable)

    def test_rejects_pooled_connection(self):
        pooled_host = self.host.replace("ep-rough-shadow-bdexbsy3.", "ep-rough-shadow-bdexbsy3-pooler.")
        with self.assertRaisesRegex(TargetGuardError, "Pooled"):
            self.verify(host=pooled_host)

    def test_rejects_wrong_database(self):
        with self.assertRaisesRegex(TargetGuardError, "Connected database must be neondb"):
            self.verify(database="otherdb")

    def test_rejects_non_tls_connection(self):
        with self.assertRaisesRegex(TargetGuardError, "must use TLS"):
            self.verify(ssl=False)

    def test_rejects_provider_branch_identity_mismatch(self):
        bad = {"branch": {**self.branch["branch"], "id": "br-other"}}
        with self.assertRaisesRegex(TargetGuardError, "exact ready production branch"):
            self.verify(branch=bad)

    def test_rejects_connection_host_not_matching_provider_endpoint(self):
        bad_endpoint = {"endpoints": [{**self.endpoints["endpoints"][0], "host": "other.neon.tech"}]}
        with self.assertRaisesRegex(TargetGuardError, "host does not match"):
            self.verify(endpoints=bad_endpoint)


if __name__ == "__main__":
    unittest.main()
