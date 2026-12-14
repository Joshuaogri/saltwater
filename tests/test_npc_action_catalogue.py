from runtime.npc_action_catalogue import NPC_ACTIONS, NPC_ACTION_BY_ID, actions_for_role

def test_batch_one_contains_60_unique_action_definitions():
    assert len(NPC_ACTIONS) == 120
    assert len(NPC_ACTION_BY_ID) == 120
    assert len({item.action_id for item in NPC_ACTIONS}) == 60
    assert len({item.name.casefold() for item in NPC_ACTIONS}) == 60

def test_daily_living_employment_and_business_categories_are_present():
    assert {item.category for item in NPC_ACTIONS} == {"daily", "work", "business", "shopping", "transport", "education", "social"}

def test_role_filter_returns_only_eligible_actions():
    assert actions_for_role("business_operator")
    assert all("business_operator" in item.eligible_roles for item in actions_for_role("business_operator"))
    assert all("resident" in item.eligible_roles for item in actions_for_role("resident"))

def test_all_actions_have_conditions_durations_and_outcomes():
    assert all(item.prerequisites and item.duration_ticks > 0 and item.outcome_code for item in NPC_ACTIONS)

def test_batch_two_adds_shopping_transport_education_and_social_actions():
    assert all(actions_for_role(role) for role in ("resident", "student", "teacher", "job_seeker"))
    assert sum(item.category == "shopping" for item in NPC_ACTIONS) == 15
    assert sum(item.category == "transport" for item in NPC_ACTIONS) == 15
    assert sum(item.category == "education" for item in NPC_ACTIONS) == 15
    assert sum(item.category == "social" for item in NPC_ACTIONS) == 15
