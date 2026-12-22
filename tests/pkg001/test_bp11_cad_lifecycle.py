import unittest
from types import SimpleNamespace
from uuid import uuid4

from runtime.bp11_cad_lifecycle import CadLifecycleError, PostgresCadLifecycle


class Authorization:
    def __init__(self, allowed=True, active_person_id=42):
        self.allowed = allowed
        self.active_person_id = active_person_id
        self.calls = []

    def decide(self, credential, **kwargs):
        self.calls.append((credential, kwargs))
        return SimpleNamespace(allowed=self.allowed, active_person_id=self.active_person_id)


class CadPort:
    def __init__(self):
        self.created = []
        self.links = []

    def create_incident_from_contact(self, contact_id, **payload):
        self.created.append((contact_id, payload))
        return {"contact_id": contact_id, "incident_id": 123, "replayed": False}

    def link_contact_to_incident(self, contact_id, incident_id, **payload):
        self.links.append((contact_id, incident_id, payload))
        return {"contact_id": contact_id, "incident_id": incident_id,
                "link_type": payload["link_type"], "replayed": False}


class OperatorCapacity:
    def __init__(self, available=True):
        self.available = available
        self.calls = []

    def assert_action_available(self, actor_ref, **payload):
        self.calls.append((actor_ref, payload))
        return self.available


class BP11CadLifecycleTests(unittest.TestCase):
    def setUp(self):
        self.authorization = Authorization()
        self.port = CadPort()
        self.capacity = OperatorCapacity()
        self.service = PostgresCadLifecycle(
            self.authorization, uuid4(), self.port,
            operator_capacity=self.capacity,
        )

    def test_create_incident_uses_authenticated_actor_and_canonical_port(self):
        contact_id = uuid4()
        result = self.service.create_incident_from_contact(
            "token", contact_id, category_code="medical", priority=2,
            severity_code="moderate", operator_summary=None,
            reason="player confirmed actionable call", effective_tick=10,
            idempotency_key="cad-create:1",
        )
        self.assertEqual(result["incident_id"], 123)
        self.assertEqual(self.port.created[0][1]["actor_ref"], "officer-person:42")
        self.assertEqual(self.authorization.calls[0][1]["action"], "bp11.cad.create_incident")

    def test_duplicate_link_is_explicit_and_does_not_merge(self):
        contact_id = uuid4()
        result = self.service.link_contact_to_incident(
            "token", contact_id, 123, link_type="duplicate",
            reason="player reviewed duplicate candidate", effective_tick=11,
            idempotency_key="cad-duplicate:1",
        )
        self.assertEqual(result["link_type"], "duplicate")
        self.assertEqual(self.port.links[0][2]["actor_ref"], "officer-person:42")

    def test_supporting_and_related_links_are_supported(self):
        for kind in ("supporting", "related"):
            self.service.link_contact_to_incident(
                "token", uuid4(), 123, link_type=kind, reason="related evidence",
                effective_tick=12, idempotency_key=f"cad-link:{kind}",
            )
        self.assertEqual([x[2]["link_type"] for x in self.port.links], ["supporting", "related"])

    def test_unauthorised_conversion_never_calls_port(self):
        self.authorization.allowed = False
        with self.assertRaises(PermissionError):
            self.service.create_incident_from_contact(
                "token", uuid4(), category_code="medical", priority=2,
                severity_code="moderate", operator_summary=None, reason="test",
                effective_tick=10, idempotency_key="cad-denied:1",
            )
        self.assertEqual(self.port.created, [])

    def test_priority_and_link_type_are_validated(self):
        with self.assertRaises(CadLifecycleError):
            self.service.create_incident_from_contact(
                "token", uuid4(), category_code="medical", priority=0,
                severity_code="moderate", operator_summary=None, reason="test",
                effective_tick=10, idempotency_key="cad-invalid:1",
            )
        with self.assertRaises(CadLifecycleError):
            self.service.link_contact_to_incident(
                "token", uuid4(), 123, link_type="merge", reason="not permitted",
                effective_tick=10, idempotency_key="cad-invalid:2",
            )

    def test_authenticated_actor_identity_is_required(self):
        self.authorization.active_person_id = None
        with self.assertRaises(CadLifecycleError):
            self.service.link_contact_to_incident(
                "token", uuid4(), 123, link_type="duplicate", reason="test",
                effective_tick=10, idempotency_key="cad-no-actor:1",
            )


    def test_capacity_blocks_cad_creation(self):
        self.capacity.available = False
        with self.assertRaises(PermissionError):
            self.service.create_incident_from_contact(
                "token", uuid4(), category_code="medical", priority=2,
                severity_code="moderate", operator_summary=None, reason="test",
                effective_tick=13, idempotency_key="cad-capacity:1",
            )
        self.assertEqual(self.port.created, [])


if __name__ == "__main__":
    unittest.main()
