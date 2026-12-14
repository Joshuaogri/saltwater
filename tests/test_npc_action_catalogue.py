from runtime.npc_action_catalogue import NPC_ACTIONS, NPC_ACTION_BY_ID, actions_for_role

def test_catalogue_contains_2000_unique_action_definitions():
    assert len(NPC_ACTIONS) == 2000
    assert len(NPC_ACTION_BY_ID) == 2000
    assert len({item.action_id for item in NPC_ACTIONS}) == 2000
    assert len({item.name.casefold() for item in NPC_ACTIONS}) == 2000

def test_all_fifteen_action_categories_are_present():
    assert {item.category for item in NPC_ACTIONS} == {"daily", "employment", "business", "shopping", "transport", "education", "social", "family", "recreation", "health", "crime", "police", "justice", "civic", "emergency"}

def test_role_filter_returns_only_eligible_actions():
    assert actions_for_role("business_operator")
    assert all("business_operator" in item.eligible_roles for item in actions_for_role("business_operator"))
    assert all("resident" in item.eligible_roles for item in actions_for_role("resident"))

def test_all_actions_have_conditions_durations_and_outcomes():
    assert all(item.prerequisites and item.duration_ticks > 0 and item.outcome_code for item in NPC_ACTIONS)

def test_all_action_category_totals_match_the_approved_plan():
    assert all(actions_for_role(role) for role in ("resident", "student", "teacher", "job_seeker"))
    expected = {
        "daily": 150, "employment": 180, "business": 160, "shopping": 120,
        "social": 180, "family": 130, "education": 100, "transport": 140,
        "recreation": 140, "health": 120, "crime": 180, "police": 180,
        "justice": 80, "civic": 60, "emergency": 80,
    }
    assert {category: sum(item.category == category for item in NPC_ACTIONS)
            for category in expected} == expected

def test_catalogue_has_the_full_2000_action_target_and_stable_ids():
    assert len(NPC_ACTIONS) == 2000
    assert NPC_ACTIONS[0].action_id == "NPC-ACT-0001"
    assert NPC_ACTIONS[119].action_id == "NPC-ACT-0120"
    assert NPC_ACTIONS[-1].action_id == "NPC-ACT-2000"
    assert len({action.name.casefold() for action in NPC_ACTIONS}) == 2000
    assert all(action.prerequisites and action.outcome_code for action in NPC_ACTIONS)

def test_all_major_npc_role_groups_have_catalogue_actions():
    for role in ("resident", "employed", "business_operator", "student", "police_officer", "justice_official"):
        assert actions_for_role(role)


def test_employed_npc_actions_require_current_bp33_employment():
    employed_actions = actions_for_role("employed")
    assert employed_actions
    assert all("employment_active" in action.prerequisites
               for action in employed_actions)
