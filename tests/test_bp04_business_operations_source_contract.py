import json
import unittest
from collections import defaultdict
from pathlib import Path


class BP04BusinessOperationsSourceContractTests(unittest.TestCase):
    def test_business_operations_source_matches_bp33_roster_support_contract(self):
        path = Path(__file__).resolve().parents[1] / "data" / "business" / "saltwater-business-operations-v1.json"
        document = json.loads(path.read_text(encoding="utf-8"))
        table = document["tables"]["daily_schedules"]
        rows = [dict(zip(table["columns"], values)) for values in table["rows"]]

        self.assertEqual(len(rows), 70_000)
        by_business = defaultdict(list)
        for row in rows:
            by_business[row["business_id"]].append(row)
        self.assertEqual(len(by_business), 10_000)
        self.assertTrue(all(len(schedules) == 7 for schedules in by_business.values()))
        self.assertTrue(all({row["day_number"] for row in schedules} == set(range(7)) for schedules in by_business.values()))

        active = {business_id: schedules for business_id, schedules in by_business.items()
                  if all(row["operating_status"] == "active" for row in schedules)}
        self.assertEqual(len(active), 9_400)

        supported = set()
        unsupported = set()
        observed_patterns = set()
        for business_id, schedules in active.items():
            patterns = {row["staff_shift_pattern"] for row in schedules if row["staff_shift_pattern"] not in (None, "", "none")}
            observed_patterns.update(patterns)
            if patterns and patterns.issubset({"single_or_split_day", "weekday"}):
                supported.add(business_id)
            else:
                unsupported.add(business_id)

        self.assertEqual(len(supported), 6_274)
        self.assertEqual(len(unsupported), 3_126)
        self.assertEqual(observed_patterns, {"single_or_split_day", "weekday", "rotating_24_hour", "on_call", "scheduled"})


if __name__ == "__main__":
    unittest.main()