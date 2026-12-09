# BP14 — Crime Generation and Hidden Occurrence Simulation

**Project:** Saltwater, fictional police simulation  
**Gameplay:** One human player; all other people are NPCs controlled by the existing NPC Director  
**Status:** Original BP14 baseline COMPLETE; Comprehensive Expansion implemented on `main`; expanded acceptance verification pending  
**Neon:** No production writes, migrations or uploads  
**Vercel:** Not used

## Purpose and ownership

BP14 generates fictional occurrences with a fixed hidden causal truth, contextual history and a fair, time-gated information trail. It does not create the police incident (BP12), classify the offence (BP13), register the investigative case (BP15), conduct investigation (BP16), or create a second NPC Director or simulation clock.

The original 1,600-entry catalogue remains the offence/method/context foundation. The expansion adds orthogonal context profiles rather than duplicating those templates or changing BP13 legal/gameplay classification.

## Existing baseline retained

- 1,600 scenario archetypes from `data/crime/scenario_catalogue_v1.csv` and `scenario_catalogue_families_v1.json`.
- Deterministic occurrence generation, fixed hidden truth, canonical person/location references, evidence channels, alternative explanation and source-bounded NPC knowledge.
- BP13 offence family/concept validation through `runtime/bp14_crime_generation.py`.
- Exact `bingo` hidden-truth reveal boundary.
- Existing NPC Director, simulation tick, occurrence persistence contract and downstream blueprint ownership.

## Comprehensive expansion

The versioned `data/crime/bp14_expansion_catalogue_v1.json` provides additional reusable profiles across 13 dimensions:

| Dimension | Available profiles | Purpose |
|---|---:|---|
| City/institutional setting | 12 | Residential, retail, workplace, port/logistics, public services, hospitality, education, health, financial, transport, community and digital settings |
| Relationship context | 10 | Family, household, personal, workplace, commercial, neighbourhood, former, online-only, brief contact or no established connection |
| Impact | 10 | Property, personal, physical, business, public-service, digital/data and community impact |
| Reporting/discovery | 8 | Immediate, delayed, third-party, institutional, business, routine-check and related-event discovery |
| Witness context | 8 | Clear opportunity, brief/distant observation, busy/stressful setting, second-hand account, conflicting accounts or no known witness |
| Uncertainty | 10 | Time, identity, permission, record completeness, recall, causation, impact, competing explanations and unverified context |
| Aftermath | 8 | Continuing routine, service disruption, property review, care/support, business review, community concern, institutional review and uncertain long-term effects |
| Recurrence | 7 | No known link, possible similarity/repeat/pattern, missing history or insufficient assessment; no unverified series is treated as fact |
| Chronology profile | 8 | Single episode, prolonged dispute, repeated-event shape, delayed discovery, institutional process, digital-to-physical, multi-party sequence and uncertain sequence |
| Discovery stages | 6 | Time-gated contextual milestones |
| Environmental context | 10 | Activity, visibility, noise and setting conditions |
| Economic context | 10 | Personal, business, contractual, transaction and public-contract background without treating it as proof of motive |
| Affected-party context | 10 | Individual, household, employee, customer, operator, public-service, community and data-subject impact |
| Institutional context | 8 | Household, small business, commercial operator, public authority, regulated service, port/logistics and community settings |

The generator selects profiles deterministically from the supplied seed. Setting profiles are resolved from the original scenario context; impact profiles are constrained by the offence family; witness profiles respect whether the generated occurrence contains a witness-observation channel. Environmental, economic, affected-party and institutional context is released at controlled simulation ticks. This avoids arbitrary combinations that contradict the source scenario.

## Runtime integration

- `runtime/bp14_occurrence_expansion.py` wraps the existing BP14 occurrence and adds contextual layers.
- `generate_expanded_occurrence` is exposed through the canonical BP14 entry point in `runtime/bp14_crime_generation.py`.
- `expanded_player_occurrence_view` provides a time-gated player projection.
- `expanded_hidden_context_for_authorised_reveal` applies the exact `bingo` token to expanded hidden relationship context as well as the underlying crime truth.
- The expansion is deterministic, database-free and uses the caller's canonical NPC and location references.
- The generated relationship context is explicitly marked UNVERIFIED and is not misrepresented as a BP36 verified social-relationship record. The generator can accept an existing BP36 relationship record when its party references match the generated perpetrator and victim; it reuses the record and source reference without creating a new BP36 relationship. A mismatched record is rejected.
- Possible recurrence is only a candidate/context flag. No actual linked case, repeat victim or criminal series is asserted without source records.
- Reporting, witness context, uncertainty, aftermath and recurrence are released at their configured simulation ticks. No background progression occurs outside the simulation.

## Player fairness, uncertainty and safety of inference

- Hidden perpetrator and victim identities, motive and relationship are never included in player projections.
- The solution is fixed before investigation and remains hidden until exact `bingo`.
- A witness context is not a credibility verdict. A discrepancy is not proof of deception.
- A possible pattern is not a confirmed series; a relationship profile is not proof of guilt or consent.
- A suspect, opportunity, motive, association or record irregularity does not establish guilt.
- Alternative explanations and uncertainty remain visible as investigative context when their discovery tick is reached.
- No person is selected as an offender because of demographic traits, occupation or location.

## Acceptance and regression

New acceptance suite: `tests/pkg001/test_bp14_occurrence_expansion.py`.

It covers catalogue dimensions and stable codes, deterministic output, variation across seeds, canonical location preservation, setting resolution for every context in the existing 1,600-entry catalogue, offence-family-compatible impact profiles, witness-channel compatibility, tick-gated context, hidden-truth exclusion, exact `bingo` reveal and BP36 verified-record reuse/party matching.

The fast-feedback `crime-and-hidden-truth` group now includes the new expansion suite. Compileall remains part of the workflow. Existing BP14 baseline, occurrence and hidden-truth firewall tests remain in place.

**Verification status:** the new code, data, tests and workflow inclusion are committed. The latest GitHub Actions run must pass before the comprehensive expansion is marked CI-verified. The earlier baseline evidence remains run [48196477975](https://github.com/Joshuaogri/saltwater/actions/runs/48196477975) and disposable PostgreSQL run [48196478016](https://github.com/Joshuaogri/saltwater/actions/runs/48196478016); those runs predate this expansion and do not verify it.

## Explicit exclusions and reuse

No second scenario catalogue, crime taxonomy, NPC Director, simulation clock, incident store, case store or relationship authority is created. BP36 remains the authority for verified social relationships; BP12 owns incidents; BP13 owns classification; BP15 owns case lifecycle; BP16 owns player-directed investigation. No production Neon operation is part of this expansion.
