# BP14 — Crime Generation and Hidden Occurrence Simulation

**Project:** Saltwater, fictional police simulation  
**Gameplay:** One human player; all other people are NPCs controlled by the existing NPC Director  
**Status:** COMPLETE — original baseline and Comprehensive Expansion verified on GitHub Actions  
**Neon:** No production writes, migrations or uploads  
**Vercel:** Not used

## Purpose and ownership

BP14 generates fictional occurrences with a fixed hidden causal truth, contextual history and a fair, time-gated information trail. It does not create the police incident (BP12), classify the offence (BP13), register the investigative case (BP15), conduct investigation (BP16), or create a second NPC Director or simulation clock.

The original 1,600-entry catalogue remains intact. A second detailed catalogue adds 1,960 family-and-context archetypes, covering all 29 BP13 crime categories and all 196 BP13 gameplay families. Together there are 3,560 static archetype records. Each of the 196 gameplay families has ten contextual archetypes and ten safe, non-operational narrative variation profiles, giving up to 19,600 family/context/variation combinations without pretending that every combination is a separately hand-authored case.

## Existing baseline retained

- 1,600 scenario archetypes from `data/crime/scenario_catalogue_v1.csv` and `scenario_catalogue_families_v1.json`.
- Deterministic occurrence generation, fixed hidden truth, canonical person/location references, evidence channels, alternative explanation and source-bounded NPC knowledge.
- BP13 offence family/concept validation through `runtime/bp14_crime_generation.py`.
- Exact `bingo` hidden-truth reveal boundary.
- Existing NPC Director, simulation tick, occurrence persistence contract and downstream blueprint ownership.

## Detailed crime-family coverage

The new `data/crime/bp14_detailed_scenario_archetypes_v1.json` is generated from the authoritative BP13 Saltwater game hierarchy:

- **29/29 crime categories** represented.
- **196/196 gameplay families** represented.
- **1,960 detailed archetypes**, ten context settings per gameplay family.
- **10 non-operational narrative variation profiles** for additional variation.
- Each archetype carries the BP13 offence concept, gameplay-family code and label, setting context, motive options, supported evidence channels, three independent evidence paths, an exculpatory lead requirement, source-bounded NPC knowledge and a fixed pre-investigation solution.

This adds detailed coverage for sexual violence (including rape, attempted rape and sexual assault), drug offences, weapons offences, public order, stalking and harassment, environmental offences, animal cruelty, justice obstruction, financial crime, maritime security, organised crime, terrorism and border/immigration offences. The terrorism, weapons and drug entries remain high-level fictional occurrence categories and contexts; they do not encode operational attack or weapon instructions.

The expanded generator uses the detailed catalogue by default. A caller may also request a specific BP13 gameplay-family code or exact detailed archetype ID. Existing `SWCR-` baseline IDs continue to work unchanged; the new detailed IDs use the `SWCRX-` prefix.

## Comprehensive expansion

The versioned `data/crime/bp14_expansion_catalogue_v1.json` provides additional reusable profiles across 13 dimensions:

| Dimension | Available profiles | Purpose |
|---|---:|---|
| City/institutional setting | 19 | Residential, retail, workplace, port/logistics, public services, hospitality, education, health, financial, transport, community, digital, environmental, animal-care, justice, maritime, regulatory, event and border settings |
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

The generator selects profiles deterministically from the supplied seed. Detailed setting profiles are resolved from the family archetype context; impact profiles are constrained across all 29 offence categories; witness profiles respect whether the generated occurrence contains a witness-observation channel. Environmental, economic, affected-party and institutional context is released at controlled simulation ticks. This avoids arbitrary combinations that contradict the source scenario.

## Runtime integration

- `runtime/bp14_occurrence_expansion.py` wraps the existing BP14 occurrence and adds contextual layers and detailed BP13 gameplay-family selection.
- `runtime/crime_occurrence.py` accepts the detailed BP14 archetype shape while retaining the original 1,600-template path.
- `data/crime/bp14_detailed_scenario_archetypes_v1.json` provides the 1,960 detailed family/context archetypes.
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

It covers the 29-category/196-family/1,960-archetype catalogue, ten contexts per family, deterministic output, variation across seeds, explicit rape-family generation, generation from all 29 categories, canonical location preservation, setting resolution for every detailed context, category-compatible impact profiles, witness-channel compatibility, tick-gated context, hidden-truth exclusion, exact `bingo` reveal and BP36 verified-record reuse/party matching.

The fast-feedback `crime-and-hidden-truth` group now includes the new expansion suite. Compileall remains part of the workflow. Existing BP14 baseline, occurrence and hidden-truth firewall tests remain in place.

**Verification:** GitHub Actions fast-feedback run [48214422590](https://github.com/Joshuaogri/saltwater/actions/runs/48214422590) passed on commit `05ceda3d239e731664effcaeb3ccb75cbe8828b1`. All 40 workflow jobs succeeded, including compile and `fast-crime-and-hidden-truth`. The expanded BP14 suite ran **48 tests in 2.801 seconds — all passed**. The earlier baseline evidence remains run [48196477975](https://github.com/Joshuaogri/saltwater/actions/runs/48196477975) and disposable PostgreSQL run [48196478016](https://github.com/Joshuaogri/saltwater/actions/runs/48196478016). No production Neon write, migration or upload was performed.

## Explicit exclusions and reuse

The detailed catalogue is an additive BP14 layer: the original 1,600-entry catalogue remains unchanged, and the new 1,960-entry catalogue is derived from BP13’s existing 29-category/196-family hierarchy. No second crime taxonomy, NPC Director, simulation clock, incident store, case store or relationship authority is created. BP36 remains the authority for verified social relationships; BP12 owns incidents; BP13 owns classification; BP15 owns case lifecycle; BP16 owns player-directed investigation. No production Neon operation is part of this expansion.

## Final completion record — 2026-12-09

**Blueprint status: COMPLETE.** The original BP14 generator, catalogue, hidden-truth controls and prior acceptance remain in place. The final additive realism work is committed and verified:

- Family-aware context filtering prevents implausible family/setting combinations by selecting compatible existing archetypes without rebuilding or replacing the catalogue.
- Variation profiles now have concrete generated effects rather than labels alone. Depending on the selected profile, they alter occurrence chronology, reporting/discovery, affected-party counts, relationship-context handling, institutional referrals and related-event discovery.
- Contextual coherence validation rejects inconsistent generated states, including invalid impact profiles, witness context that disagrees with witness evidence, chronology stages inconsistent with the timeline, and out-of-order availability ticks.
- BP36 relationship authority remains protected: generated context cannot overwrite a verified BP36 relationship record.
- Tick-gated disclosure and the exact `bingo` hidden-truth boundary remain intact.

**Final verification:** commit [6015604f6f94ae6a623f23d62955471027cc5c0e](https://github.com/Joshuaogri/saltwater/commit/6015604f6f94ae6a623f23d62955471027cc5c0e); GitHub Actions fast-feedback run [48277728060](https://github.com/Joshuaogri/saltwater/actions/runs/48277728060) passed **30/30 jobs**. The crime-and-hidden-truth group passed **57 tests**, including **9 new BP14 realism tests**; Python compilation passed.

**Scope qualification:** this is a verified implementation and regression-acceptance completion, not a claim that every possible combination across all catalogue archetypes and variation profiles has been exhaustively executed. No production Neon write, migration or upload was performed. Vercel was not used.
