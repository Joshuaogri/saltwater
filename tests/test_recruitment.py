from __future__ import annotations

import unittest
from uuid import uuid4

from runtime.recruitment import PostgresRecruitmentService


class Cursor:
    def __init__(self, row):
        self.row = row
        self.sql = None
        self.params = None

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def execute(self, sql, params):
        self.sql = sql
        self.params = params

    def fetchone(self):
        return self.row


class Connection:
    def __init__(self, row):
        self.cursor_instance = Cursor(row)

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def cursor(self):
        return self.cursor_instance


class RecruitAppointmentAdapterTests(unittest.TestCase):
    def test_acceptance_does_not_require_or_invent_new_person_names(self):
        career_id = uuid4()
        connection = Connection((career_id,))
        service = PostgresRecruitmentService(lambda: connection)

        result = service.accept_intake(
            uuid4(),
            supervisor_person_id=42,
            appointment_source="npc-director:recruitment-decision",
            idempotency_key="acceptance-existing-person-001",
            authorised_by_principal_id=uuid4(),
        )

        self.assertEqual(result, career_id)
        self.assertIn("sw_police.accept_recruit_intake", connection.cursor_instance.sql)
        self.assertIsNone(connection.cursor_instance.params[5])
        self.assertIsNone(connection.cursor_instance.params[6])
        self.assertIsNone(connection.cursor_instance.params[7])

    def test_acceptance_still_requires_a_valid_supervisor_and_approver(self):
        service = PostgresRecruitmentService(lambda: Connection((uuid4(),)))
        with self.assertRaises(ValueError):
            service.accept_intake(
                uuid4(),
                supervisor_person_id=0,
                appointment_source="npc-director:recruitment-decision",
                idempotency_key="acceptance-existing-person-002",
                authorised_by_principal_id=uuid4(),
            )


if __name__ == "__main__":
    unittest.main()
