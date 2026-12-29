"""BP40-02 canonical player command catalogue and typed parser tests."""
import unittest
from dataclasses import FrozenInstanceError

from runtime.player_commands import (
    COMMAND_BY_TOKEN,
    COMMAND_CATALOGUE,
    COMMAND_IDS,
    CommandClass,
    CommandParseResult,
    ParseErrorCode,
    parse_player_command,
    render_command_help,
)


class PlayerCommandCatalogueTests(unittest.TestCase):
    def test_bp21_extended_intelligence_commands_accept_complete_provenance_fields(self):
        from runtime.player_commands import parse_player_command

        receive = parse_player_command(
            'intelligence receive report-1 source:report-1 NPC_REPORT claim:1 RESTRICTED "Report text" "Single witness; poor visibility"'
        )
        product = parse_player_command(
            'intelligence product product-1 "Situation note" "Case scope" 4 report-1 LOW "Possible explanation" "Unverified" "No independent account" "Single source" "Two copies share one origin"'
        )
        dissemination = parse_player_command(
            'intelligence disseminate product-1 delivery-1 unit:investigations "operational awareness" authority:bp21-1 "Case scope" "Restricted" DELIVERED'
        )
        self.assertTrue(receive.ok)
        self.assertTrue(product.ok)
        self.assertTrue(dissemination.ok)

    def test_all_existing_commands_are_registered_once_with_stable_metadata(self):
        expected = {
            "help", "status", "profile", "recruit", "career", "start",
            "pause", "resume", "quit", "home", "workspaces", "workspace",
            "back", "where", "find", "inspect", "navigate", "travel", "dispatch", "chief", "investigation", "interview", "surveillance", "intelligence", "scene", "evidence", "forensics", "arrest", "custody", "legal", "court", "corrections", "governance", "standards", "training", "academy", "hr", "finance", "mail", "case", "resources", "bingo",
        }
        self.assertEqual(set(COMMAND_BY_TOKEN), expected)
        self.assertEqual(len(COMMAND_CATALOGUE), len(expected))
        self.assertEqual(len(COMMAND_IDS), len(expected))
        for item in COMMAND_CATALOGUE:
            self.assertTrue(item.command_id.startswith("player."))
            self.assertTrue(item.owner)
            expected_action = "reveal_hidden_truth" if item.token == "bingo" else "player.command.find" if item.token == "navigate" else "bp09.resources.command" if item.token == "resources" else f"player.command.{item.token}"
            self.assertEqual(item.permission_action, expected_action)
            self.assertTrue(item.argument_grammar)
            self.assertIsInstance(item.classification, CommandClass)
            self.assertEqual(item.may_advance_time, item.token == "travel")

    def test_academy_staff_command_accepts_optional_exact_staff_reference(self):
        self.assertTrue(parse_player_command("academy staff").ok)
        parsed = parse_player_command("academy staff NPC-ACADEMY-REGISTRAR")
        self.assertTrue(parsed.ok)
        self.assertEqual(parsed.command.arguments, ("staff", "NPC-ACADEMY-REGISTRAR"))
        parsed_npc = parse_player_command("academy staff npc:academy:academy-registrar")
        self.assertTrue(parsed_npc.ok)
        self.assertFalse(parse_player_command("academy staff one two").ok)


    def test_catalogue_and_parse_result_are_immutable(self):
        with self.assertRaises(TypeError):
            COMMAND_BY_TOKEN["new-command"] = COMMAND_BY_TOKEN["help"]
        parsed = parse_player_command("help")
        with self.assertRaises(FrozenInstanceError):
            parsed.command = None
        with self.assertRaises(ValueError):
            CommandParseResult()

    def test_catalogue_order_and_ids_are_deterministic(self):
        first = [(x.token, x.command_id) for x in COMMAND_CATALOGUE]
        second = [(x.token, x.command_id) for x in COMMAND_CATALOGUE]
        self.assertEqual(first, second)
        self.assertEqual(first[0], ("help", "player.help.v1"))
        positions = {token: index for index, (token, _command_id) in enumerate(first)}
        ordered = (
            "investigation", "interview", "surveillance", "intelligence",
            "scene", "evidence", "forensics", "arrest", "custody",
            "legal", "court", "corrections", "governance", "standards",
            "training", "hr", "finance",
        )
        self.assertEqual([positions[token] for token in ordered],
                         sorted(positions[token] for token in ordered))
        for token, command_id in first:
            self.assertEqual(command_id, f"player.{token}.v1")

    def test_classification_distinguishes_all_reads_navigation_and_mutations(self):
        expected = {
            CommandClass.READ_ONLY: {"help", "status", "profile", "career", "workspaces", "where", "find", "inspect", "navigate", "resources", "bingo"},
            CommandClass.PRESENTATION_STATE: {"home", "workspace", "back"},
            CommandClass.DOMAIN_MUTATION: {"recruit", "start", "pause", "resume", "quit", "academy", "dispatch", "chief", "investigation", "interview", "surveillance", "intelligence", "scene", "evidence", "forensics", "arrest", "custody", "legal", "court", "corrections", "governance", "standards", "training", "hr", "finance", "mail", "case", "travel"},
        }
        for classification, tokens in expected.items():
            actual = {
                item.token for item in COMMAND_CATALOGUE
                if item.classification == classification
            }
            self.assertEqual(actual, tokens)
        self.assertEqual({item.token for item in COMMAND_CATALOGUE if item.may_advance_time}, {"travel"})
        self.assertTrue(all(not item.confirmation_required for item in COMMAND_CATALOGUE))

    def test_international_input_is_preserved_without_guessing(self):
        result = parse_player_command("workspace Łódź")
        self.assertFalse(result.ok)
        self.assertEqual(result.error.code, ParseErrorCode.INVALID_VALUE)
        self.assertIn("Łódź", result.error.message)

    def test_exact_forms_parse_and_preserve_workspace_identifier(self):
        for token in COMMAND_BY_TOKEN:
            if token in {"workspace", "find", "inspect", "navigate", "travel", "chief", "investigation", "interview", "surveillance", "intelligence", "scene", "evidence", "forensics", "arrest", "custody", "legal", "court", "corrections", "governance", "standards", "training", "hr", "finance", "mail", "case", "resources"}:
                continue
            result = parse_player_command(token)
            self.assertTrue(result.ok, token)
            self.assertEqual(result.command.token, token)
        self.assertTrue(parse_player_command("resources readiness SWPS-UNIT-PATROL").ok)
        self.assertTrue(parse_player_command("resources inventory SWPS-UNIT-PATROL").ok)
        self.assertFalse(parse_player_command("resources issue SWPS-UNIT-PATROL").ok)
        self.assertTrue(parse_player_command("find address Harbour Avenue").ok)
        self.assertEqual(parse_player_command('find business "Harbour Bank"').command.arguments,
                         ("business", "Harbour Bank"))
        self.assertTrue(parse_player_command("inspect property SWPROP-001").ok)
        self.assertTrue(parse_player_command('navigate road "Crown Street"').ok)
        self.assertTrue(parse_player_command("navigate car NODE-A NODE-B").ok)
        self.assertTrue(parse_player_command("navigate walk ACCESS-A ACCESS-B").ok)
        journey_id = "f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a"
        self.assertTrue(parse_player_command("travel status").ok)
        self.assertTrue(parse_player_command(f"travel start car NODE-A NODE-B {journey_id}").ok)
        self.assertTrue(parse_player_command(f"travel continue {journey_id}").ok)
        self.assertTrue(parse_player_command(f"travel stop {journey_id}").ok)
        self.assertFalse(parse_player_command(f"travel start bicycle NODE-A NODE-B {journey_id}").ok)
        self.assertFalse(parse_player_command("travel start car NODE-A NODE-B not-a-uuid").ok)
        self.assertFalse(parse_player_command("travel continue not-a-uuid").ok)
        self.assertFalse(parse_player_command("travel start car NODE-A").ok)
        self.assertFalse(parse_player_command("navigate bicycle NODE-A NODE-B").ok)
        self.assertFalse(parse_player_command('navigate road "').ok)
        self.assertFalse(parse_player_command("navigate car NODE-A").ok)
        self.assertTrue(parse_player_command("dispatch").ok)
        self.assertTrue(parse_player_command("investigation list").ok)
        self.assertTrue(parse_player_command("surveillance list").ok)
        self.assertTrue(parse_player_command("arrest list").ok)
        self.assertTrue(parse_player_command("custody list").ok)
        self.assertTrue(parse_player_command("legal list").ok)
        self.assertTrue(parse_player_command('legal create LR-1 CASE-1 PERSON-1 OFF-1 SRC-1 "Refer for review"').ok)
        self.assertTrue(parse_player_command('legal submit LR-1 "Submit referral"').ok)
        self.assertTrue(parse_player_command('legal decide LR-1 CHARGE DEC-1 CHG-1 "Approved"').ok)
        self.assertTrue(parse_player_command('legal decide LR-1 NO_CHARGE DEC-1 - "Declined"').ok)
        self.assertTrue(parse_player_command('legal disclose LR-1 SRC-V2 "Add source version"').ok)
        self.assertTrue(parse_player_command('legal file LR-1 COURT-1 FILE-1 "File charge"').ok)
        self.assertFalse(parse_player_command('legal decide LR-1 MAYBE DEC-1 - "Invalid"').ok)
        self.assertFalse(parse_player_command('legal decide LR-1 CHARGE DEC-1 - "Missing charge ref"').ok)
        self.assertFalse(parse_player_command("legal create LR-1").ok)
        self.assertTrue(parse_player_command("custody intake CU-1 AR-1 FAC-1 CELL-1").ok)
        self.assertTrue(parse_player_command('custody check CU-1 CHECK-1 COMPLETED "Routine check"').ok)
        self.assertTrue(parse_player_command("custody contact CU-1 CONTACT-1 ALLOWED").ok)
        self.assertTrue(parse_player_command('custody release CU-1 AUTH-1 "Approved release"').ok)
        self.assertTrue(parse_player_command('custody transfer CU-1 FAC-2 AUTH-1 "Transfer"').ok)
        self.assertTrue(parse_player_command('custody resolve CU-1 ACCEPTED FAC-2 CELL-2 AUTH-1 "Received"').ok)
        self.assertFalse(parse_player_command("custody resolve CU-1 MAYBE - - AUTH-1 reason").ok)
        self.assertTrue(parse_player_command('arrest consider A1 C1 P1 SRC-1 AUTH-1 "Fictional grounds"').ok)
        self.assertTrue(parse_player_command('arrest decide A1 AUTHORISED DEC-1 "Approved"').ok)
        self.assertTrue(parse_player_command('arrest execute A1 COMPLETED "NPC carried out arrest"').ok)
        self.assertTrue(parse_player_command("arrest warrant W1 C1 PLACE-1 PREMISES ROOM-A AUTH-1 EXP-1").ok)
        self.assertTrue(parse_player_command('arrest warrant-decide W1 ISSUED "Approved"').ok)
        self.assertTrue(parse_player_command("arrest search S1 C1 PLACE-1 PREMISES AUTH-1 ROOM-A").ok)
        self.assertTrue(parse_player_command('arrest search-state S1 AUTHORISED "Approved"').ok)
        self.assertTrue(parse_player_command('arrest seizure S1 EX-1 AUTH-1 "Item recovered"').ok)
        self.assertFalse(parse_player_command("arrest execute A1 COMPLETED").ok)
        self.assertTrue(parse_player_command('surveillance create OP-1 CASE-1 INV-1 AUTH-1 AREA-1 "Check a timeline"').ok)
        self.assertTrue(parse_player_command('surveillance source OP-1 SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Limited view"').ok)
        self.assertTrue(parse_player_command('surveillance observe OP-1 OBS-1 SRC-1 uncertain "Vehicle passed" "Partial view"').ok)
        self.assertTrue(parse_player_command("surveillance source-status OP-1 SRC-1 UNAVAILABLE").ok)
        self.assertTrue(parse_player_command("surveillance link OP-1 BP21-REPORT-1").ok)
        self.assertTrue(parse_player_command('surveillance summary OP-1 SUM-1 OBS-1 "Brief summary"').ok)
        self.assertFalse(parse_player_command("surveillance source-status OP-1 SRC-1 MISSING").ok)
        self.assertTrue(parse_player_command("surveillance coverage OP-1").ok)
        self.assertFalse(parse_player_command("surveillance nonsense").ok)
        self.assertFalse(parse_player_command("surveillance create OP-1").ok)
        self.assertTrue(parse_player_command("interview list").ok)
        self.assertTrue(parse_player_command('interview create INT-1 CASE-1 PERSON-1 "Timeline"').ok)
        self.assertTrue(parse_player_command('interview turn INT-1 PERSON-1 QUESTION "Where were you?"').ok)
        self.assertTrue(parse_player_command('interview npc-turn INT-1 npc:PERSON-1 ANSWER "What did you see?"').ok)
        self.assertFalse(parse_player_command('interview npc-turn INT-1 npc:PERSON-1 QUESTION "What did you see?"').ok)
        self.assertFalse(parse_player_command("interview nonsense").ok)
        self.assertFalse(parse_player_command("interview start").ok)
        self.assertTrue(parse_player_command(
            'investigation create INV-1 CASE-1 "Main enquiry"').ok)
        self.assertTrue(parse_player_command("investigation show INV-1").ok)
        self.assertTrue(parse_player_command(
            'investigation lead INV-1 LEAD-1 "Unknown person" "Player note"').ok)
        self.assertTrue(parse_player_command(
            'investigation task INV-1 TASK-1 "Review source"').ok)
        self.assertFalse(parse_player_command("investigation nonsense").ok)
        self.assertFalse(parse_player_command("investigation show").ok)
        self.assertEqual(parse_player_command("chief").command.arguments, ())
        self.assertEqual(parse_player_command("chief accept").command.arguments, ("accept",))
        self.assertEqual(parse_player_command("chief reject").command.arguments, ("reject",))
        self.assertFalse(parse_player_command("chief maybe").ok)
        self.assertFalse(parse_player_command("chief accept extra").ok)
        candidate_id = "00000000-0000-4000-8000-000000000001"
        self.assertTrue(parse_player_command("chief selection").ok)
        self.assertTrue(parse_player_command("chief appoint").ok)
        self.assertTrue(parse_player_command(
            f"chief interview {candidate_id} 80 81 82 83 84 85"
        ).ok)
        self.assertFalse(parse_player_command(
            f"chief interview {candidate_id} 80 81 82 83 84"
        ).ok)
        self.assertFalse(parse_player_command(
            f"chief interview {candidate_id} 80 81 82 83 84 101"
        ).ok)
        self.assertFalse(parse_player_command(
            "chief interview not-a-uuid 80 81 82 83 84 85"
        ).ok)
        self.assertEqual(parse_player_command("chief").command.arguments, ())
        self.assertEqual(parse_player_command("chief accept").command.arguments, ("accept",))
        self.assertEqual(parse_player_command("chief reject").command.arguments, ("reject",))
        self.assertFalse(parse_player_command("chief maybe").ok)
        self.assertFalse(parse_player_command("chief accept extra").ok)
        self.assertEqual(parse_player_command("dispatch assign SWINC-001").command.arguments,
                         ("assign", "SWINC-001"))
        self.assertEqual(parse_player_command("dispatch arrive SWNPC-DEP-000001").command.arguments,
                         ("arrive", "SWNPC-DEP-000001"))
        self.assertFalse(parse_player_command("dispatch assign").ok)
        self.assertFalse(parse_player_command("dispatch nonsense SWINC-001").ok)
        self.assertEqual(
            parse_player_command("dispatch issue 123e4567-e89b-12d3-a456-426614174000").command.arguments,
            ("issue", "123e4567-e89b-12d3-a456-426614174000"),
        )
        self.assertEqual(
            parse_player_command("dispatch acknowledge 123e4567-e89b-12d3-a456-426614174000").command.arguments,
            ("acknowledge", "123e4567-e89b-12d3-a456-426614174000"),
        )
        self.assertEqual(
            parse_player_command("dispatch complete 123e4567-e89b-12d3-a456-426614174000").command.arguments,
            ("complete", "123e4567-e89b-12d3-a456-426614174000"),
        )
        result = parse_player_command("workspace reports-notifications")
        self.assertTrue(result.ok)
        self.assertEqual(result.command.arguments, ("reports-notifications",))
        self.assertEqual(result.command.original_text, "workspace reports-notifications")

    def test_surveillance_commands_parse_and_validate(self):
        self.assertTrue(parse_player_command(
            'surveillance create OP-1 CASE-1 INV-1 AUTH-1 AREA-1 "Check a timeline"'
        ).ok)
        self.assertTrue(parse_player_command(
            'surveillance source OP-1 SRC-1 FIXED_SOURCE AREA-1 "Fixed source" "Limited view"'
        ).ok)
        self.assertTrue(parse_player_command(
            'surveillance observe OP-1 OBS-1 SRC-1 uncertain "Vehicle passed" "Partial view"'
        ).ok)
        self.assertTrue(parse_player_command("surveillance coverage OP-1").ok)
        self.assertFalse(parse_player_command("surveillance create OP-1").ok)
        self.assertFalse(parse_player_command(
            'surveillance source OP-1 SRC-1 CCTV AREA-1 "Camera" "Limited view"'
        ).ok)
        self.assertFalse(parse_player_command("surveillance unknown OP-1").ok)

    def test_intelligence_commands_parse_and_validate(self):
        commands = (
            "intelligence list",
            'intelligence receive ITEM-1 SOURCE-1 NPC_REPORT - RESTRICTED "A fictional report" "Single source; not independently verified"',
            "intelligence show ITEM-1",
            'intelligence evaluate ITEM-1 EV-1 SOURCE_RELIABILITY C GAME-1 "Limited source history"',
            'intelligence correct ITEM-1 "Corrected report" "Single source; not independently verified" "Clarified source wording"',
            'intelligence link ITEM-1 BP20:OBS-1 "Related observation"',
            'intelligence supersede ITEM-1 "Newer report received"',
            'intelligence withdraw ITEM-1 "Report withdrawn"',
            'intelligence product PROD-1 "Situation summary" "Case area" 3 ITEM-1 MODERATE "May be accurate" "No independent confirmation" "No second account" "Single source" "No contradictory account supplied"',
            'intelligence disseminate PROD-1 DIST-1 UNIT-1 "Operational awareness" AUTH-1 "Case area" "Do not treat as fact" DELIVERED',
        )
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(parse_player_command(command).ok)
        self.assertFalse(parse_player_command("intelligence evaluate ITEM-1 EV-1 OVERALL C GAME-1 \"Caveat\"").ok)
        self.assertFalse(parse_player_command("intelligence product P T S -1 ITEM-1 LOW \"x\" \"y\" \"z\" \"w\"").ok)
        self.assertFalse(parse_player_command("intelligence unknown").ok)

    def test_scene_commands_parse_and_validate(self):
        commands = (
            "scene list",
            'scene create SC-1 ROOM BP04:PREM-1 AUTH-1 "Examine location"',
            "scene show SC-1",
            'scene state SC-1 CONTROLLED "Ready for examination"',
            "scene access SC-1 ACCESS-1 PERSON-1 FIRST_RESPONDER ENTER Initial_response ZONE-1 NONE_REPORTED",
            'scene area SC-1 AREA-1 "North room" "Not assessed"',
            'scene area-status SC-1 AREA-1 PARTIAL "Furniture blocks corner" "Incomplete coverage"',
            'scene note SC-1 NOTE-1 "A mark is visible" BP20:OBS-1 DIRECT "Origin unknown"',
            'scene recovery SC-1 BP23:REC-1 "Possible exhibit"',
        )
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(parse_player_command(command).ok)
        self.assertFalse(parse_player_command("scene state SC-1 INVALID \"Reason\"").ok)
        self.assertFalse(parse_player_command("scene access SC-1 A P R UNKNOWN purpose zone NONE").ok)
        self.assertFalse(parse_player_command("scene unknown").ok)

    def test_evidence_commands_parse_and_validate(self):
        commands = (
            "evidence list",
            'evidence register EX-1 PHYSICAL BP22:REC-1 BP22:SC-1 CASE-1 "Metal fragment"',
            "evidence show EX-1",
            "evidence custody EX-1 OFFICER-1 STORE-1",
            'evidence transfer EX-1 T-1 LAB-1 "Forensic examination"',
            'evidence accept EX-1 T-1 LAB-STORE "Received by lab"',
            'evidence reject EX-1 T-1 "Manifest mismatch"',
            'evidence condition EX-1 C-1 OFFICER-1 "Package intact" "Visual check only"',
            'evidence package EX-1 PKG-1 SEAL-1 "Secure storage"',
            'evidence forensic-submit EX-1 FS-1 LAB-1 BP27:AUTH-1 "Specialist examination"',
            'evidence forensic-return EX-1 LAB-1 OFFICER-2 STORE-2 BP24:REPORT-1 "Examination complete"',
            'evidence quarantine EX-1 "Seal discrepancy"',
            'evidence recovery EX-1 REC-1 LOCATION-1 "Visual collection" OFFICER-1 "Intact" "No laboratory assessment"',
            'evidence digital EX-1 DIG-1 BP22:REC-1 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb OFFICER-1 application/pdf 1024 "Metadata only"',
            'evidence access EX-1 ACC-1 OPEN BP27:AUTH-1 "Authorised opening" "Sealed" "Opened intact" "Visual check only"',
            'evidence disclose EX-1 DISC-1 RECIPIENT-1 BP27:AUTH-1 description,category "Authorised disclosure"',
            'evidence court EX-1 PROD-1 BP28:COURT-1 BP28:ORDER-1 description "Court production"',
            'evidence retention EX-1 BP27:SCHEDULE-1 100 - BP27:AUTH-1 BP27:DECISION-1 "Retention review"',
            'evidence dispose EX-1 BP27:AUTH-1 BP27:DECISION-1 "Approved disposal"',
            'evidence exception EX-1 EXC-1 MISLABEL BP22:REC-1 "Label discrepancy" "Source unverified"',
            'evidence resolve-exception EX-1 EXC-1 BP27:REVIEW-1 "Label reconciled"',
            'evidence correct EX-1 COR-1 description "Corrected item description" BP22:REC-1 "Original description inaccurate"',
        )
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(parse_player_command(command).ok)
        self.assertFalse(parse_player_command("evidence unknown").ok)
        self.assertFalse(parse_player_command("evidence transfer EX-1").ok)

    def test_forensics_commands_parse_and_validate(self):
        commands = (
            "forensics list",
            'forensics request FX-1 CASE-1 EX-1,EX-2 "Trace comparison" "Can these samples be compared?" TRACE METHOD-1 AUTH-1',
            "forensics show FX-1",
            'forensics status FX-1 ACCEPTED npc-director:examiner-1 METHOD-1 1.0 microscope-1 standard-1 competence-1 validation-1 "Limited scope" "Assigned examiner"',
            'forensics status FX-1 IN_PROGRESS - - "Work started"',
            'forensics finding FX-1 F-1 OBSERVATION "Feature observed" "Limited sample" RAW-1 "Not quantified" OBSERVATION_ONLY SRC-1',
            'forensics sample FX-1 S-1 EX-1 - CONSUME 1 0 0.1 mg lab:bench waste:controlled AUTH-1 "sealed" "opened" "Limited test"',
            'forensics qa FX-1 QA-1 npc-director:reviewer-1 bp24:qa-v1 PASS peer-1 "No deviations" "None required"',
            'forensics status FX-1 COMPLETED - - "Work completed"',
            'forensics status FX-1 REVIEWED - - "Reviewed"',
            "forensics report FX-1 REPORT-1",
            'forensics addendum FX-1 REPORT-1 "Clarification"',
            'forensics correct FX-1 REPORT-1 RC-1 "Clarified" "Correction reason" bp24:source-note-1',
        )
        for command in commands:
            with self.subTest(command=command):
                self.assertTrue(parse_player_command(command).ok)
        self.assertFalse(parse_player_command("forensics status FX-1 ISSUED - - reason").ok)
        self.assertFalse(parse_player_command('forensics finding FX-1 F-1 GUILT "Guilty" "None" -').ok)
        self.assertFalse(parse_player_command("forensics unknown").ok)

    def test_distinct_typed_parse_errors(self):
        cases = (
            ("", ParseErrorCode.EMPTY_INPUT),
            ('workspace "unterminated', ParseErrorCode.MALFORMED_SYNTAX),
            ("Bingo", ParseErrorCode.UNKNOWN_COMMAND),
            ("workspace", ParseErrorCode.MISSING_ARGUMENT),
            ("workspace cases extra", ParseErrorCode.INVALID_ARGUMENT_COUNT),
            ("status extra", ParseErrorCode.INVALID_ARGUMENT_COUNT),
            ("workspace Cases", ParseErrorCode.INVALID_VALUE),
            ("find", ParseErrorCode.MISSING_ARGUMENT),
            ("find address", ParseErrorCode.MISSING_ARGUMENT),
            ("find person Joshua", ParseErrorCode.INVALID_VALUE),
            ("inspect property", ParseErrorCode.INVALID_ARGUMENT_COUNT),
            ("inspect person P-1", ParseErrorCode.INVALID_VALUE),
            ("navigate", ParseErrorCode.INVALID_ARGUMENT_COUNT),
            ("navigate bike NODE-A NODE-B", ParseErrorCode.INVALID_VALUE),
            ("travel start bicycle NODE-A NODE-B f9d4dcb3-3d8e-4b54-a6bb-8b2b45c2f97a", ParseErrorCode.INVALID_VALUE),
        )
        for command, expected in cases:
            with self.subTest(command=command):
                result = parse_player_command(command)
                self.assertFalse(result.ok)
                self.assertEqual(result.error.code, expected)

    def test_no_fuzzy_matching_case_guessing_or_silent_substitution(self):
        for command in ("statuz", "workspac cases", "workspace Cases", "workspace case", "workspace unknown", "Bingo", " bingo", "bingo ", '"bingo"', "not bingo"):
            self.assertFalse(parse_player_command(command).ok, command)
        parsed = parse_player_command("workspace cases")
        self.assertEqual(parsed.command.arguments[0], "cases")

    def test_help_is_generated_from_catalogue_and_only_catalogue_commands(self):
        help_text = render_command_help()
        for item in COMMAND_CATALOGUE:
            if item.token == "bingo":
                self.assertNotIn(item.token, help_text)
                continue
            self.assertIn(item.token, help_text)
            self.assertIn(item.purpose, help_text)
        self.assertNotIn("bingo", help_text)
        self.assertTrue(parse_player_command("bingo").ok)
        self.assertIn("workspace <id>", help_text)
        self.assertIn("find <type> <query>", help_text)
        self.assertIn("inspect <type> <id>", help_text)
        self.assertIn('navigate road "<atlas-road-name>"', help_text)
        self.assertIn('| <car|walk>', help_text)

    def test_tool_boundary_can_require_exact_canonical_surface(self):
        self.assertTrue(parse_player_command(
            "workspace cases", require_canonical_token=True,
            require_canonical_spacing=True,
        ).ok)
        for command in ("PROFILE", " profile", "profile ", "workspace  cases", 'workspace "cases"'):
            self.assertFalse(parse_player_command(
                command, require_canonical_token=True,
                require_canonical_spacing=True,
            ).ok)



    def test_bp15_case_commands_parse_exact_show_and_assignment_forms(self):
        shown = parse_player_command("case show SW-CASE-15")
        self.assertTrue(shown.ok)
        self.assertEqual(shown.command.arguments, ("show", "SW-CASE-15"))
        assigned = parse_player_command(
            'case assign SW-CASE-15 npc-director:owner-1 npc-director:owner-2 "Reallocate workload" BP15:PLAYER-REQUEST case:owner:15'
        )
        self.assertTrue(assigned.ok, assigned.error)
        self.assertEqual(assigned.command.permission_action, "player.command.case")
        self.assertFalse(parse_player_command("case assign SW-CASE-15 - - \"Reason\" BP15:SRC key").ok)
        self.assertFalse(parse_player_command("case assign SW-CASE-15").ok)


    def test_bp41_draft_commands_are_parsed_and_uuid_validated(self):
        self.assertTrue(parse_player_command('mail draft person:1001 "Shift note" "Review the handover."').ok)
        self.assertTrue(parse_player_command('mail send-draft 123e4567-e89b-12d3-a456-426614174000').ok)
        self.assertTrue(parse_player_command('mail drafts').ok)
        self.assertFalse(parse_player_command('mail send-draft not-a-uuid').ok)


if __name__ == "__main__":
    unittest.main()
