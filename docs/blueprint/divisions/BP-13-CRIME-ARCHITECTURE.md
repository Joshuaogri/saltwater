# BP-13 — Crime Classification

**Project:** Saltwater, fictional one-city police simulation  
**Gameplay model:** One human player. Every other person and officer is an NPC controlled by the NPC Director.  
**Status:** IMPLEMENTED — agreed simple classification scope verified; original BP13 100-scenario acceptance reconciliation remains open  
**Production database:** Unchanged; Neon is not used.

## Purpose

BP13 gives Saltwater one consistent crime and non-crime catalogue. It lets an incident receive a clear initial classification and records later changes.

A classification is a game label, not proof that a crime happened and never proof that a person is guilty.

## Simple gameplay rules

1. Use one versioned catalogue of crime and non-crime categories.
2. A classification is based only on information available in the incident or source record. Never use BP14 hidden occurrence truth.
3. Routine NPC classification is handled by the NPC Director.
4. You are the only player. You may review or change a classification through player-authorised game actions.
5. A classification may be provisional, confirmed or withdrawn.
6. If information is insufficient, leave it unclassified. If no offence is indicated, use a non-crime category.
7. A changed classification creates a new decision linked to the previous one. Never erase the earlier decision.

## Catalogue

The selectable Saltwater catalogue contains 29 crime categories, including the original categories plus sexual violence and offences, drug offences, weapons offences, public-order offences, stalking and harassment, environmental offences, animal cruelty and wildlife offences, and justice/process obstruction, financial and market offences, maritime security offences, organised crime, terrorism-related offences, and border/immigration offences.

It also contains 8 non-crime categories: welfare check, missing person, accident, public safety hazard, service disruption, false alarm, civil dispute and assistance request. Saltwater does not use an external legal or statistical classification as its gameplay authority. Its own 29 crime categories and 8 non-crime categories are the operational foundation. External classifications are retained only as archived background research and do not determine Saltwater codes, labels, incident generation or outcomes.

The existing 1,600 scenario archetypes remain in BP14's generation catalogue. They are scenario templates, not 1,600 separate legal definitions. BP13 supplies the simple classification labels used by those scenarios.

## Unified gameplay expansion (v1)

The native Saltwater gameplay classification is committed in `data/crime/reference_catalogues/saltwater_game_crime_hierarchy_v1.json`, exposed through `runtime/bp13_game_crime_hierarchy.py`. It expands all 29 operational crime categories into **196 selectable incident families** with stable family codes. This is the active Saltwater gameplay standard for NPC Director incident generation and player classification choices. The original 16 category IDs remain unchanged; thirteen additional category IDs extend coverage. The focused acceptance test is `tests/pkg001/test_bp13_game_crime_hierarchy.py` and is included in the fast-feedback workflow.

**No further external catalogue import or crosswalk expansion is planned.** Saltwater's 196 gameplay families are the operative classification. New categories or families should be added only when they improve Saltwater gameplay, and should use native Saltwater naming and stable codes.


## External research (archived)

External classification research is retained only for provenance in `data/crime/reference_catalogues/supplementary_classification_sources_v1.json`. It is explicitly archived and has no operational role in Saltwater gameplay. Do not continue importing ICCS groups/classes or country adaptations. Saltwater's own catalogue is the authority.

## Ownership

- **BP12:** owns incident records and incident lifecycle.
- **BP13:** owns crime/non-crime labels and classification decisions.
- **BP14:** owns occurrence generation and hidden causal truth.
- **BP15 onward:** own cases, investigations and later legal processes.

BP13 links to incidents and occurrences; it does not duplicate them or decide guilt.

## Implementation

- `data/crime/classification_catalogue_v1.json`: the small versioned selectable catalogue.
- `data/crime/reference_catalogues/unodc_iccs_v1_0.json`: archived external reference material; not used by gameplay.
- `runtime/bp13_reference_catalogues.py`: read-only ICCS reference catalogue loader.
- `data/crime/reference_catalogues/saltwater_iccs_crosswalk_v1.json`: archived comparison aid; not used by gameplay.
- `data/crime/reference_catalogues/saltwater_game_crime_hierarchy_v1.json`: 196 playable gameplay families across the 29 Saltwater crime categories.
- `runtime/bp13_game_crime_hierarchy.py`: read-only game taxonomy loader and integrity checks.
- `tests/pkg001/test_bp13_game_crime_hierarchy.py`: family coverage and uniqueness acceptance tests.
- `data/crime/reference_catalogues/supplementary_classification_sources_v1.json`: archived source register; no operational role.
- `tests/pkg001/test_bp13_supplementary_sources.py`: source-register integrity and honest extraction-status tests.
- `runtime/bp13_iccs_crosswalk.py`: read-only crosswalk loader and integrity checks.
- `tests/pkg001/test_bp13_iccs_crosswalk.py`: crosswalk coverage, target validity and ambiguity checks.
- `runtime/bp13_crime_classification.py`: explicit-code classification rules.
- `tests/pkg001/test_bp13_crime_classification.py`: focused acceptance tests.

The classifier does not guess from narrative, infer guilt, assign suspect roles or read hidden truth. It accepts an explicit category code and an authorised game actor (`player` or `npc-director:<id>`). The caller appends each returned immutable decision to the owning record history.

## Acceptance

BP13's focused tests verify selectable catalogue integrity, NPC Director classification, player review, non-crime and unclassified outcomes, reclassification links, invalid categories, actors and statuses, The native gameplay hierarchy tests verify all 29 operational categories, 196 stable unique family codes and valid category lookup. Archived external reference data is not a completion gate.

**Latest verification (2026-12-09):** Saltwater fast-feedback run [48209329888](https://github.com/Joshuaogri/saltwater/actions/runs/48209329888) passed all 30/30 jobs on commit `c13ddcde27830b2c313112a27518229918c5cf83`, including compilation, `fast-crime-classification` and `fast-crime-and-hidden-truth`. The BP11 disposable PostgreSQL acceptance run [48209330120](https://github.com/Joshuaogri/saltwater/actions/runs/48209330120) also passed. This verifies the implemented simple classification scope, including the 29-category catalogue, 8 non-crime categories, 196 gameplay families and corrected archived crosswalk. It does **not** complete the original BP13 100-scenario acceptance catalogue; full criterion-to-test reconciliation remains outstanding. BP13 therefore remains PARTIAL in the canonical BP01–BP44 register until that original acceptance is evidenced.

Source references: UNODC, *International Classification of Crime for Statistical Purposes*, Version 1.0 (2015), Part Two, pp. 23–31; UNSD Classification Registry confirms 11 Level 1 sections, 63 Level 2 divisions, 162 Level 3 groups and 229 Level 4 classes. The ICCS is a behavioural statistical classification, not a national legal code. Keep BP13 small. No separate legal-code engine, human-player accounts, duplicate occurrence store or production database migration is required for this game scope.

All changes stay on GitHub `main`. Database tests, if needed later, must use disposable PostgreSQL only. **Do not upload, migrate or write anything to Neon.**

## Added crime coverage

The active catalogue now has 29 crime categories and 196 selectable gameplay families. New categories explicitly cover sexual violence and offences (including rape, attempted rape, sexual assault, child sexual assault, sexual coercion, non-consensual intimate-image abuse, indecent exposure and sexual harassment), drug offences, weapons offences, public-order offences, stalking and harassment, environmental offences, animal cruelty and wildlife offences, justice/process obstruction, financial and market offences, maritime security offences, organised criminal activity, terrorism-related offences, and border/immigration offences. These are gameplay classification labels; a report or classification is not a finding of guilt. The sexual-violence families use neutral, non-graphic labels and remain subject to the same evidence and hidden-truth separation rules.


### Further crime coverage added

The active Saltwater catalogue now contains 29 crime categories and 196 gameplay families. The latest additions explicitly cover money laundering, tax evasion, insider trading, market manipulation, currency counterfeiting, counterfeit-goods distribution, sanctions evasion, maritime piracy, vessel hijacking, illegal fishing, organised criminal enterprises, racketeering, gang-related criminal activity, illegal gambling operations, terrorism-related violence and financing, and border/immigration offences. These are fictional gameplay labels; cross-cutting context and suspected conduct do not by themselves establish guilt. Existing categories and codes remain stable.
