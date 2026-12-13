import unittest

from runtime.bp33_civilian_employment_service import (
    BP33CivilianEmploymentService,
    CanonicalEmployer,
    CanonicalPerson,
    CivilianHiringError,
)


class FakeWriter:
    def __init__(self):
        self.calls = []

    def start(self, **kwargs):
        self.calls.append(kwargs)
        return {"employment_id": kwargs["employment_id"], "employment_status": kwargs["employment_status"], "replayed": False}


def service(*, person=None, employer=None, allowed=True, qualifications=True):
    writer = FakeWriter()
    authorizations = []
    svc = BP33CivilianEmploymentService(
        writer=writer,
        resolve_person=lambda ref: person,
        resolve_employer=lambda ref: employer,
        authorize=lambda action, resource, purpose: (
            authorizations.append((action, resource, purpose)) or allowed
        ),
        verify_qualifications=lambda person_id, occupation_id, refs: qualifications,
    )
    return svc, writer, authorizations


def request(**overrides):
    values = dict(
        actor_kind="npc_director",
        actor_ref="npc-director:main",
        assignment_id="EMP-TEST-1",
        person_ref="BP03-PERSON-101",
        employer_ref="BP04-BUSINESS-1",
        role_title="Retail assistant",
        occupation_id="OCC-RET-001",
        specialisation="customer service",
        career_level="entry",
        skill_ids=("communication", "customer_service", "teamwork", "food_safety"),
        qualification_refs=(),
        schedule_template_id="standard_day",
        weekly_hours=40,
        start_tick=10,
        recorded_tick=10,
        source_ref="BP33:test",
        evidence_class="generated_fictional_canon",
        idempotency_key="bp33:test:1",
    )
    values.update(overrides)
    return values


class BP33CivilianEmploymentServiceTests(unittest.TestCase):
    def setUp(self):
        self.person = CanonicalPerson(101, "BP03-PERSON-101")
        self.employer = CanonicalEmployer("BUS-1", None, None, "business")

    def test_assigns_existing_npc_to_existing_bp04_employer(self):
        svc, writer, auth = service(person=self.person, employer=self.employer)
        result = svc.assign_npc(**request())
        self.assertEqual(result["employment_id"], "EMP-TEST-1")
        self.assertEqual(len(writer.calls), 1)
        call = writer.calls[0]
        self.assertEqual(call["person_id"], 101)
        self.assertEqual(call["employer_business_id"], "BUS-1")
        self.assertEqual(call["actor_ref"], "npc-director:main")
        self.assertEqual(call["occupation_id"], "OCC-RET-001")
        self.assertEqual(len(auth), 3)

    def test_rejects_non_director_actor_before_resolving_records(self):
        svc, writer, _ = service(person=self.person, employer=self.employer)
        with self.assertRaises(CivilianHiringError):
            svc.assign_npc(**request(actor_kind="player", actor_ref="player:1"))
        self.assertEqual(writer.calls, [])

    def test_rejects_missing_bp03_person(self):
        svc, writer, _ = service(person=None, employer=self.employer)
        with self.assertRaisesRegex(CivilianHiringError, "BP03"):
            svc.assign_npc(**request())
        self.assertEqual(writer.calls, [])

    def test_rejects_missing_bp04_employer(self):
        svc, writer, _ = service(person=self.person, employer=None)
        with self.assertRaisesRegex(CivilianHiringError, "BP04"):
            svc.assign_npc(**request())
        self.assertEqual(writer.calls, [])

    def test_rejects_bp42_denial(self):
        svc, writer, _ = service(person=self.person, employer=self.employer, allowed=False)
        with self.assertRaisesRegex(CivilianHiringError, "BP42 denied"):
            svc.assign_npc(**request())
        self.assertEqual(writer.calls, [])

    def test_rejects_unverified_qualification(self):
        svc, writer, _ = service(person=self.person, employer=self.employer, qualifications=False)
        with self.assertRaisesRegex(CivilianHiringError, "BP32"):
            svc.assign_npc(**request())
        self.assertEqual(writer.calls, [])

    def test_rejects_ambiguous_employer_identity(self):
        ambiguous = CanonicalEmployer("BUS-1", "ORG-1", None, "business")
        svc, writer, _ = service(person=self.person, employer=ambiguous)
        with self.assertRaisesRegex(CivilianHiringError, "exactly one"):
            svc.assign_npc(**request())
        self.assertEqual(writer.calls, [])


if __name__ == "__main__":
    unittest.main()
