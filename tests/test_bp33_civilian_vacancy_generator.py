import unittest
from contextlib import contextmanager

from runtime.bp33_civilian_employment import OCCUPATION_BY_ID
from runtime.bp33_civilian_vacancy_generator import (
    SECTOR_ROLE,
    ACTIVITY_ROLE_RULES,
    occupation_for_business_activity,
    BP33VacancyPlanningError,
    PostgresBP33CivilianVacancyGenerator,
    plan_civilian_vacancy,
    staffing_demand_from_employee_band,
    calculate_staffing_position,
)


def employer(**overrides):
    value = {
        "business_id": "SWBIZ-000001",
        "sector": "retail_trade",
        "primary_activity": None,
        "business_status": "active",
        "establishment_id": "SWEST-000001",
        "staff_shift_patterns": ("single_or_split_day", "weekday"),
        "active_staff_count": 0,
        "open_vacancy_count": 0,
        "staffing_floor": 3,
        "approved_weekly_hours": 40,
    }
    value.update(overrides)
    return value


class Cursor:
    def __init__(self, rows=()):
        self.rows = rows
        self.query = None
        self.params = None

    def execute(self, query, params=()):
        self.query, self.params = query, params

    def fetchall(self):
        return self.rows

    def fetchone(self):
        return self.rows[0] if self.rows else None


class Connection:
    def __init__(self, rows=()):
        self.value = Cursor(rows)

    @contextmanager
    def cursor(self):
        yield self.value

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


class BP33CivilianVacancyPlannerTests(unittest.TestCase):
    def test_builds_stable_entry_level_retail_vacancy_from_existing_business(self):
        result = plan_civilian_vacancy(employer(primary_activity="supermarket grocery retail"), world_tick=100)
        self.assertEqual(result["requisition_id"], "CIVREQ-SWBIZ-000001-100")
        self.assertEqual(result["occupation_id"], "OCC-RET-001")
        self.assertEqual(result["role_title"], "Retail assistant")
        self.assertEqual(result["schedule_template_id"], "standard_day")
        self.assertEqual(result["weekly_hours"], 40)
        self.assertEqual(result["career_level"], "entry")
        self.assertEqual(result["skill_ids"], OCCUPATION_BY_ID["OCC-RET-001"].minimum_skills)
        self.assertEqual(result["evidence_class"], "generated_fictional_canon")

    def test_regulated_vacancy_requires_canonical_qualification(self):
        result = plan_civilian_vacancy(
            employer(sector="health_wellness", primary_activity="general practice clinic"),
            world_tick=1,
        )
        expected = OCCUPATION_BY_ID["OCC-HEA-001"].required_qualification_refs
        self.assertEqual(expected, ("SW-CANON-QUAL:OCC-HEA-001:CORE",))
        self.assertEqual(result["qualification_refs"], expected)
    def test_every_sector_vacancy_uses_the_catalogue_minimum_skills(self):
        self.assertEqual(len(SECTOR_ROLE), 15)
        for sector, occupation_id in SECTOR_ROLE.items():
            with self.subTest(sector=sector, occupation_id=occupation_id):
                occupation = OCCUPATION_BY_ID[occupation_id]
                result = plan_civilian_vacancy(
                    employer(sector=sector), world_tick=100
                )
                self.assertIsNotNone(result)
                self.assertEqual(result["skill_ids"], occupation.minimum_skills)
                self.assertTrue(set(occupation.minimum_skills).issubset(
                    set(result["skill_ids"])
                ))


    def test_primary_activity_selects_specific_occupation_within_same_sector(self):
        self.assertEqual(occupation_for_business_activity(
            "restaurant and catering services", "retail_trade"), "OCC-RET-004")
        self.assertEqual(occupation_for_business_activity(
            "hair salon services", "retail_trade"), "OCC-RET-009")
        self.assertEqual(occupation_for_business_activity(
            "pharmacy and medicine dispensing", "health_wellness"), "OCC-HEA-004")

    def test_unknown_activity_uses_safe_existing_sector_default(self):
        self.assertEqual(occupation_for_business_activity(
            "unclassified local enterprise", "retail_trade"), SECTOR_ROLE["retail_trade"])
        self.assertIsNone(occupation_for_business_activity(
            "unclassified local enterprise", "unknown"))

    def test_activity_rules_only_reference_existing_catalogue_occupations(self):
        self.assertEqual(len(ACTIVITY_ROLE_RULES), 120)
        for _, occupation_id in ACTIVITY_ROLE_RULES:
            self.assertIn(occupation_id, OCCUPATION_BY_ID)

    def test_staffing_position_counts_target_assigned_and_open_vacancies(self):
        self.assertEqual(calculate_staffing_position(
            employee_band="5-19", active_staff_count=2, open_vacancy_count=1,
        ), {
            "staffing_target": 5, "assigned_staff": 2,
            "open_vacancies": 1, "remaining_need": 2,
        })
        self.assertEqual(calculate_staffing_position(
            employee_band="5-19", active_staff_count=8, open_vacancy_count=0,
        )["remaining_need"], 0)
        self.assertIsNone(calculate_staffing_position(
            employee_band="unknown", active_staff_count=0, open_vacancy_count=0,
        ))

    def test_staffing_position_rejects_invalid_counts(self):
        with self.assertRaises(BP33VacancyPlanningError):
            calculate_staffing_position(
                employee_band="5-19", active_staff_count=-1, open_vacancy_count=0,
            )

    def test_canonical_employee_band_supplies_only_its_minimum_floor(self):
        demand = staffing_demand_from_employee_band(
            employee_band="5-19",
            staff_shift_patterns=("single_or_split_day", "weekday"),
        )
        self.assertEqual(demand, {"staffing_floor": 5, "approved_weekly_hours": 40})
        self.assertIsNone(staffing_demand_from_employee_band(
            employee_band="unknown", staff_shift_patterns=("weekday",)
        ))
        self.assertIsNone(staffing_demand_from_employee_band(
            employee_band="19-5", staff_shift_patterns=("weekday",)
        ))

    def test_rotating_shift_does_not_invent_contract_hours(self):
        self.assertIsNone(staffing_demand_from_employee_band(
            employee_band="5-19", staff_shift_patterns=("rotating_24_hour",)
        ))

    def test_does_not_open_duplicate_or_unneeded_vacancies(self):
        self.assertIsNone(plan_civilian_vacancy(
            employer(active_staff_count=3), world_tick=1
        ))
        self.assertIsNone(plan_civilian_vacancy(
            employer(open_vacancy_count=3), world_tick=1
        ))

    def test_skips_inactive_unknown_or_ambiguous_business_profiles(self):
        self.assertIsNone(plan_civilian_vacancy(
            employer(business_status="temporarily_inactive"), world_tick=1
        ))
        self.assertIsNone(plan_civilian_vacancy(
            employer(sector="unknown_sector", primary_activity="unclassified local enterprise"), world_tick=1
        ))
        self.assertIsNone(plan_civilian_vacancy(
            employer(staff_shift_patterns=("weekday", "rotating_24_hour")), world_tick=1
        ))

    def test_rejects_invalid_tick_and_staffing_counts(self):
        with self.assertRaises(BP33VacancyPlanningError):
            plan_civilian_vacancy(employer(), world_tick=-1)
        with self.assertRaises(BP33VacancyPlanningError):
            plan_civilian_vacancy(employer(active_staff_count=True), world_tick=1)

    def test_opens_one_vacancy_through_controlled_writer(self):
        read = Connection([("SWBIZ-000001", 0, 0)])
        command = Connection([("CIVREQ-SWBIZ-000001-5", "open", False)])
        permissions = []
        profile = {
            "business_id": "SWBIZ-000001", "sector": "retail_trade",
            "primary_activity": "supermarket grocery retail", "business_status": "active",
            "establishment_id": "SWEST-000001", "employee_band": "1-4",
            "staff_shift_patterns": ("single_or_split_day", "weekday"),
        }
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: read,
            command_connect=lambda: command,
            authorize=lambda *args: permissions.append(args) or True,
            staffing_demand_for=staffing_demand_from_employee_band,
            employer_profile_provider=lambda tick: [profile],
        )
        result = generator.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "vacancy_opened")
        self.assertEqual(result["opened"], 1)
        self.assertEqual(result["staffing_position"], {
            "staffing_target": 1, "assigned_staff": 0,
            "open_vacancies": 0, "remaining_need": 1,
        })
        self.assertEqual(len(permissions), 1)
        self.assertEqual(permissions[0][0], "npc.employment.requisition.open")
        self.assertIn("unnest(%s::text[])", read.value.query)
        self.assertNotIn("sw_property.business_daily_schedule", read.value.query)
        self.assertEqual(read.value.params, (["SWBIZ-000001"],))
        self.assertIn("sw_hr.open_civilian_requisition", command.value.query)
        self.assertEqual(command.value.params[0], result["requisition_id"])

    def test_uses_archive_backed_bp04_profiles_without_typed_business_tables(self):
        read = Connection([("SWBIZ-000001", 0, 0)])
        command = Connection([("CIVREQ-SWBIZ-000001-5", "open", False)])
        provider_calls = []
        profile = {
            "business_id": "SWBIZ-000001",
            "sector": "retail_trade",
            "primary_activity": "supermarket grocery retail",
            "business_status": "active",
            "establishment_id": "SWEST-000001",
            "employee_band": "1-4",
            "staff_shift_patterns": ("weekday",),
        }
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: read,
            command_connect=lambda: command,
            authorize=lambda *args: True,
            employer_profile_provider=lambda tick: provider_calls.append(tick) or [profile],
        )
        result = generator.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "vacancy_opened")
        self.assertEqual(provider_calls, [5])
        self.assertIn("unnest(%s::text[])", read.value.query)
        self.assertNotIn("sw_property.business_daily_schedule", read.value.query)
        self.assertEqual(read.value.params, (["SWBIZ-000001"],))

    def test_does_not_open_orphan_vacancy_without_eligible_candidate(self):
        read = Connection([("SWBIZ-000001", 0, 0)])
        command = Connection()
        profile = {
            "business_id": "SWBIZ-000001",
            "sector": "retail_trade",
            "primary_activity": "supermarket grocery retail",
            "business_status": "active",
            "establishment_id": "SWEST-000001",
            "employee_band": "1-4",
            "staff_shift_patterns": ("weekday",),
        }
        checked = []
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: read,
            command_connect=lambda: command,
            authorize=lambda *args: True,
            employer_profile_provider=lambda tick: [profile],
            candidate_available_for_plan=lambda plan, tick: checked.append((plan["occupation_id"], tick)) or False,
        )
        result = generator.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "no_eligible_candidates")
        self.assertEqual(result["opened"], 0)
        self.assertEqual(checked, [("OCC-RET-001", 5)])
        self.assertIsNone(command.value.query)

    def test_candidate_availability_callback_must_return_a_boolean(self):
        profile = {
            "business_id": "SWBIZ-000001",
            "sector": "retail_trade",
            "primary_activity": "supermarket grocery retail",
            "business_status": "active",
            "establishment_id": "SWEST-000001",
            "employee_band": "1-4",
            "staff_shift_patterns": ("weekday",),
        }
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: Connection([("SWBIZ-000001", 0, 0)]),
            command_connect=lambda: Connection(),
            authorize=lambda *args: True,
            employer_profile_provider=lambda tick: [profile],
            candidate_available_for_plan=lambda plan, tick: None,
        )
        with self.assertRaises(BP33VacancyPlanningError):
            generator.run_cycle(world_tick=5)
    def test_archive_provider_rejects_duplicate_business_identity(self):
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: Connection(),
            command_connect=lambda: Connection(),
            authorize=lambda *args: True,
            employer_profile_provider=lambda tick: [
                {"business_id": "SWBIZ-000001"}, {"business_id": "SWBIZ-000001"}
            ],
        )
        with self.assertRaises(BP33VacancyPlanningError):
            generator.run_cycle(world_tick=5)
    def test_bp42_denial_prevents_vacancy_write(self):
        read = Connection([("SWBIZ-000001", 0, 0)])
        called = []
        profile = {
            "business_id": "SWBIZ-000001", "sector": "retail_trade",
            "primary_activity": "supermarket grocery retail", "business_status": "active",
            "establishment_id": "SWEST-000001", "employee_band": "1-4",
            "staff_shift_patterns": ("single_or_split_day",),
        }
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: read,
            command_connect=lambda: called.append(True),
            authorize=lambda *args: False,
            staffing_demand_for=staffing_demand_from_employee_band,
            employer_profile_provider=lambda tick: [profile],
        )
        with self.assertRaises(PermissionError):
            generator.run_cycle(world_tick=5)
        self.assertEqual(called, [])

    def test_cycle_reports_staffing_position_for_each_scanned_employer(self):
        read = Connection([("SWBIZ-000001", 2, 1), ("SWBIZ-000002", 3, 0)])
        profiles = [
            {"business_id": "SWBIZ-000001", "sector": "retail_trade", "primary_activity": "supermarket",
             "business_status": "active", "establishment_id": "SWEST-000001", "employee_band": "5-19",
             "staff_shift_patterns": ("single_or_split_day",)},
            {"business_id": "SWBIZ-000002", "sector": "retail_trade", "primary_activity": "supermarket",
             "business_status": "active", "establishment_id": "SWEST-000002", "employee_band": "3-9",
             "staff_shift_patterns": ("single_or_split_day",)},
        ]
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: read,
            command_connect=lambda: Connection([("CIVREQ-SWBIZ-000001-5", "open", False)]),
            authorize=lambda *args: True,
            staffing_demand_for=lambda **kwargs: None,
            employer_profile_provider=lambda tick: profiles,
        )
        result = generator.run_cycle(world_tick=5)
        self.assertEqual(result["staffing_totals"], {
            "employers_counted": 2, "staffing_target": 8,
            "assigned_staff": 5, "open_vacancies": 1, "remaining_need": 2,
        })
        self.assertEqual(result["staffing_positions"][0]["business_id"], "SWBIZ-000001")
        self.assertEqual(result["staffing_positions"][0]["remaining_need"], 2)
        self.assertEqual(result["staffing_positions"][1]["remaining_need"], 0)

    def test_uses_canonical_employee_band_as_default_staffing_demand(self):
        read = Connection([("SWBIZ-000001", 0, 0)])
        command = Connection([("CIVREQ-SWBIZ-000001-5", "open", False)])
        profile = {
            "business_id": "SWBIZ-000001", "sector": "retail_trade",
            "primary_activity": "supermarket grocery retail", "business_status": "active",
            "establishment_id": "SWEST-000001", "employee_band": "1-4",
            "staff_shift_patterns": ("single_or_split_day",),
        }
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: read,
            command_connect=lambda: command,
            authorize=lambda *args: True,
            employer_profile_provider=lambda tick: [profile],
        )
        result = generator.run_cycle(world_tick=5)
        self.assertEqual(result["status"], "vacancy_opened")
        self.assertEqual(result["staffing_position"]["staffing_target"], 1)
        self.assertEqual(result["staffing_position"]["remaining_need"], 1)

    def test_idle_when_no_employer_needs_staff(self):
        generator = PostgresBP33CivilianVacancyGenerator(
            read_connect=lambda: Connection(),
            command_connect=lambda: (_ for _ in ()).throw(AssertionError("no vacancy write")),
            authorize=lambda *args: True,
            employer_profile_provider=lambda tick: (),
        )
        self.assertEqual(generator.run_cycle(world_tick=1)["status"], "idle")


if __name__ == "__main__":
    unittest.main()
