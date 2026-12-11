"""BP14 comprehensive, deterministic occurrence-context expansion.

This layer enriches the existing BP14 generator without replacing the canonical
crime catalogue, NPC Director, simulation clock, BP12 incident or BP15 case.
All profiles are fictional, non-operational context. Hidden relationship data
is held separately and never appears in player-facing projections.
"""
from __future__ import annotations

from dataclasses import asdict, dataclass
import json
import random
from pathlib import Path
from typing import Any

from runtime.bp14_crime_generation import generate_occurrence
from runtime.crime_occurrence import CrimeOccurrence, WorldLocation, WorldPerson
from runtime.crime_scenario_catalogue import load_catalogue
from runtime.bp13_game_crime_hierarchy import game_crime_hierarchy
from runtime.bp14_realism import compatible_archetypes, apply_variation_effects, validate_contextual_coherence

ROOT = Path(__file__).resolve().parents[1]
CATALOGUE_PATH = ROOT / "data" / "crime" / "bp14_expansion_catalogue_v1.json"
DETAILED_ARCHETYPES_PATH = ROOT / "data" / "crime" / "bp14_detailed_scenario_archetypes_v1.json"


@dataclass(frozen=True, slots=True)
class ExpandedCrimeOccurrence:
    occurrence: CrimeOccurrence
    setting_context: dict[str, Any]
    detailed_archetype: dict[str, Any] | None
    variation_profile_code: str | None
    impact_profile: dict[str, Any]
    reporting_path: dict[str, Any]
    witness_context: dict[str, Any]
    uncertainty_factors: tuple[dict[str, Any], ...]
    aftermath_profile: dict[str, Any]
    recurrence_profile: dict[str, Any]
    environmental_context: dict[str, Any]
    economic_context: dict[str, Any]
    affected_party_context: dict[str, Any]
    institutional_context: dict[str, Any]
    chronology_profile: dict[str, Any]
    contextual_timeline: tuple[dict[str, Any], ...]
    hidden_relationship_context: dict[str, str]
    variation_effects: dict[str, Any]


def load_expansion_catalogue(path: Path = CATALOGUE_PATH) -> dict[str, Any]:
    """Load and validate the versioned expansion catalogue."""
    payload = json.loads(path.read_text(encoding="utf-8"))
    required = (
        "setting_contexts", "relationship_contexts", "impact_profiles",
        "reporting_paths", "witness_contexts", "uncertainty_factors",
        "aftermath_profiles", "recurrence_profiles", "environmental_contexts",
        "economic_contexts", "affected_party_contexts", "institutional_contexts",
        "chronology_profiles", "discovery_stages",
    )
    for key in required:
        rows = payload.get(key)
        if not isinstance(rows, list) or not rows:
            raise ValueError(f"BP14 expansion catalogue requires non-empty {key}")
        codes = [row.get("code") for row in rows]
        if any(not isinstance(code, str) or not code for code in codes):
            raise ValueError(f"BP14 expansion catalogue has invalid code in {key}")
        if len(codes) != len(set(codes)):
            raise ValueError(f"BP14 expansion catalogue has duplicate codes in {key}")
    return payload


def load_detailed_scenario_archetypes(path: Path = DETAILED_ARCHETYPES_PATH) -> dict[str, Any]:
    """Load the detailed archetype catalogue covering all BP13 families."""
    payload = json.loads(path.read_text(encoding="utf-8"))
    rows = payload.get("archetypes")
    if not isinstance(rows, list) or not rows:
        raise ValueError("BP14 detailed archetype catalogue is empty")
    ids = [row.get("scenario_type_id") for row in rows]
    if len(ids) != len(set(ids)):
        raise ValueError("BP14 detailed archetype IDs must be unique")
    category_rows = {
        category["saltwater_code"]: category
        for category in game_crime_hierarchy()["categories"]
    }
    for row in rows:
        category = category_rows.get(row.get("offence_family_code"))
        if category is None:
            raise ValueError("BP14 detailed archetype references an unknown BP13 crime category")
        family_codes = {family["code"] for family in category["families"]}
        if row.get("gameplay_family_code") not in family_codes:
            raise ValueError("BP14 detailed archetype family does not belong to its crime category")
    if len(rows) != 1960 or payload.get("crime_category_count") != 29 or payload.get("gameplay_family_count") != 196:
        raise ValueError("BP14 detailed archetype catalogue does not cover the approved 29/196 hierarchy")
    return payload


def setting_context_code_for_pattern(context_code: str) -> str:
    """Resolve catalogue location context to one coherent fictional city setting."""
    if not isinstance(context_code, str) or not context_code:
        raise ValueError("scenario context pattern code is required")
    if context_code in {"WATERWAY", "PROTECTED_HABITAT", "WASTE_FACILITY", "WILDLIFE_HABITAT"}:
        return "ENVIRONMENTAL_AND_LAND_USE"
    if context_code in {"VETERINARY_SERVICE", "ANIMAL_CARE_FACILITY", "MARKETPLACE"}:
        return "ANIMAL_AND_VETERINARY"
    if context_code in {"COURT_FACILITY", "CUSTODY_FACILITY", "WITNESS_COMMUNITY", "POLICE_INSTITUTION"}:
        return "COURT_AND_JUSTICE"
    if context_code in {"TAX_AUTHORITY", "INSURANCE_SERVICE", "PORT_LOGISTICS"}:
        return "FINANCIAL_AND_REGULATORY"
    if context_code in {"VESSEL", "COASTAL_HARBOUR", "SHIPPING_OPERATOR", "FISHERIES", "PORT_AUTHORITY", "OFFSHORE_SITE"}:
        return "MARITIME_AND_VESSEL"
    if context_code in {"PUBLIC_VENUE", "PUBLIC_EVENT", "CIVIC_SPACE", "EVENT_VENUE", "PUBLIC_STREET"}:
        return "PUBLIC_ORDER_AND_EVENTS"
    if context_code in {"BORDER_OFFICE", "IMMIGRATION_SERVICE"}:
        return "BORDER_AND_MIGRATION"
    if context_code in {"BUSINESS_REGULATOR", "BUSINESS_REGISTRATION"}:
        return "PUBLIC_SERVICE_DELIVERY"
    if context_code.startswith(("COMMERCIAL_DISTRICT", "COMMERCIAL_OFFICE", "COMMERCIAL_PREMISES", "COMMERCIAL_SUPPLIER", "SERVICE_BUSINESS", "SMALL_BUSINESS")):
        return "WORKPLACE_RELATIONSHIPS"
    if context_code.startswith(("RESIDENTIAL", "OCCUPIED_RESIDENCE", "PRIVATE_RESIDENCE", "VACANT_RESIDENCE", "PERSONAL_RELATIONSHIP", "PRIVATE_RELATIONSHIP")):
        return "RESIDENTIAL_DAILY_LIFE"
    if context_code.startswith("RETAIL") or context_code in {"CASH_COLLECTION"}:
        return "RETAIL_CUSTOMER_ACTIVITY"
    if context_code.startswith(("OFFICE", "WORKPLACE", "EMPLOYMENT", "CONSTRUCTION", "AGRICULTURAL", "INDUSTRIAL", "CONTRACT", "PROCUREMENT", "BUSINESS", "CORPORATE", "PRIVATE_COMPANY", "CONTRACTOR")):
        return "WORKPLACE_RELATIONSHIPS"
    if context_code.startswith(("MARITIME", "FREIGHT", "WAREHOUSE", "LOGISTICS", "AIRPORT", "COMMERCIAL_PORT", "PRIVATE_STORAGE")):
        return "PORT_LOGISTICS_ACTIVITY"
    if context_code.startswith(("TRANSPORT", "ROAD_CHECKPOINT", "VEHICLE", "TRAVEL")):
        return "TRANSPORT_AND_TRAVEL"
    if context_code.startswith(("HOSPITALITY", "TEMPORARY_ACCOMMODATION")):
        return "HOSPITALITY_AND_LEISURE"
    if context_code.startswith("EDUCATION"):
        return "EDUCATION_AND_CAMPUS"
    if context_code.startswith("HEALTH"):
        return "HEALTH_AND_CARE"
    if context_code.startswith(("FINANCIAL", "BANKING", "INSURANCE", "FUNDRAISING", "CHARITY")):
        return "FINANCIAL_AND_COMMERCIAL"
    if context_code.startswith(("PUBLIC", "INSTITUTIONAL", "POLICE", "LICENSING", "UTILITIES", "TRANSPORT_AUTHORITY")):
        return "PUBLIC_SERVICE_DELIVERY"
    if context_code.startswith(("DIGITAL", "ONLINE", "COMMUNICATIONS", "PERSONAL_DEVICE")):
        return "DIGITAL_AND_REMOTE_ACTIVITY"
    if context_code.startswith(("COMMUNITY", "EVENT", "OPEN_SPACE", "REMOTE", "CITY_EDGE", "MIXED_USE")):
        return "COMMUNITY_AND_CIVIC_LIFE"
    return "COMMUNITY_AND_CIVIC_LIFE"


_IMPACT_BY_FAMILY = {
    "THEFT": ("LIMITED_PROPERTY_LOSS", "SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION", "IMPACT_NOT_YET_ESTABLISHED"),
    "BURGLARY": ("SIGNIFICANT_PROPERTY_LOSS", "PERSONAL_DISTRESS", "LIMITED_PROPERTY_LOSS", "IMPACT_NOT_YET_ESTABLISHED"),
    "ROBBERY": ("PERSONAL_DISTRESS", "PHYSICAL_HARM_REPORTED", "LIMITED_PROPERTY_LOSS", "MULTIPLE_AFFECTED_PARTIES"),
    "FRAUD": ("SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION", "DIGITAL_OR_DATA_IMPACT", "IMPACT_NOT_YET_ESTABLISHED"),
    "EMBEZZLEMENT": ("SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION", "IMPACT_NOT_YET_ESTABLISHED"),
    "EXTORTION": ("PERSONAL_DISTRESS", "SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION"),
    "ASSAULT": ("PHYSICAL_HARM_REPORTED", "PERSONAL_DISTRESS", "MULTIPLE_AFFECTED_PARTIES"),
    "HOMICIDE": ("PHYSICAL_HARM_REPORTED", "PERSONAL_DISTRESS", "MULTIPLE_AFFECTED_PARTIES"),
    "UNLAWFUL_RESTRAINT": ("PHYSICAL_HARM_REPORTED", "PERSONAL_DISTRESS", "MULTIPLE_AFFECTED_PARTIES"),
    "ARSON": ("SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION", "COMMUNITY_WIDE_CONCERN"),
    "SABOTAGE": ("BUSINESS_INTERRUPTION", "PUBLIC_SERVICE_DISRUPTION", "SIGNIFICANT_PROPERTY_LOSS"),
    "CYBER_INTRUSION": ("DIGITAL_OR_DATA_IMPACT", "SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION"),
    "IDENTITY_DOCUMENT_ABUSE": ("DIGITAL_OR_DATA_IMPACT", "SIGNIFICANT_PROPERTY_LOSS", "PERSONAL_DISTRESS"),
    "EXPLOITATION": ("PERSONAL_DISTRESS", "PHYSICAL_HARM_REPORTED", "MULTIPLE_AFFECTED_PARTIES"),
    "CORRUPTION": ("BUSINESS_INTERRUPTION", "SIGNIFICANT_PROPERTY_LOSS", "PUBLIC_SERVICE_DISRUPTION"),
    "SMUGGLING": ("BUSINESS_INTERRUPTION", "PUBLIC_SERVICE_DISRUPTION", "SIGNIFICANT_PROPERTY_LOSS"),
    "SEXUAL_VIOLENCE": ("PHYSICAL_HARM_REPORTED", "PERSONAL_DISTRESS", "MULTIPLE_AFFECTED_PARTIES"),
    "DRUG_OFFENCES": ("PERSONAL_DISTRESS", "BUSINESS_INTERRUPTION", "PUBLIC_SERVICE_DISRUPTION"),
    "WEAPONS_OFFENCES": ("PHYSICAL_HARM_REPORTED", "PERSONAL_DISTRESS", "PUBLIC_SERVICE_DISRUPTION"),
    "PUBLIC_ORDER": ("COMMUNITY_WIDE_CONCERN", "BUSINESS_INTERRUPTION", "PERSONAL_DISTRESS"),
    "STALKING_HARASSMENT": ("PERSONAL_DISTRESS", "DIGITAL_OR_DATA_IMPACT", "COMMUNITY_WIDE_CONCERN"),
    "ENVIRONMENTAL_OFFENCES": ("COMMUNITY_WIDE_CONCERN", "PUBLIC_SERVICE_DISRUPTION", "BUSINESS_INTERRUPTION"),
    "ANIMAL_CRUELTY": ("PHYSICAL_HARM_REPORTED", "PERSONAL_DISTRESS", "COMMUNITY_WIDE_CONCERN"),
    "JUSTICE_OBSTRUCTION": ("PERSONAL_DISTRESS", "PUBLIC_SERVICE_DISRUPTION", "BUSINESS_INTERRUPTION"),
    "FINANCIAL_CRIME": ("SIGNIFICANT_PROPERTY_LOSS", "BUSINESS_INTERRUPTION", "DIGITAL_OR_DATA_IMPACT"),
    "MARITIME_SECURITY": ("BUSINESS_INTERRUPTION", "PUBLIC_SERVICE_DISRUPTION", "COMMUNITY_WIDE_CONCERN"),
    "ORGANISED_CRIME": ("PERSONAL_DISTRESS", "BUSINESS_INTERRUPTION", "COMMUNITY_WIDE_CONCERN"),
    "TERRORISM": ("COMMUNITY_WIDE_CONCERN", "PHYSICAL_HARM_REPORTED", "PUBLIC_SERVICE_DISRUPTION"),
    "BORDER_IMMIGRATION": ("PERSONAL_DISTRESS", "PUBLIC_SERVICE_DISRUPTION", "BUSINESS_INTERRUPTION"),
}

def impact_profile_codes_for_family(family_code: str) -> tuple[str, ...]:
    """Return only impact profiles coherent with a BP13 crime family."""
    try:
        return _IMPACT_BY_FAMILY[family_code]
    except KeyError as exc:
        raise ValueError(f"no BP14 impact profile mapping for crime family: {family_code}") from exc


def generate_expanded_occurrence(
    *,
    occurrence_id: str,
    seed: int,
    occurred_tick: int,
    location: WorldLocation,
    people: tuple[WorldPerson, ...] | list[WorldPerson],
    scenario_type_id: str | None = None,
    social_relationship: object | None = None,
    gameplay_family_code: str | None = None,
    detailed_archetype_id: str | None = None,
) -> ExpandedCrimeOccurrence:
    """Generate a complete contextual occurrence from the existing BP14 truth."""
    catalogue = load_expansion_catalogue()
    detailed_catalogue = load_detailed_scenario_archetypes()
    rng = random.Random(seed ^ 0x14B014)
    choose = lambda key: dict(rng.choice(catalogue[key]))
    detailed_rows = detailed_catalogue["archetypes"]
    detailed = None
    if detailed_archetype_id is not None:
        detailed = next((row for row in detailed_rows if row["scenario_type_id"] == detailed_archetype_id), None)
        if detailed is None:
            raise ValueError("unknown detailed BP14 archetype ID")
        if gameplay_family_code is not None and detailed["gameplay_family_code"] != gameplay_family_code:
            raise ValueError("detailed archetype does not belong to the requested gameplay family")
    elif gameplay_family_code is not None:
        family_rows = compatible_archetypes(detailed_rows, gameplay_family_code)
        detailed = rng.choice(family_rows)
    elif scenario_type_id is None:
        detailed = rng.choice(detailed_rows)
    elif scenario_type_id.startswith("SWCRX-"):
        detailed = next((row for row in detailed_rows if row["scenario_type_id"] == scenario_type_id), None)
        if detailed is None:
            raise ValueError("unknown detailed BP14 archetype ID")

    if detailed is not None:
        base = generate_occurrence(
            occurrence_id=occurrence_id, seed=seed, occurred_tick=occurred_tick,
            location=location, people=people, detailed_archetype=detailed,
        )
        template = detailed
    else:
        base = generate_occurrence(
            occurrence_id=occurrence_id, seed=seed, occurred_tick=occurred_tick,
            location=location, people=people, scenario_type_id=scenario_type_id,
        )
        template = next(row for row in load_catalogue() if row["scenario_type_id"] == base.scenario_type_id)
    variation_code = rng.choice(detailed["variation_options"]) if detailed is not None else None
    context_code = template["context_pattern_code"]
    setting_code = setting_context_code_for_pattern(context_code)
    setting = dict(next(row for row in catalogue["setting_contexts"] if row["code"] == setting_code))

    allowed_impacts = impact_profile_codes_for_family(base.offence_family_code)
    impact_rows = [row for row in catalogue["impact_profiles"] if row["code"] in allowed_impacts]
    if not impact_rows:
        raise ValueError(f"BP14 impact profiles are missing for crime family: {base.offence_family_code}")
    impact = dict(rng.choice(impact_rows))
    reporting = choose("reporting_paths")
    witness_rows = catalogue["witness_contexts"]
    if any(fact.channel == "witness_observation" for fact in base.facts):
        witness_rows = [row for row in witness_rows if row["code"] != "NO_KNOWN_WITNESS"]
    else:
        witness_rows = [row for row in witness_rows if row["code"] == "NO_KNOWN_WITNESS"]
    witness = dict(rng.choice(witness_rows))
    aftermath = choose("aftermath_profiles")
    recurrence = choose("recurrence_profiles")
    environmental = choose("environmental_contexts")
    economic = choose("economic_contexts")
    affected_party = choose("affected_party_contexts")
    institutional = choose("institutional_contexts")
    chronology = choose("chronology_profiles")



    # One or two uncertainty factors are selected without replacement.
    uncertainty_pool = [
        row for row in catalogue["uncertainty_factors"]
        if row["code"] != "NO_SPECIAL_UNCERTAINTY_FLAG"
    ]
    uncertainty = tuple(dict(row) for row in rng.sample(uncertainty_pool, k=2))
    relationship = choose("relationship_contexts")
    relationship["perpetrator_person_id"] = base.hidden_truth.perpetrator_person_id
    relationship["victim_person_id"] = base.hidden_truth.victim_person_id
    relationship["context_is_hidden_until_bingo"] = "true"
    relationship["verification_state"] = "UNVERIFIED"
    relationship["authority"] = "BP14_GENERATED_CONTEXT_NOT_A_BP36_VERIFIED_RELATIONSHIP"
    relationship["source_ref"] = None
    if social_relationship is not None:
        parties = getattr(social_relationship, "party_refs", ())
        if not {base.hidden_truth.perpetrator_person_id, base.hidden_truth.victim_person_id}.issubset(set(parties)):
            raise ValueError("supplied BP36 relationship must link the generated perpetrator and victim")
        relationship_type = str(getattr(social_relationship, "relationship_type", "")).upper()
        type_map = {
            "FAMILY": "FAMILY_OR_HOUSEHOLD", "HOUSEHOLD": "FAMILY_OR_HOUSEHOLD",
            "FRIEND": "FRIEND_OR_ACQUAINTANCE", "ACQUAINTANCE": "FRIEND_OR_ACQUAINTANCE",
            "WORK": "WORKPLACE_CONNECTION", "COLLEAGUE": "WORKPLACE_CONNECTION",
            "COMMERCIAL": "COMMERCIAL_CONNECTION", "BUSINESS": "COMMERCIAL_CONNECTION",
            "NEIGHBOUR": "NEIGHBOURHOOD_CONNECTION", "NEIGHBOR": "NEIGHBOURHOOD_CONNECTION",
            "FORMER": "FORMER_RELATIONSHIP", "ONLINE": "ONLINE_ONLY_CONNECTION",
            "STRANGER": "NO_ESTABLISHED_CONNECTION",
        }
        mapped_code = type_map.get(relationship_type, "KNOWN_PERSONAL")
        relationship = dict(next(row for row in catalogue["relationship_contexts"] if row["code"] == mapped_code))
        relationship.update({
            "perpetrator_person_id": base.hidden_truth.perpetrator_person_id,
            "victim_person_id": base.hidden_truth.victim_person_id,
            "context_is_hidden_until_bingo": "true",
            "verification_state": str(getattr(social_relationship, "verification", "UNVERIFIED")),
            "relationship_status": str(getattr(social_relationship, "status", "ASSERTED")),
            "authority": "BP36_SOCIAL_CONTEXT",
            "source_ref": str(getattr(social_relationship, "source_ref", "")),
        })

    profiles, variation_effects = apply_variation_effects(
        variation_code, catalogue=catalogue, profiles={
            "chronology": chronology, "recurrence": recurrence, "reporting": reporting,
            "affected": affected_party, "institutional": institutional,
            "environment": environmental, "economic": economic, "relationship": relationship,
        },
    )
    chronology = profiles["chronology"]
    recurrence = profiles["recurrence"]
    reporting = profiles["reporting"]
    affected_party = profiles["affected"]
    institutional = profiles["institutional"]
    environmental = profiles["environment"]
    economic = profiles["economic"]
    relationship = profiles["relationship"]

    stages = list(chronology["stages"])
    offsets = [0, 1, 2, 4, 6, 8]
    timeline = tuple(
        {
            "stage": stage,
            "tick": occurred_tick + offsets[index],
            "available_tick": occurred_tick + offsets[index],
            "description": stage.replace("_", " ").capitalize() + " is part of the occurrence chronology.",
        }
        for index, stage in enumerate(stages)
    )
    validate_contextual_coherence(
        family_code=base.offence_family_code, impact=impact, witness=witness,
        has_witness_fact=any(fact.channel == "witness_observation" for fact in base.facts),
        chronology=chronology, timeline=timeline,
    )
    return ExpandedCrimeOccurrence(
        occurrence=base,
        setting_context=setting,
        detailed_archetype=dict(detailed) if detailed is not None else None,
        variation_profile_code=variation_code,
        impact_profile=impact,
        reporting_path=reporting,
        witness_context=witness,
        uncertainty_factors=uncertainty,
        aftermath_profile=aftermath,
        recurrence_profile=recurrence,
        environmental_context=environmental,
        economic_context=economic,
        affected_party_context=affected_party,
        institutional_context=institutional,
        chronology_profile=chronology,
        contextual_timeline=timeline,
        hidden_relationship_context=relationship,
        variation_effects=variation_effects,
    )


def expanded_player_occurrence_view(
    expanded: ExpandedCrimeOccurrence, *, current_tick: int
) -> dict[str, Any]:
    """Return contextual information available by tick; never expose hidden truth."""
    if not isinstance(expanded, ExpandedCrimeOccurrence):
        raise TypeError("a trusted expanded BP14 occurrence is required")
    base = expanded.occurrence
    if current_tick < base.occurred_tick:
        raise ValueError("player projection cannot precede the occurrence")
    return {
        **base.player_brief(as_of_tick=current_tick),
        "expansion_version": "SW-BP14-EXPANSION-V1",
        "detailed_archetype_id": (
            expanded.detailed_archetype["scenario_type_id"]
            if expanded.detailed_archetype is not None and current_tick >= base.occurred_tick + 1 else None
        ),
        "gameplay_family_code": (
            expanded.detailed_archetype["gameplay_family_code"]
            if expanded.detailed_archetype is not None and current_tick >= base.occurred_tick + 1 else None
        ),
        "gameplay_family_label": (
            expanded.detailed_archetype["gameplay_family_label"]
            if expanded.detailed_archetype is not None and current_tick >= base.occurred_tick + 1 else None
        ),
        "scenario_detail_title": (
            expanded.detailed_archetype["scenario_title"]
            if expanded.detailed_archetype is not None and current_tick >= base.occurred_tick + 1 else None
        ),
        "variation_profile_code": (
            expanded.variation_profile_code
            if current_tick >= base.occurred_tick + 1 else None
        ),
        "variation_effects": (
            dict(expanded.variation_effects)
            if current_tick >= base.occurred_tick + 1 else None
        ),
        "setting_context": dict(expanded.setting_context),
        "impact_profile": dict(expanded.impact_profile),
        "reporting_path": (
            dict(expanded.reporting_path)
            if current_tick >= base.occurred_tick + 1 else None
        ),
        "witness_context": (
            dict(expanded.witness_context)
            if current_tick >= base.occurred_tick + 2 else None
        ),
        "uncertainty_factors": (
            tuple(dict(row) for row in expanded.uncertainty_factors)
            if current_tick >= base.occurred_tick + 4 else ()
        ),
        "aftermath_profile": (
            dict(expanded.aftermath_profile)
            if current_tick >= base.occurred_tick + 2 else None
        ),
        "recurrence_profile": (
            dict(expanded.recurrence_profile)
            if current_tick >= base.occurred_tick + 8 else None
        ),
        "environmental_context": (
            dict(expanded.environmental_context)
            if current_tick >= base.occurred_tick + 1 else None
        ),
        "economic_context": (
            dict(expanded.economic_context)
            if current_tick >= base.occurred_tick + 4 else None
        ),
        "affected_party_context": (
            dict(expanded.affected_party_context)
            if current_tick >= base.occurred_tick + 2 else None
        ),
        "institutional_context": (
            dict(expanded.institutional_context)
            if current_tick >= base.occurred_tick + 4 else None
        ),
        "chronology_profile_code": expanded.chronology_profile["code"],
        "contextual_timeline": tuple(
            dict(item) for item in expanded.contextual_timeline
            if item["available_tick"] <= current_tick
        ),
    }


def expanded_hidden_context_for_authorised_reveal(
    expanded: ExpandedCrimeOccurrence, command: str, *, actor, policy
) -> dict[str, Any]:
    """Return hidden truth only after the central BP42 player-only bingo decision."""
    from runtime.bp42_game_access import GameAccessPolicy, GameActor, GameActorKind
    if not isinstance(expanded, ExpandedCrimeOccurrence):
        raise TypeError("a trusted expanded BP14 occurrence is required")
    if not isinstance(actor, GameActor) or not isinstance(policy, GameAccessPolicy):
        raise PermissionError("hidden occurrence context is concealed")
    decision = policy.decide(
        actor, action="reveal_hidden_truth", resource="hidden_truth",
        purpose="exact_bingo_reveal", reveal_trigger=command,
    )
    if actor.kind != GameActorKind.PLAYER or not decision.allowed:
        raise PermissionError("hidden occurrence context is concealed")
    return {
        "crime_truth": asdict(expanded.occurrence.hidden_truth),
        "relationship_context": dict(expanded.hidden_relationship_context),
    }
