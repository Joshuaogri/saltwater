import unittest

from runtime.bp32_academy import SCHOOLS, academy_overview, describe_school, list_schools
from runtime.kernel import InMemoryRuntimeStore, Lifecycle, RuntimeKernel
from runtime.player_commands import parse_player_command
from runtime.player_interface import PlayerCommandInterface, PlayerProfile


class BP32AcademyCatalogueTests(unittest.TestCase):
    def test_academy_contains_fourteen_institutional_schools_and_offices(self):
        self.assertEqual(len(SCHOOLS), 14)
        refs = {school.school_ref for school in SCHOOLS}
        self.assertIn("RECRUIT", refs)
        self.assertIn("INTELLIGENCE", refs)
        self.assertIn("AVIATION", refs)
        self.assertIn("HONOURS", refs)

    def test_academy_overview_explains_career_long_scope(self):
        overview = academy_overview()
        self.assertIn("every serving rank", overview)
        self.assertIn("Chief", overview)
        self.assertIn("Honours and Decorations Office", overview)

    def test_school_list_contains_major_pathways(self):
        listing = list_schools()
        for name in ("Recruit School", "Intelligence College", "Aviation and Flight School",
                     "Command College", "Honours and Decorations Office"):
            self.assertIn(name, listing)

    def test_school_detail_includes_pathway(self):
        detail = describe_school("intelligence")
        self.assertIn("Level I Foundations", detail)
        self.assertIn("Level V Leadership", detail)

    def test_unknown_school_returns_none(self):
        self.assertIsNone(describe_school("NOT-A-SCHOOL"))


class BP32AcademyPlayerInterfaceTests(unittest.TestCase):
    def setUp(self):
        self.kernel = RuntimeKernel(InMemoryRuntimeStore())
        self.interface = PlayerCommandInterface(
            self.kernel, PlayerProfile("player-1", "Saltwater Player")
        )
        self.kernel.transition(Lifecycle.READY)
        self.kernel.close_bootstrap()
        self.assertTrue(self.interface.execute("start").ok)

    def test_player_can_open_academy_and_browse_schools(self):
        overview = self.interface.execute("academy")
        self.assertTrue(overview.ok, overview.message)
        self.assertIn("SALTWATER POLICE ACADEMY", overview.message)
        schools = self.interface.execute("academy schools")
        self.assertTrue(schools.ok, schools.message)
        self.assertIn("AVIATION", schools.message)
        intelligence = self.interface.execute("academy school INTELLIGENCE")
        self.assertTrue(intelligence.ok, intelligence.message)
        self.assertIn("Level V Leadership", intelligence.message)

    def test_academy_commands_have_strict_grammar(self):
        for command in ("academy", "academy schools", "academy school RECRUIT"):
            self.assertTrue(parse_player_command(command).ok, command)
        for command in ("academy unknown", "academy school", "academy school RECRUIT EXTRA"):
            self.assertFalse(parse_player_command(command).ok, command)
        unknown = self.interface.execute("academy school UNKNOWN")
        self.assertFalse(unknown.ok)
        self.assertIn("academy schools", unknown.message)


if __name__ == "__main__":
    unittest.main()
