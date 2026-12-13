import unittest

from runtime.bp33_civilian_employment_composition import (
    create_postgres_bp33_civilian_employment_supervisor,
)
from runtime.bp33_civilian_employment_supervisor import BP33CivilianEmploymentSupervisor
from runtime.bp33_civilian_employment_service import BP33CivilianEmploymentService
from runtime.bp33_civilian_candidate_profiles import PostgresBP33CandidateProfileProvider
from runtime.bp33_civilian_requisition_postgres import (
    PostgresBP33CivilianQualificationVerifier,
    PostgresBP33CivilianRequisitionProvider,
)


class BP33CivilianEmploymentCompositionTests(unittest.TestCase):
    def test_composes_single_supervisor_using_separate_read_and_command_connections(self):
        read_calls, command_calls, auth_calls = [], [], []
        def read_connect():
            read_calls.append(True)
            raise AssertionError("composition must not open a connection")
        def command_connect():
            command_calls.append(True)
            raise AssertionError("composition must not open a connection")
        def authorize(action, resource, purpose):
            auth_calls.append((action, resource, purpose))
            return True

        supervisor = create_postgres_bp33_civilian_employment_supervisor(
            read_connect=read_connect,
            command_connect=command_connect,
            authorize=authorize,
        )
        self.assertIsInstance(supervisor, BP33CivilianEmploymentSupervisor)
        self.assertIsInstance(supervisor._service, BP33CivilianEmploymentService)
        self.assertEqual(read_calls, [])
        self.assertEqual(command_calls, [])
        self.assertEqual(auth_calls, [])
        self.assertEqual(supervisor._actor_ref, "npc-director:main")
        self.assertTrue(callable(supervisor._next_assignment))

    def test_requires_explicit_trusted_dependencies(self):
        with self.assertRaises(TypeError):
            create_postgres_bp33_civilian_employment_supervisor(
                read_connect=None, command_connect=lambda: None, authorize=lambda *args: True
            )


if __name__ == "__main__":
    unittest.main()
