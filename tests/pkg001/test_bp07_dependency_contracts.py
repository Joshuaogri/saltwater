import unittest

from runtime.bp07_dependency_contracts import (
    BP07_DEPENDENCY_CONTRACTS,
    BP07_DEPENDENCY_MATRIX_VERSION,
    validate_bp07_dependency_versions,
)


class BP07DependencyContractTests(unittest.TestCase):
    def setUp(self):
        self.versions = {
            contract.owner: contract.source_refs
            for contract in BP07_DEPENDENCY_CONTRACTS
        }

    def test_exact_pinned_dependency_matrix_is_accepted(self):
        result = validate_bp07_dependency_versions(self.versions)
        self.assertEqual(len(result), 11)
        self.assertEqual(BP07_DEPENDENCY_MATRIX_VERSION, "BP07-DEPENDENCIES-v2")

    def test_missing_owner_fails_closed(self):
        versions = dict(self.versions)
        versions.pop("BP41")
        with self.assertRaisesRegex(ValueError, "owner set mismatch"):
            validate_bp07_dependency_versions(versions)

    def test_unknown_owner_fails_closed(self):
        versions = dict(self.versions)
        versions["BP99"] = ("runtime/unknown.py",)
        with self.assertRaisesRegex(ValueError, "owner set mismatch"):
            validate_bp07_dependency_versions(versions)

    def test_changed_dependency_version_fails_closed(self):
        versions = dict(self.versions)
        versions["BP32"] = ("db/proposals/0146_bp32_controlled_qualification_definition_and_award.sql",)
        with self.assertRaisesRegex(ValueError, "BP32 dependency version mismatch"):
            validate_bp07_dependency_versions(versions)

    def test_owner_boundaries_are_explicit(self):
        contracts = {contract.owner: contract for contract in BP07_DEPENDENCY_CONTRACTS}
        self.assertEqual(contracts["BP05"].direction, "read")
        self.assertIn("BP06 alone", contracts["BP06"].write_boundary)
        self.assertIn("BP08 alone", contracts["BP08"].write_boundary)
        self.assertIn("BP32 alone", contracts["BP32"].write_boundary)
        self.assertIn("BP31 alone", contracts["BP31"].write_boundary)
        self.assertIn("BP37 alone", contracts["BP37"].write_boundary)
        self.assertIn("BP42 alone", contracts["BP42"].write_boundary)
        self.assertIn("BP07 cannot self-approve", contracts["BP44"].write_boundary)


if __name__ == "__main__":
    unittest.main()
