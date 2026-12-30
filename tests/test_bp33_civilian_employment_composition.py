import unittest
from types import SimpleNamespace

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

        bp04_lookup = SimpleNamespace(
            business_staffing_profiles=lambda **kwargs: (),
            business_staffing_profile_count=lambda: 0,
            get=lambda *args: None,
        )
        supervisor = create_postgres_bp33_civilian_employment_supervisor(
            bp04_lookup=bp04_lookup,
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

    def test_bp42_denial_blocks_vacancy_closure(self):
        calls = []
        bp04_lookup = SimpleNamespace(
            business_staffing_profiles=lambda **kwargs: (),
            business_staffing_profile_count=lambda: 0,
            get=lambda *args: None,
        )
        supervisor = create_postgres_bp33_civilian_employment_supervisor(
            bp04_lookup=bp04_lookup,
            read_connect=lambda: (_ for _ in ()).throw(AssertionError("read must not occur")),
            command_connect=lambda: (_ for _ in ()).throw(AssertionError("write must not occur")),
            authorize=lambda action, resource, purpose: calls.append((action, resource, purpose)) or False,
        )
        with self.assertRaises(PermissionError):
            supervisor._complete_assignment(
                candidate={"requisition_id": "REQ-1"},
                result=SimpleNamespace(employment_id="EMP-1"),
                world_tick=10,
            )
        self.assertEqual(calls, [("npc.employment.persist", "requisition:REQ-1", "bp33_civilian_hiring")])

    def test_requires_explicit_trusted_dependencies(self):
        with self.assertRaises(TypeError):
            create_postgres_bp33_civilian_employment_supervisor(
                read_connect=None, command_connect=lambda: None, authorize=lambda *args: True
            )


if __name__ == "__main__":
    unittest.main()
