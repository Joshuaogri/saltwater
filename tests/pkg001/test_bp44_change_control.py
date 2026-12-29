import unittest

from runtime.bp44_change_control import (
    BP44ControlRegister, ChangeControlError, ChangeStatus, ConfigValue,
)


class BP44ChangeControlTests(unittest.TestCase):
    def setUp(self):
        self.registry = BP44ControlRegister()

    def proposal(self, kind="code"):
        return self.registry.create_change("CHG-001", "player:primary", "Improve a game rule",
            kind, ("runtime/example.py",), ("BP-40",))

    def ready_for_approval(self, kind="code"):
        self.proposal(kind)
        self.registry.assess_impact("CHG-001", ("BP-40", "BP-42"))
        return self.registry.submit_for_approval("CHG-001")

    def test_change_requires_reason_scope_and_affected_divisions(self):
        with self.assertRaises(ChangeControlError):
            self.registry.create_change("X", "player:primary", "", "code", (), ())

    def test_impact_assessment_and_approval_order_is_enforced(self):
        self.proposal()
        with self.assertRaises(ChangeControlError):
            self.registry.submit_for_approval("CHG-001")
        assessed = self.registry.assess_impact("CHG-001", ("BP-40",))
        self.assertEqual(assessed.status, ChangeStatus.IMPACT_ASSESSED)
        self.assertEqual(self.registry.submit_for_approval("CHG-001").status,
                         ChangeStatus.PENDING_APPROVAL)

    def test_approval_is_bound_to_exact_content_hash(self):
        item = self.ready_for_approval()
        with self.assertRaises(ChangeControlError):
            self.registry.approve("CHG-001", "player:primary", "stale-hash")
        approved = self.registry.approve("CHG-001", "player:primary", item.content_hash)
        self.assertEqual(approved.status, ChangeStatus.APPROVED)
        self.assertEqual(approved.approval_hash, item.content_hash)
        self.assertEqual(approved.impact_refs, ("BP-40", "BP-42"))

    def test_canon_and_database_writes_require_explicit_user_approval(self):
        item = self.ready_for_approval("canon")
        with self.assertRaises(ChangeControlError):
            self.registry.approve("CHG-001", "player:primary", item.content_hash)
        approved = self.registry.approve("CHG-001", "player:primary", item.content_hash,
                                         explicit_user_approval=True)
        self.assertEqual(approved.status, ChangeStatus.APPROVED)

    def test_change_cannot_skip_implementation_verification_or_release_evidence(self):
        item = self.ready_for_approval()
        self.registry.approve("CHG-001", "player:primary", item.content_hash)
        with self.assertRaises(ChangeControlError):
            self.registry.mark_released("CHG-001", "release://1")
        self.registry.mark_implemented("CHG-001")
        with self.assertRaises(ChangeControlError):
            self.registry.mark_verified("CHG-001", "")
        self.registry.mark_verified("CHG-001", "ci://run/123")
        released = self.registry.mark_released("CHG-001", "release://1")
        self.assertEqual(released.status, ChangeStatus.RELEASED)
        self.assertEqual(released.history,
            ("proposed", "impact_assessed", "pending_approval", "approved",
             "implemented", "verified", "released"))

    def test_decisions_are_immutable(self):
        self.registry.record_decision("DEC-001", "Question?", "Keep one city", "player")
        with self.assertRaises(ChangeControlError):
            self.registry.record_decision("DEC-001", "Question?", "Add second city", "player")

    def test_configuration_values_and_mandatory_keys_are_validated(self):
        with self.assertRaises(ChangeControlError):
            ConfigValue("sim.speed", 11, "BP-37", "Tick speed", minimum=1, maximum=10)
        with self.assertRaises(ChangeControlError):
            self.registry.create_snapshot("CFG-1", "test", "1", "abc", (), ("sim.speed",))

    def test_snapshots_are_validated_immutable_and_environment_scoped(self):
        values = (ConfigValue("sim.paused", True, "BP-37", "Freeze while player absent"),
                  ConfigValue("world.population_admission_policy", "uncapped", "BP-03",
                              "No fixed or dynamic citywide population admission ceiling",
                              allowed_values=("uncapped",)))
        first = self.registry.create_snapshot("CFG-1", "test", "1", "abc", values,
                                              ("sim.paused", "world.population_admission_policy"))
        second = self.registry.create_snapshot("CFG-2", "development", "1", "abc",
                                               tuple(reversed(values)))
        self.assertEqual(first.content_hash, second.content_hash)
        self.assertNotEqual(first.environment, second.environment)
        with self.assertRaises(ChangeControlError):
            self.registry.create_snapshot("CFG-1", "test", "2", "def", values)

    def test_duplicate_configuration_keys_are_rejected(self):
        item = ConfigValue("sim.speed", 1, "BP-37", "Speed", minimum=1, maximum=5)
        with self.assertRaises(ChangeControlError):
            self.registry.create_snapshot("CFG-1", "test", "1", "abc", (item, item))


if __name__ == "__main__":
    unittest.main()
