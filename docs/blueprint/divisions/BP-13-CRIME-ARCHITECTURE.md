# BP-13 — Crime Classification

**Project:** Saltwater, fictional one-city police simulation  
**Gameplay model:** One human player. Every other person and officer is an NPC controlled by the NPC Director.  
**Status:** IMPLEMENTED — catalogue, durable Neon persistence, access controls and player API added; hosted API activation and final end-to-end verification remain deployment-gated  
**Production database:** Installed in Saltwater Neon production under `sw_crime`; see `db/domain-migrations/bp13/README.md`.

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
- `runtime/bp13_classification_service.py`: BP42-authorised player/NPC Director adapter, BP12 incident linkage through a narrow BP13-owned source view, durable append-only decisions, optional family selection and hidden-truth source rejection.
- `runtime/bp12_incident_created_handler.py`: on canonical incident-created event, the NPC Director records an initial provisional BP13 classification using only the explicit BP12 category code; unknown codes remain unclassified. The handler is idempotent and never reads report narrative or BP14 hidden truth.
- `db/domain-migrations/bp13/`: five owner-scoped production migrations, including the 29/8/196 catalogue, immutable decision chain, family-level decisions, history views and database-level hidden-truth firewall.
- `api/server.py`: authenticated player catalogue, incident classification history and classification-decision endpoints.
- `tests/pkg001/test_bp13_classification_service.py`: durable service access, player/NPC attribution, family validation and hidden-truth rejection tests.
- `data/crime/bp13_classification_acceptance_100_v1.json`: deterministic 100-case acceptance fixture covering all 29 crime categories, all 8 non-crime categories and 2 unclassified outcomes.
- `tests/pkg001/test_bp13_crime_classification.py`: focused rules and 100-case acceptance tests.

The classifier does not guess from narrative, infer guilt, assign suspect roles or read hidden truth. It accepts an explicit category code and an authorised game actor (`player` or `npc-director:<id>`). The caller appends each returned immutable decision to the owning record history.

## Acceptance

BP13 acceptance verifies selectable catalogue integrity, NPC Director classification, player review, non-crime and unclassified outcomes, reclassification links, invalid categories, actors and statuses. The 100-case fixture executes 90 crime classifications spanning all 29 crime categories, 8 non-crime classifications spanning all 8 non-crime categories, and 2 unclassified outcomes. The native gameplay hierarchy tests verify all 29 operational categories, 196 stable unique family codes and valid category lookup. Archived external reference data is not a completion gate.

## Criterion-to-test reconciliation

| BP13 criterion | Evidence / test |
|---|---|
| Versioned catalogue contains 29 crime and 8 non-crime categories and 196 gameplay families | test_catalogue_is_small_and_versioned; test_expands_all_29_operational_crime_categories; test_every_category_has_unique_playable_families |
| NPC Director can make an attributable provisional crime classification | test_npc_director_can_classify_a_crime; 100-case acceptance test |
| Player can review and make a classification | test_player_can_make_a_classification |
| Non-crime reports receive a non-crime classification | test_non_crime_is_a_valid_result; 100-case acceptance test |
| Insufficient information remains unclassified | test_unknown_information_can_remain_unclassified; 100-case acceptance test |
| Reclassification links to the previous decision without erasing it | test_reclassification_preserves_previous_decision_reference |
| Invalid categories, actors, statuses and missing reasons are rejected | test_unknown_category_and_unapproved_actor_are_rejected; test_invalid_status_and_missing_reason_are_rejected |
| Crime families have stable unique codes and category lookup | test_every_category_has_unique_playable_families; test_known_category_returns_expected_family; test_unknown_category_is_rejected |
| Classification remains separate from BP14 hidden occurrence truth | tests.pkg001.test_hidden_truth_firewall; tests.pkg001.test_crime_occurrence; tests.pkg001.test_bp14_crime_generation; BP13 database source constraint and writer guard |
| Player classification is authenticated and persisted against BP12 incidents | `/api/player/incidents/{incident_id}/classification`; `PostgresBP13ClassificationService.record_player_incident` |
| NPC Director classifications are attributable and persisted | `PostgresBP13ClassificationService.record_npc_decision`; automatic BP12 incident-created integration |
| Initial NPC classification is idempotent and uses only explicit BP12 category codes | `tests.pkg001.test_bp12_incident_created_handler` |
| Player can inspect catalogue and decision history and submit a review/reclassification | authenticated BP13 player API routes and `tests.pkg001.test_bp13_player_api` |
| Family-level choices persist with category consistency | `classification_decision.family_code`; migration 0004 |
| Reclassification history is durable and append-only | `classification_history`, `current_classification`; migration 0002 and 0004 |
| Representative 100-case acceptance covers every active crime and non-crime category | test_100_case_acceptance_catalogue_covers_all_crime_and_non_crime_categories using data/crime/bp13_classification_acceptance_100_v1.json |

The 100 cases are a deterministic classification acceptance fixture, not 100 new BP14 occurrence templates. Existing 1,600 BP14 archetypes remain unchanged.

**Latest verification:** BP13 disposable PostgreSQL workflow [#20](https://github.com/Joshuaogri/saltwater/actions/runs/51951417709) passed the five-migration owner bootstrap, rollback-safe PostgreSQL acceptance, Python compilation and **135 targeted tests**. Coverage includes the 100-case catalogue, all 29 categories and 196 families, BP13 persistence and player API, BP12 incident-created NPC classification, BP42 access policy, Simulation Director and application composition. Earlier fast-feedback run [49138888829](https://github.com/Joshuaogri/saltwater/actions/runs/49138888829) passed 30/30 jobs for the original BP13 catalogue and BP14 hidden-truth regression suite. These verify source and disposable PostgreSQL acceptance; hosted API activation remains deployment-gated.

Source references: UNODC, *International Classification of Crime for Statistical Purposes*, Version 1.0 (2015), Part Two, pp. 23–31; UNSD Classification Registry confirms 11 Level 1 sections, 63 Level 2 divisions, 162 Level 3 groups and 229 Level 4 classes. The ICCS is a behavioural statistical classification, not a national legal code. Keep BP13 small. No separate legal-code engine, human-player accounts or duplicate occurrence store is required for this game scope. The BP13-owned production schema and classification persistence are installed under the user's explicit authorization; this does not create a separate occurrence store.

The user explicitly authorised full BP13 installation, superseding this document's former no-Neon instruction. Production installation is limited to BP13-owned schema, migration ledger, catalogue rows and controlled classification APIs. No incidents, occurrences, NPC decisions or player decisions have been seeded. The database is installed, but no Vercel or Render operation was performed; hosted API deployment remains separately gated.

## Added crime coverage

The active catalogue now has 29 crime categories and 196 selectable gameplay families. New categories explicitly cover sexual violence and offences (including rape, attempted rape, sexual assault, child sexual assault, sexual coercion, non-consensual intimate-image abuse, indecent exposure and sexual harassment), drug offences, weapons offences, public-order offences, stalking and harassment, environmental offences, animal cruelty and wildlife offences, justice/process obstruction, financial and market offences, maritime security offences, organised criminal activity, terrorism-related offences, and border/immigration offences. These are gameplay classification labels; a report or classification is not a finding of guilt. The sexual-violence families use neutral, non-graphic labels and remain subject to the same evidence and hidden-truth separation rules.


### Further crime coverage added

The active Saltwater catalogue now contains 29 crime categories and 196 gameplay families. The latest additions explicitly cover money laundering, tax evasion, insider trading, market manipulation, currency counterfeiting, counterfeit-goods distribution, sanctions evasion, maritime piracy, vessel hijacking, illegal fishing, organised criminal enterprises, racketeering, gang-related criminal activity, illegal gambling operations, terrorism-related violence and financing, and border/immigration offences. These are fictional gameplay labels; cross-cutting context and suspected conduct do not by themselves establish guilt. Existing categories and codes remain stable.
