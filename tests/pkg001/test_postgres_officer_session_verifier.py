import unittest
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from runtime.postgres_security import PostgresOfficerSessionVerifier
from runtime.security import PrincipalKind, PrincipalStatus, SessionStatus


class Cursor:
    def __init__(self, row):
        self.row = row
        self.query = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, query, params):
        self.query = query
        self.params = params

    def fetchone(self):
        return self.row


class Connection:
    def __init__(self, cursor):
        self._cursor = cursor

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def cursor(self):
        return self._cursor


class Session:
    def __init__(self, *, kind=PrincipalKind.OFFICER, roles=frozenset({"officer"}), person_id=73):
        self.session_id = uuid4()
        self.principal_id = uuid4()
        self.principal_kind = kind
        self.principal_status = PrincipalStatus.ACTIVE
        self.session_status = SessionStatus.ACTIVE
        self.issued_at = datetime.now(timezone.utc) - timedelta(minutes=1)
        self.expires_at = datetime.now(timezone.utc) + timedelta(minutes=5)
        self.roles = roles
        self.active_person_id = person_id


class BaseVerifier:
    def __init__(self, session):
        self.session = session

    def verify(self, credential):
        return self.session if credential == "valid" else None


class PostgresOfficerSessionVerifierTests(unittest.TestCase):
    def test_active_sworn_officer_session_is_accepted(self):
        session = Session()
        cursor = Cursor((1,))
        verifier = PostgresOfficerSessionVerifier(
            lambda: Connection(cursor), BaseVerifier(session)
        )

        self.assertIs(verifier.verify("valid"), session)
        self.assertIn("sw_police.personnel_service_current", cursor.query)
        self.assertIn("service_status='active'", cursor.query)
        self.assertIn("personnel_category='sworn_officer'", cursor.query)
        self.assertIn("service_state='active'", cursor.query)
        self.assertEqual(cursor.params, (73,))

    def test_person_without_active_sworn_dossier_is_rejected(self):
        cursor = Cursor(None)
        verifier = PostgresOfficerSessionVerifier(
            lambda: Connection(cursor), BaseVerifier(Session())
        )
        self.assertIsNone(verifier.verify("valid"))

    def test_officer_label_without_officer_role_is_rejected_before_database(self):
        def unexpected_connect():
            raise AssertionError("BP06 lookup must not run without officer role")
        verifier = PostgresOfficerSessionVerifier(
            unexpected_connect, BaseVerifier(Session(roles=frozenset({"player"})))
        )
        self.assertIsNone(verifier.verify("valid"))

    def test_invalid_person_binding_is_rejected_before_database(self):
        def unexpected_connect():
            raise AssertionError("BP06 lookup must not run without a valid person")
        verifier = PostgresOfficerSessionVerifier(
            unexpected_connect, BaseVerifier(Session(person_id=True))
        )
        self.assertIsNone(verifier.verify("valid"))

    def test_non_officer_session_is_returned_for_caller_level_rejection(self):
        session = Session(kind=PrincipalKind.PLAYER, roles=frozenset({"player"}))
        def unexpected_connect():
            raise AssertionError("non-officer session does not need a BP06 query")
        verifier = PostgresOfficerSessionVerifier(
            unexpected_connect, BaseVerifier(session)
        )
        self.assertIs(verifier.verify("valid"), session)

    def test_database_failure_propagates_for_fail_closed_caller(self):
        def broken_connect():
            raise RuntimeError("database unavailable")
        verifier = PostgresOfficerSessionVerifier(
            broken_connect, BaseVerifier(Session())
        )
        with self.assertRaisesRegex(RuntimeError, "database unavailable"):
            verifier.verify("valid")


if __name__ == "__main__":
    unittest.main()
