# BP-13 — Crime Classification

**Project:** Saltwater, fictional one-city police simulation  
**Gameplay model:** One human player. Every other person and officer is an NPC controlled by the NPC Director.  
**Status:** COMPLETE — agreed simple catalogue/classification scope implemented and focused acceptance passed  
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

The initial selectable Saltwater catalogue contains 16 crime categories: theft, burglary, robbery, fraud, embezzlement, extortion, assault, homicide, unlawful restraint, arson, sabotage, cyber intrusion, identity/document abuse, exploitation, corruption and smuggling.

It also contains 8 non-crime categories: welfare check, missing person, accident, public safety hazard, service disruption, false alarm, civil dispute and assistance request. The external reference catalogue is the UNODC International Classification of Crime for Statistical Purposes (ICCS), version 1.0. It now contains all 11 Level 1 sections and all 63 Level 2 divisions, each with its official code, label and parent-section link. The source specifies a four-level hierarchy; Level 3 groups and Level 4 classes remain for the next import. The data is stored separately in `data/crime/reference_catalogues/unodc_iccs_v1_0.json` and exposed through `runtime/bp13_reference_catalogues.py`. A first candidate crosswalk now maps all 16 Saltwater crime labels to relevant ICCS Level 2 division candidates in `data/crime/reference_catalogues/saltwater_iccs_crosswalk_v1.json`, exposed by `runtime/bp13_iccs_crosswalk.py`. Direct and context-dependent correspondences are distinguished; ambiguous labels such as homicide, exploitation, arson, sabotage and smuggling retain multiple candidates rather than being forced into one code. The crosswalk is a statistical comparison aid, not a legal equivalence table. These entries are not additional selectable Saltwater offences or national criminal legislation.

The existing 1,600 scenario archetypes remain in BP14's generation catalogue. They are scenario templates, not 1,600 separate legal definitions. BP13 supplies the simple classification labels used by those scenarios.

## Unified gameplay expansion (v1)

A first playable expansion is now committed in `data/crime/reference_catalogues/saltwater_game_crime_hierarchy_v1.json`, exposed through `runtime/bp13_game_crime_hierarchy.py`. It expands all 16 existing operational crime categories into **111 selectable incident families** with stable family codes. This is a game-facing taxonomy: it broadens NPC Director incident generation and player classification choices without changing the original 16 category IDs or turning every family into a separate legal offence. The focused acceptance test is `tests/pkg001/test_bp13_game_crime_hierarchy.py` and is included in the fast-feedback workflow.

The full ICCS Level 3/Level 4 reference import remains a separate outstanding source-data task. The 111 gameplay families are not represented as the official 162 ICCS groups or 229 ICCS classes. Additional national/regional reference crosswalks and detailed mapping review remain future expansions.


## Supplementary international and national sources

A source register is maintained at `data/crime/reference_catalogues/supplementary_classification_sources_v1.json`. It records Eurostat's 2017 ICCS implementation guidance (including ECRIS/EULOCS correspondence material), Colombia's ICCS A.C. 2022 adaptation, the Dominican Republic's ICCS A.R.D. adaptation, the UNODC-INEGI correspondence-table hub, and Statistics Finland's machine-readable 2025 ICCS implementation. The Finland API exposes hierarchical items, parent codes and explanatory notes, but is a national implementation requiring version reconciliation; it is not silently treated as the authoritative UNODC ICCS v1.0. Detailed supplementary mappings remain unextracted and unvalidated. Country-specific additions and exclusions must remain separate from the base ICCS.

## Ownership

- **BP12:** owns incident records and incident lifecycle.
- **BP13:** owns crime/non-crime labels and classification decisions.
- **BP14:** owns occurrence generation and hidden causal truth.
- **BP15 onward:** own cases, investigations and later legal processes.

BP13 links to incidents and occurrences; it does not duplicate them or decide guilt.

## Implementation

- `data/crime/classification_catalogue_v1.json`: the small versioned selectable catalogue.
- `data/crime/reference_catalogues/unodc_iccs_v1_0.json`: first sourced international reference catalogue (11 ICCS Level 1 sections).
- `runtime/bp13_reference_catalogues.py`: read-only ICCS reference catalogue loader.
- `data/crime/reference_catalogues/saltwater_iccs_crosswalk_v1.json`: versioned candidate mapping for all 16 Saltwater crime labels.
- `data/crime/reference_catalogues/saltwater_game_crime_hierarchy_v1.json`: 111 playable gameplay families across the 16 Saltwater crime categories.
- `runtime/bp13_game_crime_hierarchy.py`: read-only game taxonomy loader and integrity checks.
- `tests/pkg001/test_bp13_game_crime_hierarchy.py`: family coverage and uniqueness acceptance tests.
- `data/crime/reference_catalogues/supplementary_classification_sources_v1.json`: source register for additional regional/national classification materials.
- `tests/pkg001/test_bp13_supplementary_sources.py`: source-register integrity and honest extraction-status tests.
- `runtime/bp13_iccs_crosswalk.py`: read-only crosswalk loader and integrity checks.
- `tests/pkg001/test_bp13_iccs_crosswalk.py`: crosswalk coverage, target validity and ambiguity checks.
- `runtime/bp13_crime_classification.py`: explicit-code classification rules.
- `tests/pkg001/test_bp13_crime_classification.py`: focused acceptance tests.

The classifier does not guess from narrative, infer guilt, assign suspect roles or read hidden truth. It accepts an explicit category code and an authorised game actor (`player` or `npc-director:<id>`). The caller appends each returned immutable decision to the owning record history.

## Acceptance

BP13's focused tests verify selectable catalogue integrity, NPC Director classification, player review, non-crime and unclassified outcomes, reclassification links, invalid categories, actors and statuses, plus the imported ICCS reference catalogue's 11 unique Level 1 sections, 63 unique Level 2 divisions, valid parent links and four-level hierarchy metadata. The candidate crosswalk tests verify exactly one entry for each of the 16 Saltwater crime labels, valid ICCS division targets, context-dependent multi-mappings and zero mappings for non-crime outcomes.

**Verification:** The focused `crime-classification` regression group passed in Saltwater fast-feedback run [48196477975](https://github.com/Joshuaogri/saltwater/actions/runs/48196477975), including `tests.pkg001.test_bp13_crime_classification`, the crime scenario catalogue, occurrence and hidden-truth firewall tests. The full PKG-001 disposable PostgreSQL validation [48196478016](https://github.com/Joshuaogri/saltwater/actions/runs/48196478016) also passed on commit `2de88fc708e8fd90e529f3003d5b5d20906a19f7`. This closes the BP13 scope defined in this document; it does not turn BP14's 1,600 scenario archetypes into 1,600 legal definitions.

Source references: UNODC, *International Classification of Crime for Statistical Purposes*, Version 1.0 (2015), Part Two, pp. 23–31; UNSD Classification Registry confirms 11 Level 1 sections, 63 Level 2 divisions, 162 Level 3 groups and 229 Level 4 classes. The ICCS is a behavioural statistical classification, not a national legal code. Keep BP13 small. No separate legal-code engine, human-player accounts, duplicate occurrence store or production database migration is required for this game scope.

All changes stay on GitHub `main`. Database tests, if needed later, must use disposable PostgreSQL only. **Do not upload, migrate or write anything to Neon.**