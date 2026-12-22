"""Additive BP14 realism rules: family-aware settings, meaningful variations and coherence."""
from __future__ import annotations

from typing import Any, Iterable

# These rules narrow the existing ten-context category templates; they do not
# delete or renumber catalogue records. Each family retains at least four
# plausible settings, with a category-level fallback for unfamiliar labels.
_FAMILY_CONTEXT_HINTS = {
    "retail": ("RETAIL", "EVENT", "HOSPITALITY", "TRANSPORT"),
    "residential": ("RESIDENCE", "RESIDENTIAL", "HOUSEHOLD", "PRIVATE"),
    "vehicle": ("VEHICLE", "TRANSPORT", "ROAD", "FLEET"),
    "cargo": ("WAREHOUSE", "FREIGHT", "LOGISTICS", "TRANSPORT", "PORT"),
    "freight": ("WAREHOUSE", "FREIGHT", "LOGISTICS", "TRANSPORT", "PORT"),
    "maritime": ("VESSEL", "MARITIME", "PORT", "HARBOUR", "FISHER"),
    "livestock": ("AGRICULTURAL", "ANIMAL", "FARM", "VETERINARY", "MARKET"),
    "agricultural": ("AGRICULTURAL", "ANIMAL", "FARM", "VETERINARY"),
    "pickpocket": ("PUBLIC", "TRANSPORT", "EVENT", "HOSPITALITY"),
    "personal-property": ("RESIDENTIAL", "PUBLIC", "TRANSPORT", "EVENT"),
    "digital": ("DIGITAL", "ONLINE", "BANKING", "PLATFORM", "ACCOUNT", "SYSTEM"),
    "cyber": ("DIGITAL", "ONLINE", "BANKING", "PLATFORM", "SYSTEM", "NETWORK"),
    "online": ("ONLINE", "DIGITAL", "PLATFORM", "REMOTE"),
    "warehouse": ("WAREHOUSE", "STORAGE", "LOGISTICS", "FREIGHT"),
    "port": ("PORT", "MARITIME", "VESSEL", "TERMINAL", "LOGISTICS"),
    "commercial": ("COMMERCIAL", "BUSINESS", "OFFICE", "RETAIL", "WORKPLACE"),
    "industrial": ("INDUSTRIAL", "WAREHOUSE", "CONSTRUCTION", "WORKPLACE"),
    "public": ("PUBLIC", "CIVIC", "INSTITUTIONAL", "SERVICE", "EVENT"),
    "domestic": ("RESIDENTIAL", "PRIVATE", "HOUSEHOLD", "FAMILY"),
    "family": ("RESIDENTIAL", "PRIVATE", "HOUSEHOLD", "FAMILY"),
    "workplace": ("WORKPLACE", "OFFICE", "COMMERCIAL", "BUSINESS"),
    "financial": ("FINANCIAL", "BANKING", "INSURANCE", "TAX", "PROCUREMENT"),
    "investment": ("FINANCIAL", "BANKING", "CORPORATE", "ONLINE"),
    "insurance": ("INSURANCE", "FINANCIAL", "BUSINESS", "COMMERCIAL"),
    "procurement": ("PROCUREMENT", "PUBLIC", "CONTRACT", "BUSINESS", "CORPORATE"),
    "charity": ("CHARITY", "FUNDRAISING", "COMMUNITY", "PUBLIC"),
    "school": ("EDUCATION", "CAMPUS", "INSTITUTIONAL"),
    "health": ("HEALTH", "CARE", "HOSPITAL", "INSTITUTIONAL"),
    "hospital": ("HEALTH", "CARE", "HOSPITAL", "INSTITUTIONAL"),
    "transport": ("TRANSPORT", "VEHICLE", "ROAD", "TERMINAL", "HUB"),
    "border": ("BORDER", "IMMIGRATION", "TRANSPORT", "AIRPORT", "MARITIME"),
    "immigration": ("BORDER", "IMMIGRATION", "TRANSPORT", "AIRPORT", "MARITIME"),
    "environment": ("WATER", "WASTE", "HABITAT", "INDUSTRIAL", "LAND"),
    "pollution": ("WATER", "WASTE", "HABITAT", "INDUSTRIAL"),
    "animal": ("ANIMAL", "VETERINARY", "AGRICULTURAL", "WILDLIFE", "MARKET"),
    "wildlife": ("WILDLIFE", "HABITAT", "ANIMAL", "AGRICULTURAL"),
    "maritime": ("MARITIME", "VESSEL", "PORT", "HARBOUR", "FISHER"),
    "court": ("COURT", "JUSTICE", "CUSTODY", "POLICE", "WITNESS"),
    "witness": ("WITNESS", "COURT", "JUSTICE", "POLICE", "COMMUNITY"),
    "police": ("POLICE", "JUSTICE", "COURT", "PUBLIC"),
    "stalking": ("RESIDENTIAL", "WORKPLACE", "PUBLIC", "ONLINE", "COMMUNITY"),
    "harassment": ("RESIDENTIAL", "WORKPLACE", "PUBLIC", "ONLINE", "COMMUNITY"),
    "gang": ("COMMUNITY", "PUBLIC", "RESIDENTIAL", "COMMERCIAL", "HOSPITALITY"),
    "organised": ("COMMUNITY", "COMMERCIAL", "PORT", "FREIGHT", "FINANCIAL", "ONLINE"),
    "terror": ("PUBLIC", "CIVIC", "TRANSPORT", "INSTITUTIONAL", "COMMUNITY"),
    "arson": ("RESIDENTIAL", "RETAIL", "WAREHOUSE", "INDUSTRIAL", "VEHICLE", "PUBLIC"),
    "fire": ("RESIDENTIAL", "RETAIL", "WAREHOUSE", "INDUSTRIAL", "VEHICLE", "PUBLIC"),
    "sabotage": ("UTILITIES", "TRANSPORT", "INDUSTRIAL", "PUBLIC", "COMMUNICATIONS"),
    "assault": ("RESIDENTIAL", "PUBLIC", "HOSPITALITY", "WORKPLACE", "EVENT", "TRANSPORT"),
    "homicide": ("RESIDENCE", "RESIDENTIAL", "PUBLIC", "WORKPLACE", "TRANSPORT", "INSTITUTIONAL"),
    "robbery": ("PUBLIC", "RETAIL", "CASH", "TRANSPORT", "EVENT", "WORKPLACE", "LOGISTICS"),
    "burglary": ("RESIDENCE", "RESIDENTIAL", "COMMERCIAL", "RETAIL", "WAREHOUSE", "INSTITUTIONAL"),
}

def compatible_archetypes(rows: Iterable[dict[str, Any]], family_code: str) -> list[dict[str, Any]]:
    """Return plausible existing archetypes for a BP13 gameplay family."""
    family_rows = [row for row in rows if row.get("gameplay_family_code") == family_code]
    if not family_rows:
        raise ValueError(f"unknown BP13 gameplay family code: {family_code}")
    label = str(family_rows[0].get("gameplay_family_label", "")).lower()
    category = str(family_rows[0].get("offence_family_code", "")).lower()
    hints: list[str] = []
    for term, tokens in _FAMILY_CONTEXT_HINTS.items():
        if term in label and tokens not in hints:
            hints.extend(tokens)
    # Category hints provide a safe floor when the family label is broad.
    category_hints = {
        "theft": ("RESIDENTIAL", "RETAIL", "VEHICLE", "WAREHOUSE", "TRANSPORT", "DIGITAL", "PORT", "AGRICULTURAL"),
        "burglary": ("RESIDENCE", "RESIDENTIAL", "COMMERCIAL", "RETAIL", "WAREHOUSE", "INSTITUTIONAL", "CONSTRUCTION", "TRANSPORT", "REMOTE"),
        "fraud": ("BANKING", "RETAIL", "PROPERTY", "EMPLOYMENT", "CONTRACT", "INSURANCE", "ONLINE", "FUNDRAISING", "BUSINESS", "PERSONAL"),
        "assault": ("RESIDENTIAL", "PUBLIC", "HOSPITALITY", "WORKPLACE", "INSTITUTIONAL", "TRANSPORT", "EVENT", "COMMERCIAL", "SERVICE"),
        "sexual_violence": ("RESIDENTIAL", "PRIVATE", "PUBLIC", "WORKPLACE", "HOSPITALITY", "INSTITUTIONAL", "TRANSPORT", "EDUCATION"),
        "maritime_security": ("PORT", "VESSEL", "HARBOUR", "MARITIME", "SHIPPING", "FISHER", "LOGISTICS", "TRANSPORT", "OFFSHORE"),
        "environmental_offences": ("WATER", "INDUSTRIAL", "RESIDENTIAL", "COMMERCIAL", "CONSTRUCTION", "MARITIME", "HABITAT", "WASTE", "TRANSPORT", "PUBLIC"),
    }.get(category, ())
    tokens = tuple(dict.fromkeys(hints if hints else category_hints))
    if not tokens:
        return family_rows
    scored = []
    for row in family_rows:
        context = str(row.get("context_pattern_code", "")).upper()
        score = sum(1 for token in tokens if token in context)
        scored.append((score, row))
    positive = [row for score, row in scored if score > 0]
    # A family-specific match is safer than retaining contradictory generic settings.
    if positive:
        return positive
    return family_rows


_VARIATION_EFFECTS = {
    "SINGLE_REPORTED_EVENT": {"chronology": "SINGLE_EPISODE", "recurrence": "NO_LINK_KNOWN", "reporting": "IMMEDIATE_CALL", "description": "One discrete event is initially reported; no series link is presumed."},
    "REPEATED_OR_LINKED_CONTEXT": {"chronology": "REPEATED_EVENTS", "recurrence": "POSSIBLE_SERIES_PATTERN", "reporting": "RELATED_EVENT_DISCOVERY", "description": "A possible connection to earlier events is generated for comparison, not treated as proven."},
    "MULTI_PARTY_CONTEXT": {"chronology": "MULTI_PARTY_SEQUENCE", "affected": "MULTIPLE_INDIVIDUALS", "description": "More than one party may be affected; individual accounts and impacts remain distinct."},
    "TRUST_OR_ACCESS_CONTEXT": {"relationship": "BRIEF_PRIOR_CONTACT", "description": "A prior relationship or access arrangement may be relevant but remains unverified unless BP36 supplies it."},
    "DOCUMENTARY_OR_RECORD_CONTEXT": {"reporting": "INSTITUTIONAL_REFERRAL", "institutional": "REGULATED_SERVICE", "description": "A record or administrative process forms part of the context; its meaning requires corroboration."},
    "DIGITAL_OR_REMOTE_CONTEXT": {"chronology": "DIGITAL_TO_PHYSICAL", "environment": "MULTI_USER_ENVIRONMENT", "description": "Remote or digital activity may precede a later real-world consequence or discovery."},
    "FINANCIAL_OR_COMMERCIAL_CONTEXT": {"economic": "TRANSACTION_DISPUTE", "institutional": "LARGE_COMMERCIAL_OPERATOR", "description": "A commercial or financial relationship forms part of the background, not proof of motive."},
    "PUBLIC_OR_COMMUNITY_CONTEXT": {"affected": "COMMUNITY_GROUP", "environment": "BUSY_SHARED_ENVIRONMENT", "description": "The event intersects with shared public or community activity."},
    "INSTITUTIONAL_CONTEXT": {"institutional": "PUBLIC_AUTHORITY", "reporting": "INSTITUTIONAL_REFERRAL", "description": "An institutional process or service is relevant to the report."},
    "DELAYED_DISCOVERY": {"chronology": "DELAYED_DISCOVERY", "reporting": "DELAYED_REPORT", "description": "The event is discovered after a delay; occurrence time and discovery time remain separate."},
}

def apply_variation_effects(
    variation_code: str | None,
    *,
    catalogue: dict[str, Any],
    profiles: dict[str, dict[str, Any]],
) -> tuple[dict[str, dict[str, Any]], dict[str, Any]]:
    """Apply a variation as structured changes to contextual profiles."""
    updated = {key: dict(value) for key, value in profiles.items()}
    effect = dict(_VARIATION_EFFECTS.get(variation_code or "", {}))
    if not effect:
        return updated, {"code": variation_code, "applied": False}
    lookup_keys = {
        "chronology": "chronology_profiles", "recurrence": "recurrence_profiles",
        "reporting": "reporting_paths", "affected": "affected_party_contexts",
        "institutional": "institutional_contexts", "environment": "environmental_contexts",
        "economic": "economic_contexts", "relationship": "relationship_contexts",
    }
    for profile_key, code in effect.items():
        if profile_key not in lookup_keys:
            continue
        match = next((row for row in catalogue[lookup_keys[profile_key]] if row["code"] == code), None)
        if match is not None:
            if profile_key == "relationship" and updated[profile_key].get("authority") == "BP36_SOCIAL_CONTEXT":
                continue
            updated[profile_key] = {**dict(match), **{k: v for k, v in updated[profile_key].items() if k not in match}}
    return updated, {"code": variation_code, "applied": True, "description": effect["description"], "changed_profiles": sorted(k for k in effect if k in lookup_keys)}

def validate_contextual_coherence(
    *, family_code: str, impact: dict[str, Any], witness: dict[str, Any],
    has_witness_fact: bool, chronology: dict[str, Any], timeline: tuple[dict[str, Any], ...],
) -> None:
    """Reject contradictory contextual combinations without inferring guilt."""
    if impact.get("code") not in {
        "LIMITED_PROPERTY_LOSS", "SIGNIFICANT_PROPERTY_LOSS", "PERSONAL_DISTRESS",
        "PHYSICAL_HARM_REPORTED", "BUSINESS_INTERRUPTION", "PUBLIC_SERVICE_DISRUPTION",
        "DIGITAL_OR_DATA_IMPACT", "COMMUNITY_WIDE_CONCERN", "MULTIPLE_AFFECTED_PARTIES",
        "IMPACT_NOT_YET_ESTABLISHED",
    }:
        raise ValueError(f"invalid impact profile for {family_code}")
    if has_witness_fact and witness.get("code") == "NO_KNOWN_WITNESS":
        raise ValueError("witness context contradicts generated witness evidence")
    if not has_witness_fact and witness.get("code") != "NO_KNOWN_WITNESS":
        raise ValueError("witness context claims an observation without a generated witness fact")
    stages = chronology.get("stages", [])
    if not stages or len(timeline) != len(stages):
        raise ValueError("contextual timeline does not match its chronology profile")
    ticks = [item["available_tick"] for item in timeline]
    if ticks != sorted(ticks) or any(item["stage"] != stages[i] for i, item in enumerate(timeline)):
        raise ValueError("contextual timeline stages or availability order are inconsistent")
