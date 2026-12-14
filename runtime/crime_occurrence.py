"""Deterministic BP09 crime-occurrence generation with concealed truth.

The generator consumes canonical world identities supplied by trusted adapters.
It creates a complete hidden solution before returning a deliberately limited
player-facing occurrence projection. It performs no database or network I/O.
"""
from __future__ import annotations

from dataclasses import asdict, dataclass
import random
from typing import Iterable, Mapping

from runtime.crime_scenario_catalogue import load_catalogue


@dataclass(frozen=True, slots=True)
class WorldPerson:
    person_id: str
    display_name: str


@dataclass(frozen=True, slots=True)
class WorldLocation:
    location_ref: str
    display_name: str


@dataclass(frozen=True, slots=True)
class CrimeFact:
    fact_id: str
    channel: str
    description: str
    source_ref: str
    occurred_tick: int
    discovered_tick: int
    known_to_person_ids: tuple[str, ...]
    is_exculpatory: bool = False


@dataclass(frozen=True, slots=True)
class HiddenCrimeTruth:
    perpetrator_person_id: str
    victim_person_id: str
    motive: str
    method_pattern_code: str
    chronology: tuple[tuple[str, int], ...]
    solution_fixed_tick: int


@dataclass(frozen=True, slots=True)
class CrimeOccurrence:
    occurrence_id: str
    scenario_type_id: str
    offence_concept_code: str
    offence_family_code: str
    scenario_title: str
    location_ref: str
    occurred_tick: int
    affected_person_ids: tuple[str, ...]
    facts: tuple[CrimeFact, ...]
    hidden_truth: HiddenCrimeTruth

    def player_brief(self, as_of_tick: int | None = None) -> dict[str, object]:
        """Return only facts discovered by the requested tick; never serialise truth."""
        if as_of_tick is None:
            as_of_tick = self.occurred_tick
        if as_of_tick < self.occurred_tick:
            raise ValueError("public projection cannot precede the occurrence")
        return {
            "occurrence_id": self.occurrence_id,
            "scenario_type_id": self.scenario_type_id,
            "offence_concept_code": self.offence_concept_code,
            "scenario_title": self.scenario_title,
            "location_ref": self.location_ref,
            "occurred_tick": self.occurred_tick,
            "affected_person_ids": self.affected_person_ids,
            "known_facts": tuple(
                {
                    "fact_id": fact.fact_id,
                    "channel": fact.channel,
                    "description": fact.description,
                    "source_ref": fact.source_ref,
                    "discovered_tick": fact.discovered_tick,
                }
                for fact in self.facts
                if fact.discovered_tick <= as_of_tick
            ),
        }


_CHANNEL_DESCRIPTIONS = {
    "physical_trace": "A physical trace was recovered and preserved at the scene.",
    "witness_observation": "A witness reported a limited observation from the relevant period.",
    "access_record": "An access record shows an entry or credential event requiring interpretation.",
    "movement_record": "A movement record places an unidentified person or object within a relevant time window.",
    "timeline": "An independently recorded event narrows the occurrence timeline.",
    "financial_record": "A financial record records a transaction requiring attribution.",
    "document_record": "A document contains an irregularity requiring examination.",
    "digital_record": "A digital artefact records an event whose user attribution is unresolved.",
    "communications_record": "A communication record establishes contact, not guilt.",
    "organisational_record": "An organisational record establishes an opportunity or process exception.",
}


def generate_crime_occurrence(
    *,
    occurrence_id: str,
    seed: int,
    occurred_tick: int,
    location: WorldLocation,
    people: Iterable[WorldPerson],
    scenario_type_id: str | None = None,
    detailed_archetype: Mapping[str, object] | None = None,
) -> CrimeOccurrence:
    """Generate a solvable occurrence using only caller-supplied canonical IDs.

    The random seed makes a fixture/replay reproducible. Production callers
    should allocate occurrence IDs and seeds through trusted server services.
    """
    if not occurrence_id.strip():
        raise ValueError("occurrence_id is required")
    if occurred_tick < 0:
        raise ValueError("occurred_tick must be non-negative")
    if not location.location_ref.strip():
        raise ValueError("a canonical location reference is required")

    roster = tuple(people)
    if len(roster) < 3:
        raise ValueError("at least three distinct canonical people are required")
    ids = [p.person_id for p in roster]
    if any(not value.strip() for value in ids) or len(set(ids)) != len(ids):
        raise ValueError("canonical person IDs must be non-empty and unique")
    if any(not p.display_name.strip() for p in roster):
        raise ValueError("canonical person display names are required")

    catalogue = load_catalogue()
    rng = random.Random(seed)
    if detailed_archetype is not None:
        if scenario_type_id is not None:
            raise ValueError("choose either a standard scenario ID or a detailed BP14 archetype")
        required = (
            "scenario_type_id", "offence_concept_code", "offence_family_code",
            "scenario_title", "motive_options", "evidence_channels",
        )
        if any(not isinstance(detailed_archetype.get(key), (str, list, tuple)) for key in required):
            raise ValueError("detailed BP14 archetype is missing required fields")
        template = dict(detailed_archetype)
    elif scenario_type_id is None:
        template = catalogue[rng.randrange(len(catalogue))]
    else:
        matches = [row for row in catalogue if row["scenario_type_id"] == scenario_type_id]
        if not matches:
            raise ValueError("unknown scenario_type_id")
        template = matches[0]

    shuffled = list(roster)
    rng.shuffle(shuffled)
    perpetrator, victim, witness = shuffled[:3]
    motive_source = template["motive_options"]
    motives = motive_source.split(";") if isinstance(motive_source, str) else list(motive_source)
    motive = rng.choice([value for value in motives if value != "undetermined"])
    channel_source = template["evidence_channels"]
    channels = channel_source.split(";") if isinstance(channel_source, str) else list(channel_source)
    if len(set(channels)) < 3:
        raise ValueError("scenario template lacks three independent evidence channels")
    witness_channel = "witness_observation" if "witness_observation" in channels else None
    remaining_channels = [channel for channel in channels if channel != witness_channel]
    selected_channels = (
        [witness_channel, *rng.sample(remaining_channels, 2)]
        if witness_channel
        else rng.sample(channels, 3)
    )

    facts: list[CrimeFact] = []
    for index, channel in enumerate(selected_channels, start=1):
        known_to = (witness.person_id,) if channel == "witness_observation" else ()
        facts.append(CrimeFact(
            fact_id=f"{occurrence_id}-F{index:02d}",
            channel=channel,
            description=_CHANNEL_DESCRIPTIONS.get(
                channel, f"A {channel.replace('_', ' ')} source requires examination."
            ),
            source_ref=f"{occurrence_id}:source:{channel}:{index}",
            occurred_tick=occurred_tick + index,
            discovered_tick=occurred_tick + index + 1,
            known_to_person_ids=known_to,
        ))

    # The alternative lead is deliberately real but does not falsely accuse
    # the innocent person: it creates a testable competing explanation.
    facts.append(CrimeFact(
        fact_id=f"{occurrence_id}-F04",
        channel="alternative_hypothesis",
        description="A separate access or timing circumstance may explain part of the evidence without identifying the perpetrator.",
        source_ref=f"{occurrence_id}:source:alternative:1",
        occurred_tick=occurred_tick + 2,
        discovered_tick=occurred_tick + 5,
        known_to_person_ids=(),
        is_exculpatory=True,
    ))

    chronology = (
        ("preparation", occurred_tick - 2 if occurred_tick >= 2 else 0),
        ("offence", occurred_tick),
        ("departure", occurred_tick + 1),
        ("first_independent_record", occurred_tick + 2),
    )
    truth = HiddenCrimeTruth(
        perpetrator_person_id=perpetrator.person_id,
        victim_person_id=victim.person_id,
        motive=motive,
        method_pattern_code=str(template.get("method_pattern_code", "DETAILED_FAMILY_CONTEXT")),
        chronology=chronology,
        solution_fixed_tick=occurred_tick,
    )
    return CrimeOccurrence(
        occurrence_id=occurrence_id,
        scenario_type_id=template["scenario_type_id"],
        offence_concept_code=template["offence_concept_code"],
        offence_family_code=template["offence_family_code"],
        scenario_title=template["scenario_title"],
        location_ref=location.location_ref,
        occurred_tick=occurred_tick,
        affected_person_ids=(victim.person_id,),
        facts=tuple(facts),
        hidden_truth=truth,
    )


def fact_knowledge_for_person(
    occurrence: CrimeOccurrence, person_id: str
) -> tuple[CrimeFact, ...]:
    """Return only facts the person is explicitly entitled to know."""
    return tuple(fact for fact in occurrence.facts if person_id in fact.known_to_person_ids)


def reveal_hidden_truth(
    occurrence: CrimeOccurrence, command: str, *, actor, policy
) -> Mapping[str, object]:
    """Reveal only after the central BP42 player-only exact bingo decision."""
    from runtime.bp42_game_access import GameAccessPolicy, GameActor, GameActorKind
    if not isinstance(occurrence, CrimeOccurrence):
        raise TypeError("a trusted generated occurrence is required")
    if not isinstance(actor, GameActor) or not isinstance(policy, GameAccessPolicy):
        raise PermissionError("hidden truth is concealed")
    decision = policy.decide(
        actor, action="reveal_hidden_truth", resource="hidden_truth",
        purpose="exact_bingo_reveal", reveal_trigger=command,
    )
    if actor.kind != GameActorKind.PLAYER or not decision.allowed:
        raise PermissionError("hidden truth is concealed")
    return asdict(occurrence.hidden_truth)
