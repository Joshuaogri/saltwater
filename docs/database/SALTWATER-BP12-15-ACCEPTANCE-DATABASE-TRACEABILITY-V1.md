# BP12–BP15 Acceptance Source Normalisation and Database Traceability

**Version:** 0.1 — source-derived normalisation, 2026-12-19  
**Status:** SOURCE INVENTORY COMPLETE FOR THE ACCEPTANCE MATERIAL LISTED — NOT A FORMAL UNIFIED CRITERION REGISTER  
**Authority:** Original active BP12–BP15 specifications and current tests on GitHub `main`.

## 1. Counting rule

These four blueprints do not share a common acceptance format. The register below preserves each source's native unit:
- BP12: six completion outcomes plus focused integration acceptance; no formal numbered criterion denominator in the active spec.
- BP13: ten explicit criterion-to-test rows.
- BP14: named acceptance suites and catalogue dimensions; 48 tests in the cited expanded acceptance run, with a later 57-test completion run. Archetype/catalogue counts are data coverage, not criteria.
- BP15: narrative acceptance coverage and focused test suites; no separate numbered formal criterion denominator in the active spec.

Do not add 6 + 10 + 48 + 17 or otherwise present unlike units as a criterion total.

## 2. BP12 — incident master

### 2.1 Native acceptance outcomes

| Source outcome | Authoritative record family | Runtime/database interface | Candidate direct tests |
|---|---|---|---|
| Idempotent incident creation; event-backed lifecycle | Incident master, lifecycle event, idempotency key | `runtime/bp12_incident_service.py`; `sw_incident.create_incident`, `transition_incident`; BP35 event work | `test_bp12_incident_service.py`, `incident_management_acceptance.sql` |
| NPC command assignment and succession | Command role/assignment and handover history | `runtime/bp12_incident_supervision.py`; `sw_incident.record_command_handover`; BP08 authority/personnel readers | `test_bp12_command_handover_postgres.py`, `test_bp12_incident_supervision.py` |
| Incoming NPC acknowledgement required for handover | Append-only command handover history | `sw_incident.record_command_handover`, `command_handover_history` | `test_bp12_authorised_command_handover.py`, `test_bp12_command_handover_postgres.py` |
| Ordered incident history with source provenance | Incident decision and operational timeline | `sw_incident.incident_decision`, `operational_timeline`; `sw_core.simulation_event` | `test_bp12_authorised_operational_timeline.py`, `test_bp12_incident_service.py` |
| BP10 field events and BP11 communications appear as linked timeline entries | Typed source-event links; no copied BP10/BP11 authoritative records | `runtime/bp12_incident_operational_events.py`; `sw_incident.record_operational_timeline_event` | `bp12_bp10_handover_timeline_acceptance.sql`, `bp11_contact_incident_bridge_acceptance.sql` |
| Focused Python tests and full disposable PostgreSQL integration pass | Cross-domain integration and durable incident lifecycle | `tests/pkg001/incident_management_acceptance.sql` and BP12 test modules | Recorded focused and disposable workflow evidence in BP12 spec |

### 2.2 Additional selected test inventory

The following currently inspected test files contain 83 test functions in total (27 + 4 + 14 + 8 + 8 + 9 + 3 + 8 + 2?); this is a selected-file inventory, not the full BP12 test denominator:

- `test_bp12_incident_service.py`: 27
- `test_bp12_command_handover_postgres.py`: 4
- `test_bp12_incident_supervision.py`: 14
- `test_bp12_authorised_operational_timeline.py`: 8
- `test_bp12_authorised_command_handover.py`: 8
- `test_bp12_incident_intelligence.py`: 9
- `test_bp12_canonical_supervision_provider.py`: 3
- `test_bp12_authorised_location_history.py`: requires separate extraction
- `test_bp12_incident_created_handler.py`: requires separate extraction

Two additional BP12 test files (location-history and incident-created-handler) were identified but not counted in this selected total. The exact test function names are retained in the source files; do not create artificial BP12-AT IDs.

### 2.3 Database boundary correction

BP12 runtime modules directly reference the `sw_incident` schema, which was missing from the earlier 13-schema runtime inventory. Key objects include:
- `sw_incident.incident`, `incident_current`, `incident_location`, `incident_location_history`;
- `sw_incident.incident_decision`, `operational_timeline`, `command_handover_history`;
- `sw_incident.create_incident`, `transition_incident`, `record_incident_assessment`, `record_operational_timeline_event`, `record_command_handover`.

BP12 owns the incident master and its own decision/timeline/command records. BP11 calls/CAD and BP10 field activities remain separate source records.

## 3. BP13 — crime classification

The active spec contains ten criterion-to-test rows. These are outcome-level criteria, not 100 separate criteria.

| # | Criterion (source wording condensed) | Owner records | Tests |
|---:|---|---|---|
| 1 | Versioned catalogue: 29 crime + 8 non-crime categories, 196 gameplay families | BP13 category/family catalogue | `test_catalogue_is_small_and_versioned`; `test_expands_all_29_operational_crime_categories`; `test_every_category_has_unique_playable_families` |
| 2 | NPC Director creates attributable provisional classification | Classification decision | `test_npc_director_can_classify_a_crime`; 100-case fixture |
| 3 | Player can review/make classification | Player review decision | `test_player_can_make_a_classification` |
| 4 | Non-crime reports classify as non-crime | Classification outcome | `test_non_crime_is_a_valid_result`; 100-case fixture |
| 5 | Insufficient information can remain unclassified | Unclassified decision | `test_unknown_information_can_remain_unclassified`; 100-case fixture |
| 6 | Reclassification links previous decision without erasure | Decision history/supersession link | `test_reclassification_preserves_previous_decision_reference` |
| 7 | Invalid category, actor, status or missing reason rejected | Validation/audit boundary | `test_unknown_category_and_unapproved_actor_are_rejected`; `test_invalid_status_and_missing_reason_are_rejected` |
| 8 | Stable unique family codes and category lookup | Family catalogue | `test_every_category_has_unique_playable_families`; known/unknown category lookup tests |
| 9 | Classification separate from BP14 hidden occurrence truth | Typed BP13 decision; restricted BP14 truth | hidden-truth firewall, occurrence and BP14 generation tests |
| 10 | Representative 100-case fixture covers all active crime/non-crime categories | Versioned fixture and classification results | `test_100_case_acceptance_catalogue_covers_all_crime_and_non_crime_categories` |

Current inspected focused test files contain 14 test functions (9 classification + 5 gameplay hierarchy), excluding supplementary-source and ICCS crosswalk modules. The active spec records a 30/30 fast-feedback run and a separate 100-case fixture. This does not imply 100 database records or a production SQL deployment.

## 4. BP14 — crime occurrence and concealed truth

No separate numbered formal criterion catalogue is present in the active BP14 source. Its acceptance is suite- and catalogue-based.

| Acceptance group | Existing owner records / boundary | Candidate tests |
|---|---|---|
| Base generator and 1,600 archetypes | BP14 occurrence identity, generator provenance and concealed solution | `test_bp14_crime_generation.py` |
| Expanded 1,960 detailed context archetypes; 10 contexts per family | BP14 detailed archetype catalogue, occurrence context and variation profile | `test_bp14_occurrence_expansion.py` |
| Family/category/context compatibility | BP13 taxonomy reference; BP14 generated occurrence | expansion suite and `test_bp14_realism.py` |
| Determinism, seed variation and canonical location | Generator seed, occurrence ID, BP02 typed location reference | generation and expansion suites |
| Tick-gated witness/reporting/uncertainty context | BP14 context availability and BP37 tick reference | expansion suite |
| Hidden-truth exclusion and exact bingo reveal | Restricted BP14 truth; BP42 grant/session/case binding; audit metadata | hidden-truth firewall and exact reveal tests in expansion suite |
| BP36 relationship reuse | Typed BP36 relationship reference; no duplicate relationship | `test_verified_bp36_relationship_is_reused_without_being_recreated` and related expansion tests |
| Context coherence and family-aware realism | Existing BP14 archetype/context dimensions | `test_bp14_realism.py` |

Current inspected files contain 41 named test functions across the expansion (26), base generation (6) and realism (9) modules. The BP14 specification cites a 48-test expanded run and a later 57-test crime/hidden-truth group. These are run-level suite counts, not criterion counts. The 1,600 and 1,960 figures are catalogue sizes, not acceptance denominators.

**Database security requirement:** occurrence creation and truth persistence must be separate from player-visible projections. BP42 must enforce the exact case-specific hidden-truth reveal path. No NPC or ordinary report/reader may access the hidden solution.

## 5. BP15 — case management

No separate numbered formal criterion catalogue is present in the active BP15 source. Acceptance is described through lifecycle coverage and explicit focused test suites.

| Acceptance area | Owner record family | Evidence source |
|---|---|---|
| Case creation links sources without copying them | Case master; typed BP12 incident/BP14 occurrence source links | `test_case_creation_links_sources_without_copying_them` |
| State changes, closure and reopening preserve history | Case state and append-only case events | `test_simple_case_lifecycle_and_reopening_preserve_history` |
| Ownership transfer is attributable and append-only | Case owner and case event | `test_owner_transfer_is_attributable_and_append_only` |
| Invalid transitions, duplicate IDs, actors and missing basis rejected | Validation/idempotency | `test_invalid_transitions_and_duplicate_events_are_rejected`; actor/basis test |
| Immutable records and management dimensions | Case version/admin snapshot | immutable case and priority/urgency/complexity/sensitivity tests |
| Team and related-case links non-destructive | Typed assistance/related-case links | `test_team_and_related_case_links_are_non_destructive` |
| BP17 parties and document references do not copy source records | Typed owner references | `test_party_and_document_references_do_not_copy_source_records` |
| Supervisory review and tick-based schedule | Review event and BP37 schedule reference | `test_supervisory_review_and_tick_based_review_schedule` |
| Referral lifecycle and closure gate | Referral record and case closure checklist | `test_referral_lifecycle_and_closure_gate` |
| Handover requires acknowledgement | Pending/accepted handover event | `test_handover_requires_acknowledgement_before_owner_changes` |
| Deterministic management metrics | Read projection at supplied simulation tick | `test_management_metrics_are_tick_deterministic` |
| Player case commands and BP42 field filtering | Authenticated player actor and field-level authorization | `test_bp15_player_case_commands.py` |
| PostgreSQL writer/reader and append-only history | `sw_police.case_record`, `case_event`, atomic writer functions | `test_postgres_case_port.py`; disposable SQL acceptance |

Current inspected focused files contain 33 named test functions: case domain (17), player commands (7), PostgreSQL port (9). The BP15 spec also records earlier disposable PostgreSQL acceptance for proposals 0250/0251 and a later case-owner event bridge; those references are historical evidence only. The current GitHub tree has no `db/proposals/` directory, so these old proposal paths are not current DDL sources and must not be restored as migrations.

## 6. Corrections to the combined denominator

- BP12: six native completion outcomes; no formal numbered criterion count.
- BP13: ten criterion-to-test outcome rows.
- BP14: no formal numbered criteria; suite/catalogue acceptance.
- BP15: no formal numbered criteria; narrative and test-function acceptance.
- BP06–BP11: 382 numbered scenarios remain scenario coverage, not formal criterion IDs.
- BP16: 120 formal INV-AT criteria.
- BP17–BP44: 299 formal criteria.
- BP01–BP05: 232 formal criteria.

The three normalized formal registers currently total 651 IDs (BP01–05, BP16, BP17–44). BP13's ten criterion rows are an additional native outcome-level table but should not be combined with that count without an explicit catalogue normalization decision.

## 7. Next work

1. Extract and map the BP06–BP11 scenario IDs to owner records, runtime interfaces and exact test functions without relabelling them as formal criteria.
2. Complete BP07–BP11 runtime SQL inventory beyond the filename-selected adapter set, especially BP11's actual `sw_comms`/incident integration.
3. Expand BP12 object signatures and exact transaction/read authorization boundaries.
4. Resolve BP16 disposition conflicts against current BP43 TestDefinition/TestResult records.
5. Complete remaining runtime module SQL scan and classify test SQL files by fixture dependency.
6. Only then build the physical table/column/constraint catalogue for Architecture v2.

No production Neon operation, migration, data import, Vercel build or Render operation was performed.
