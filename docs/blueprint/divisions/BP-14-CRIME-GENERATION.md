# BP14 — Crime Generation

**Project:** Saltwater, fictional police simulation  
**Gameplay:** One human player; all other people are NPCs controlled by the existing NPC Director  
**Implementation:** Existing generator reused through the BP14 entry point  
**Status:** COMPLETE — agreed BP14 generation and hidden-truth boundary verified  
**Neon:** No writes, migrations or uploads

## Purpose

BP14 generates fictional crime occurrences with a fixed hidden solution and a fair set of clues. It creates the occurrence; it does not create a police incident, open a case, decide guilt or conduct an investigation.

## Simple operating model

1. The NPC Director requests a generated occurrence using canonical people and location references.
2. The existing 1,600-entry scenario catalogue supplies the scenario archetype.
3. The generator deterministically creates the occurrence, hidden chronology, participants and clue records.
4. The BP14 entry point checks that the scenario's offence family and offence concept match BP13's active crime catalogue.
5. Player-facing views include only clues discovered by the current simulation tick. Hidden truth remains private.
6. If the occurrence becomes known to police, BP12 owns the incident record. BP13 owns its classification. BP14 does not duplicate either record.

## What is reused

- `data/crime/scenario_catalogue_v1.csv` and `scenario_catalogue_families_v1.json`: the existing 1,600 scenario archetypes.
- `runtime/crime_scenario_catalogue.py`: the canonical catalogue builder/loader.
- `runtime/crime_occurrence.py`: deterministic occurrence, chronology, clues, NPC knowledge and hidden truth.
- `runtime/crime_occurrence_persistence.py` and the existing trusted persistence adapter: retained for its existing persistence contract; not invoked by this change.
- `runtime/simulation_director.py`: the existing shared NPC work coordinator. BP14 does not create another director, scheduler or clock.

The new `runtime/bp14_crime_generation.py` is a small BP14 entry point. It reuses the generator and validates every generated offence against BP13. It does not duplicate the catalogue or occurrence engine.

## Player fairness and concealment

- The solution is fixed at generation time, before investigation.
- Clues appear only when their discovery tick is reached.
- NPC knowledge remains source-bounded.
- Templates require multiple independent evidence paths and an exculpatory lead.
- No person is selected as an offender merely because of demographic traits, occupation or location.
- The hidden solution is not included in the player view. The existing exact `bingo` reveal rule remains unchanged.

## Ownership boundaries

| Blueprint | Owns |
|---|---|
| BP12 | Police incident and operational lifecycle |
| BP13 | Crime and non-crime classification vocabulary |
| BP14 | Generated occurrence, hidden causal truth and clue discovery |
| BP15 | Investigative case lifecycle |

## Acceptance

The BP14 tests check all 1,600 archetypes against BP13, deterministic generation, canonical location references, tick-based clue disclosure, absence of hidden truth from player views, and invalid input rejection. Existing occurrence, catalogue and hidden-truth firewall tests remain in the regression suite.

**Verification:** The `crime-and-hidden-truth` fast-feedback group passed in run [48196477975](https://github.com/Joshuaogri/saltwater/actions/runs/48196477975), including the all-archetype BP13 mapping test, deterministic generation, canonical references, future-clue withholding and hidden-truth firewall. Full PKG-001 disposable PostgreSQL validation [48196478016](https://github.com/Joshuaogri/saltwater/actions/runs/48196478016) also passed on commit `2de88fc708e8fd90e529f3003d5b5d20906a19f7`. No production Neon operation was performed.

**Scope deliberately kept small:** no second scenario catalogue, no second NPC Director, no separate clock, no duplicate BP12 incident store, and no Neon database work.
