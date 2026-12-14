import unittest
from uuid import uuid4

from runtime.bp11_operator_console_port import PostgresOperatorConsoleSessionPort


class Cursor:
    def __init__(self):
        self.calls = []
        self.row = None

    def execute(self, sql, params):
        self.calls.append((sql, params))
        if "sw_comms.open_operator_console_session" in sql:
            self.row = (uuid4(), "open", False)
        elif "sw_comms.resume_operator_console_session" in sql:
            self.row = (uuid4(), params[1], params[2], "open", False)
        elif "sw_comms.close_operator_console_session" in sql:
            self.row = (params[0], "closed", False)
        else:
            raise AssertionError("unexpected SQL")

    def fetchone(self):
        return self.row

    def __enter__(self):
        return self

    def __exit__(self, *_):
        return False


class Connection:
    def __init__(self):
        self._cursor = Cursor()
        self.commits = 0
        self.rollbacks = 0
        self.closes = 0

    def cursor(self):
        return self._cursor

    def commit(self):
        self.commits += 1

    def rollback(self):
        self.rollbacks += 1

    def close(self):
        self.closes += 1


class OperatorConsolePortTests(unittest.TestCase):
    def setUp(self):
        self.connection = Connection()
        self.port = PostgresOperatorConsoleSessionPort(lambda: self.connection)

    def test_open_session_uses_controlled_postgres_function(self):
        result = self.port.open_session(
            console_ref="bp09-console:dispatch-1", actor_ref="officer-person:42",
            role_code="dispatcher", effective_tick=10,
            reason="begin dispatch shift", idempotency_key="console-open:1",
        )
        self.assertIn(
            "sw_comms.open_operator_console_session",
            self.connection._cursor.calls[0][0],
        )
        self.assertEqual(result["state"], "open")
        self.assertEqual(self.connection.commits, 1)
        self.assertEqual(self.connection.closes, 1)

    def test_resume_session_uses_controlled_postgres_function(self):
        result = self.port.resume_session(
            actor_ref="officer-person:42", console_ref="bp09-console:dispatch-1",
            role_code="dispatcher", effective_tick=12,
            reason="restore after host restart", idempotency_key="console-resume:1",
        )
        self.assertIn(
            "sw_comms.resume_operator_console_session",
            self.connection._cursor.calls[0][0],
        )
        self.assertEqual(result["console_ref"], "bp09-console:dispatch-1")
        self.assertEqual(result["state"], "open")

    def test_close_session_uses_controlled_postgres_function(self):
        session_id = uuid4()
        result = self.port.close_session(
            session_id, actor_ref="officer-person:42", effective_tick=11,
            reason="handover completed", idempotency_key="console-close:1",
        )
        self.assertIn(
            "sw_comms.close_operator_console_session",
            self.connection._cursor.calls[0][0],
        )
        self.assertEqual(result["session_id"], session_id)
        self.assertEqual(result["state"], "closed")


if __name__ == "__main__":
    unittest.main()
