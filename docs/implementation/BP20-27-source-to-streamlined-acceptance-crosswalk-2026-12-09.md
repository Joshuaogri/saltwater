# BP20–BP27 Source-to-Catalogue Traceability Review — 2026-12-09

**Branch:** `main`  
**Purpose:** Trace the eight streamlined formal acceptance catalogues to the actual compact specifications, detailed source specifications where present, and focused test methods.  
**Important:** This is a traceability review, not a test result, implementation certification, or completion declaration. No legacy numbered acceptance IDs have been fabricated. The formal parent criteria are the BP20–BP27-AT IDs in the consolidated catalogue.

## Method and evidence limits

- The formal criterion denominator is 9, 9, 9, 10, 9, 10, 12 and 10 respectively (78 total).
- Existing focused test methods are mapped to the outcomes they exercise. A method mapping does not prove the full criterion passes.
- The compact division documents are implementation summaries, not complete substitutes for the detailed domain specifications.
- Several criteria explicitly require BP38/BP39 persistence, BP42 permissions, BP37 time behaviour and BP43 acceptance evidence. The current compact runtime tests are database-free and do not establish those integrations.
- No Neon writes, migrations, deployment, or production persistence verification were performed.

## BP20 — Surveillance (9 formal criteria)

**Source:** `docs/blueprint/divisions/BP-20-SURVEILLANCE.md`; runtime `runtime/bp20_surveillance.py`; tests `tests/pkg001/test_bp20_surveillance.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP20-AT-01 | Operation purpose, scope, case/investigation references and fictional authority | `test_operation_links_existing_case_investigation_and_authority`; `test_required_authority_and_actor` |
| BP20-AT-02 | Source identity/type, owner, effective period, limitations, availability and registration | `test_source_registration_and_unique_ids`; `test_source_owner_and_effective_period_are_preserved`; `test_source_effective_period_blocks_out_of_period_observation`; `test_unavailable_source_cannot_produce_observation` |
| BP20-AT-03 | Validated planned/authorised/active/paused/completed/cancelled lifecycle | `test_lifecycle_and_immutable_history`; `test_authorized_operation_can_be_activated` |
| BP20-AT-04 | Observation source, observer, certainty, limitations, context and method | `test_observation_preserves_uncertainty_and_limits`; `test_observation_records_context_and_method` |
| BP20-AT-05 | Unavailable/degraded source and missing-coverage constraints | `test_unavailable_source_cannot_produce_observation`; `test_coverage_assessment_never_treats_no_observation_as_absence`; `test_unavailable_sources_report_no_coverage_not_absence`; `test_only_active_operation_records_observation` |
| BP20-AT-06 | Reference-only external links and derivative summaries linked to exact observations | `test_external_source_link_is_reference_only_and_unique`; `test_derivative_links_original_observation_without_rewriting_it` |
| BP20-AT-07 | Owner boundaries and no duplicate source records | `test_external_source_link_is_reference_only_and_unique` |
| BP20-AT-08 | Actor validation and no off-screen activity | `test_required_authority_and_actor`; lifecycle tests (full BP42 and paused-clock integration not demonstrated) |
| BP20-AT-09 | Recoverability and BP43 evidence | `test_bp38_store_round_trips_operation_across_store_instances`; `test_bp38_store_preserves_source_observation_and_derivative_history` (in-memory BP38 test double only; no PostgreSQL or BP43 end-to-end evidence) |

**Player-facing implementation:** The interface exposes list/create/show/authorize/start/pause/resume/complete/cancel/source/source-status/observe/link/summary/coverage commands. `tests/pkg001/test_player_interface.py` covers command use and BP38 adapter restore; `tests/pkg001/test_player_commands.py` covers command parsing. GitHub Actions run **48541651973** on `c9ba19a59aa984cbc9be24c24e7f1270865a7223` passed the compile, fast-surveillance and fast-player-interface jobs; the complete fast-feedback workflow passed. Disposable BP11 PostgreSQL acceptance run **48541651897** also passed on that commit, but it is not a BP20 PostgreSQL test.

**Unproven:** BP42 permissions, full paused-clock integration, a real PostgreSQL-backed BP20 restore test and BP43 criterion-level acceptance evidence. The BP38 adapter round-trip currently uses an in-memory record-store test double. BP20 remains PARTIAL.

## BP21 — Intelligence (9 formal criteria)

**Source:** `docs/blueprint/divisions/BP-21-INTELLIGENCE.md`; runtime `runtime/bp21_intelligence.py`; player interface `runtime/player_interface.py`; tests `tests/pkg001/test_bp21_intelligence.py`, `tests/pkg001/test_player_interface.py` and `tests/pkg001/test_player_commands.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP21-AT-01 | Report origin/source, handling and intake | `test_receipt_preserves_source_origin_and_handling`; player receive/show flow |
| BP21-AT-02 | Separate source reliability and information credibility | `test_source_and_content_evaluations_are_separate`; `test_invalid_combined_evaluation_rejected`; player evaluation flow |
| BP21-AT-03 | Provenance and duplicate-origin control | `test_links_are_reference_only_and_unique`; player link flow (independent corroboration/deduplication remains unproven) |
| BP21-AT-04 | Products, hypotheses, uncertainty, gaps and caveats | `test_product_preserves_alternative_explanations_and_caveats`; `test_product_requires_sources_and_hypothesis`; player product flow covers single and multiple hypotheses |
| BP21-AT-05 | Recipient, purpose and restrictions on dissemination | `test_dissemination_requires_recipient_purpose_and_restrictions`; player dissemination flow |
| BP21-AT-06 | Supersession/withdrawal and retained versions | `test_supersede_and_withdraw_preserve_old_version`; player withdrawal/supersession flow |
| BP21-AT-07 | Intelligence is not evidence, charge or guilt | Domain boundary appears in spec; no complete cross-blueprint negative test identified |
| BP21-AT-08 | BP42 security, hidden-truth and recommendation boundaries | No comprehensive permissions/hidden-truth test demonstrated by this focused suite |
| BP21-AT-09 | Durable recovery and BP43 evidence | Current player-interface collections are in-session only; no focused test demonstrates BP38/BP39 restart recovery or BP43 end-to-end evidence |

**Player-facing implementation:** `intelligence list/show/receive/evaluate/link/product/disseminate/supersede/withdraw` commands were added to the existing player interface. They reuse the BP21 runtime and add no new engine or database schema. GitHub Actions run **48544511948** on `d58936fe7f766d294a1d9445cc3caaf05aba4a2b` passed all **40/40 jobs**, including `compile`, `fast-intelligence` and `fast-player-interface`. The separate disposable BP11 PostgreSQL acceptance run **48544511970** passed on the same commit; it is not a BP21 PostgreSQL persistence test.

**Unproven:** origin-claim deduplication across reports, full analytical source-version pinning, authority and delivery-result capture, BP42 security enforcement, hidden-truth non-leakage, BP38/BP39 durable persistence/recovery and BP43 criterion-level evidence. BP21 remains PARTIAL.

## BP22 — Crime scenes (9 formal criteria)

**Source:** `docs/blueprint/divisions/BP-22-CRIME-SCENES.md`; runtime `runtime/bp22_crime_scenes.py`; tests `tests/pkg001/test_bp22_crime_scenes.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP22-AT-01 | Stable scene and BP04/BP12/BP15 references | `test_scene_links_canonical_refs_without_copying` |
| BP22-AT-02 | Authority, control and lifecycle transitions | `test_scene_requires_authority_and_valid_actor`; `test_lifecycle_release_and_reopen` |
| BP22-AT-03 | Boundaries/zones and uncertainty | Only zone references are exercised in access logging; versioned boundary geometry is not demonstrated |
| BP22-AT-04 | Entry/exit actor, role, purpose and zone | `test_access_log_records_entries_exits_and_uncertainty`; `test_access_log_never_fabricated_after_scene_closed` |
| BP22-AT-05 | Safety and contamination recording/escalation | No dedicated focused test identified |
| BP22-AT-06 | Search-area progress, notes and limitations | `test_search_area_partial_status_preserves_limitations`; `test_completed_search_area_cannot_be_rewritten`; `test_scene_notes_keep_certainty_and_limitations` |
| BP22-AT-07 | Recovery referral to BP23 without exhibit ownership | `test_recovery_links_bp23_without_owning_exhibits` |
| BP22-AT-08 | Release, reopening and closure history | `test_lifecycle_release_and_reopen`; `test_access_log_never_fabricated_after_scene_closed` |
| BP22-AT-09 | BP42, pause/time, BP39 and BP43 | No focused test demonstrates these integrated controls |

**Player-facing implementation:** `scene list/create/show/state/access/area/area-status/note/recovery` commands now reuse the existing BP22 runtime through `runtime/player_interface.py`. `tests/pkg001/test_player_interface.py` covers the basic scene lifecycle, access event, partial search area, note and BP23 reference; `tests/pkg001/test_player_commands.py` covers command parsing. GitHub Actions run **48545226430** on `c2a66338aa944c9c0ad4ba72e687229cf1cbea0d` passed all **40/40 jobs**, including `fast-crime-scenes` and `fast-player-interface`. Scene collections are in-session only; this is not a BP38/BP39 restore test.

**Unproven:** versioned scene geometry and sub-scenes, complete access authorisation, safety/contamination workflows, full search method/personnel provenance, restricted reads, paused-time behaviour, BP42 integration, durable BP38/BP39 persistence/recovery and BP43 criterion-level evidence. BP22 remains PARTIAL.

## BP23 — Evidence management (10 formal criteria)

**Source:** `docs/blueprint/divisions/BP-23-EVIDENCE-MANAGEMENT.md`; runtime `runtime/bp23_evidence_management.py`; tests `tests/pkg001/test_bp23_evidence_management.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP23-AT-01 | Stable exhibit identity, description and source references | `test_registration_links_sources_without_copying` |
| BP23-AT-02 | Provisional recovery and explicit missing information | `test_provisional_intake_requires_explicit_gap` |
| BP23-AT-03 | Custody transfer and receiver acknowledgement | `test_transfer_requires_receiver_acknowledgement`; `test_rejected_transfer_does_not_change_custodian` |
| BP23-AT-04 | Condition, package and seal history | `test_condition_and_packaging_are_additive` |
| BP23-AT-05 | Authorised examination submission and return | `test_forensic_submission_and_return_are_separate` |
| BP23-AT-06 | Digital acquisition/hash/source-copy integrity | No digital-integrity test in the compact suite |
| BP23-AT-07 | BP24 submission/return interface | `test_forensic_submission_and_return_are_separate` |
| BP23-AT-08 | Disclosure/court/retention/disposal interfaces | No dedicated focused test identified |
| BP23-AT-09 | Quarantine and exception history | `test_quarantine_preserves_history` |
| BP23-AT-10 | BP42 controls and BP38/BP39 persistence | No focused test demonstrates fine-grained permissions or durable recovery |

**Player-facing implementation:** `evidence list/register/show/custody/transfer/accept/reject/condition/package/forensic-submit/forensic-return/quarantine` commands now reuse the BP23 runtime through `runtime/player_interface.py`. `tests/pkg001/test_player_interface.py` covers intake, initial custody, pending transfer, receiver acceptance/rejection, condition, package/seal, forensic submission/return and quarantine; `tests/pkg001/test_player_commands.py` covers command parsing. GitHub Actions run **48545744602** on `7859815619ce49d497d578d778db343d68a5ceb3` passed all **40/40 jobs**, including `fast-evidence-management` and `fast-player-interface`. Exhibits are in-session only; no BP38/BP39 restore test is claimed.

**Unproven:** detailed recovery metadata, full transfer condition/signature capture, opening/sampling controls, digital evidence, disclosure/court production, retention/disposal, BP42 controls, durable BP38/BP39 persistence/recovery and BP43 criterion-level evidence. BP23 remains PARTIAL.

## BP24 — Forensic examination (9 formal criteria)

**Source:** `docs/blueprint/divisions/BP-24-FORENSICS.md` plus runtime `runtime/bp24_forensic_examination.py`; tests `tests/pkg001/test_bp24_forensic_examination.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP24-AT-01 | Request requires exhibit, case, purpose and authority | `test_links_case_and_bp23_exhibit_without_copying`; `test_request_requires_exhibit_and_authority` |
| BP24-AT-02 | Method reference and assigned examiner | `test_npc_examiner_accepts_and_records_finding`; `test_only_assigned_examiner_can_author_findings` |
| BP24-AT-03 | Sampling/subdivision/remaining quantity and custody continuity | No focused sample-integrity test identified |
| BP24-AT-04 | Explicit finding kinds, limitations and uncertainty | `test_finding_kinds_are_explicit`; `test_npc_examiner_accepts_and_records_finding` |
| BP24-AT-05 | Independent quality assurance and method validation | Review gate is exercised in `test_report_requires_completion_and_review`; full QA/validation not demonstrated |
| BP24-AT-06 | Report provenance and addenda without overwriting | `test_addendum_preserves_original_report_and_increments_version` |
| BP24-AT-07 | Findings do not equal guilt | `test_finding_kinds_are_explicit` |
| BP24-AT-08 | BP27/BP42 access and disclosure | No dedicated permissions/disclosure test identified |
| BP24-AT-09 | Durable recovery and BP43 evidence | No focused test demonstrates BP39 restore or BP43 end-to-end evidence |

**Player-facing implementation:** `forensics list/request/show/status/finding/report/addendum` commands reuse the existing BP24 runtime through `runtime/player_interface.py`. The focused interface test covers request, NPC examiner assignment, examination progress, findings and limitations, completion/review, report issuance, addendum versioning, show/list output and rejection. GitHub Actions run **48546863491** on commit `cb6bab9d7ca932075260fc94bca659d396ae9970` passed all **30/30 jobs**, including `fast-forensic-examination` and `fast-player-interface`. This verifies the compact runtime and player command path; it does not prove every formal criterion or durable persistence.

**Unproven:** examiner competence evidence, equipment/reference standards, sample consumption and return reconciliation, validated controls/deviations, independent review depth, disclosure permissions, BP38/BP39 durable recovery and BP43 criterion-level evidence. BP24 remains PARTIAL.

## BP25 — Arrests and warrants (10 formal criteria)

**Source:** `docs/blueprint/divisions/BP-25-ARRESTS-AND-WARRANTS.md`; runtime `runtime/bp25_arrests_warrants.py`; tests `tests/pkg001/test_bp25_arrests_warrants.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP25-AT-01 | Explicit fictional authority and separate decisions | `test_arrest_requires_grounds_and_explicit_authority`; `test_warrant_application_is_not_issued_warrant` |
| BP25-AT-02 | Person/case references | Covered as fixture inputs in arrest/warrant tests; canonical BP03/BP15/BP16 integration not proven |
| BP25-AT-03 | Grounds, sources and rationale | `test_arrest_requires_grounds_and_explicit_authority` |
| BP25-AT-04 | Warrant draft, decision and variation/version | `test_warrant_decision_and_variation_are_versioned` |
| BP25-AT-05 | Separate execution outcome | `test_arrest_decision_and_execution_are_separate`; `test_arrest_cannot_execute_without_authorisation` |
| BP25-AT-06 | Rights, notices, support and welfare interfaces | No dedicated safeguards test identified |
| BP25-AT-07 | Seizure links BP23 without owning custody | `test_seizure_links_bp23_exhibit_without_owning_custody`; `test_duplicate_seizure_and_wrong_authority_rejected` |
| BP25-AT-08 | Explicit BP26 custody acceptance | No BP26 end-to-end handover test in BP25 focused suite |
| BP25-AT-09 | Invalid/mistaken/withdrawn authority correction | Versioned warrant variation is covered; broader correction/review not demonstrated |
| BP25-AT-10 | BP42/BP37/BP38/BP39/BP43 integration | No focused integrated test identified |

**Player-facing implementation:** the `arrest` command now provides `list`, `consider`, `show`, `decide`, `execute`, `warrant`, `warrant-show`, `warrant-decide`, `warrant-update`, `search`, `search-show`, `search-state` and `seizure`. It reuses the existing BP25 domain functions and stores records in the in-session player interface. NPC Director actors record arrest decisions/execution and warrant/search authorisation steps. Seizures link BP23 exhibit IDs without duplicating exhibit custody. The focused player test exercises arrest decision/execution, warrant issue/suspension/versioned variation, search authorisation/progression, seizure linking, list/show and blocked shortcuts. The BP25 player test is included in the `fast-arrests-warrants` CI group and passed in GitHub Actions run **48548609584** (40/40 workflow jobs overall; BP25 focused group passed).

**Status: COMPLETE — compact player-facing gameplay scope.** GitHub Actions run **48548609584** passed all **40/40 jobs**, including the BP25 focused group and player-interface tests. The `arrest` commands cover the agreed gameplay loop for arrest consideration/decision/execution, warrants, searches and BP23 seizure references. This completion is explicitly limited to the streamlined single-player game scope; it does not claim durable restart persistence or production Neon changes. Broader safeguard, correction-review and shared BP38/BP39/BP42/BP43 platform integrations are recorded as deferred shared-platform work, not as unfinished BP25 gameplay.

## BP26 — Custody management (12 formal catalogue criteria; compact gameplay scope complete)

**Sources:** compact companion `docs/blueprint/divisions/BP-26-CUSTODY-AND-DETENTION.md`; runtime `runtime/bp26_custody_detention.py`; player commands in `runtime/player_commands.py` and `runtime/player_interface.py`; tests `tests/pkg001/test_bp26_custody_detention.py` and `tests/pkg001/test_bp26_player_interface.py`.

**Status: COMPLETE — compact single-player gameplay scope.** The agreed simple workflow is implemented using the existing BP26 runtime and NPC Director actors. It does not attempt to implement the entire legacy custody-management design or introduce new databases, services or real-world mechanisms.

| Compact gameplay outcome | Implementation and test evidence |
|---|---|
| Accept only a completed BP25 arrest into a facility and cell, with NPC custodian acceptance | `custody intake`; `test_intake_requires_completed_arrest`; `test_bp25_handover_welfare_contact_transfer_and_release` |
| List and inspect custody episodes | `custody list`, `custody show`; exercised in the player flow |
| Record completed or declined welfare checks | `custody check`; `test_declined_check_is_preserved`; `test_welfare_check_is_logged_not_medical_record` |
| Record contact/visit references and outcomes | `custody contact`; `test_contact_is_reference_only_and_unique` |
| Release only with an authority reference | `custody release`; `test_release_requires_authority_and_held_status` |
| Transfer only after receiving NPC acceptance; rejected transfer remains at original facility | `custody transfer`, `custody resolve`; `test_transfer_only_completes_on_receiving_acknowledgement`; `test_rejected_transfer_returns_to_held`; player rejection flow |
| Preserve unique event history and monotonic in-game ticks | `test_monotonic_ticks_and_unique_events` |

**Verification:** GitHub Actions run **48549382571**, job `fast-custody-detention`, passed all **12/12 focused tests** on commit `74ead72c8abbc14a331808583a6bcd2f91d95f16`. The tests ran from checkout on `main`; no Neon writes or production database operations were performed.

**Explicitly deferred beyond the compact gameplay baseline:** full identity reconciliation and booking discrepancies; detailed detention authority/review clocks; capacity/staffing optimisation; elaborate risk and healthcare systems; legal-access scheduling; property/incident/force workflows; full shift handover; durable BP38/BP39 persistence/recovery; and BP42/BP43 shared-platform integration. The consolidated 12-criterion catalogue remains the broader platform traceability catalogue and is not represented as 12/12 fully implemented by this compact completion.

## BP27 — Legal processes (10 formal criteria)

**Source:** `docs/blueprint/divisions/BP-27-LEGAL-PROCESSES.md`; runtime `runtime/bp27_legal_processes.py`; tests `tests/pkg001/test_bp27_legal_processes.py`.

| Formal criterion | Source requirement covered | Focused test mapping |
|---|---|---|
| BP27-AT-01 | Stable referral linked to case/person/offence/source | `test_referral_requires_source` |
| BP27-AT-02 | NPC legal decision authority | `test_referral_submission_and_npc_charge_decision` |
| BP27-AT-03 | Proposed/submitted/charge/no-charge/defer status | `test_referral_submission_and_npc_charge_decision`; `test_no_charge_and_defer_are_distinct`; `test_charge_requires_charge_reference` |
| BP27-AT-04 | Disclosure references exact source versions | `test_disclosure_links_source_without_copying_it` (version reference only; full disclosure schedule/redaction/delivery not demonstrated) |
| BP27-AT-05 | Source preservation and reference-only linking | `test_disclosure_links_source_without_copying_it` |
| BP27-AT-06 | Witness/victim/participant safeguards | No dedicated safeguards test identified |
| BP27-AT-07 | BP28 court filing interface | `test_only_authorised_charge_can_be_filed_to_bp28` |
| BP27-AT-08 | Charge/no-charge/defer distinct from guilt | `test_no_charge_and_defer_are_distinct`; domain boundary in specification |
| BP27-AT-09 | BP42 permissions and retention | No focused permissions/retention test identified |
| BP27-AT-10 | Audit chronology and durable recovery | `test_duplicate_event_and_non_monotonic_tick_rejected` (event chronology only; durable recovery not demonstrated) |

**Player-facing implementation:** `legal list/create/show/submit/decide/disclose/file` commands reuse the existing BP27 runtime through `runtime/player_interface.py`. The focused player tests cover charge, disclosure and court filing, plus distinct no-charge/defer outcomes and rejection of filing without an authorised charge. Records are in-session; no durable persistence is claimed.

**Verification:** GitHub Actions run **48552608594**, job `fast-legal-processes`, passed both `tests.pkg001.test_bp27_legal_processes` and `tests.pkg001.test_bp27_player_interface`; the compile job also passed. The overall workflow had a separate BP28 `fast-courts-and-outcomes` failure, which does not invalidate the successful BP27 job.

**Status: COMPLETE — compact single-player gameplay scope.** The agreed BP27 player workflow is implemented and focused tests pass. Full disclosure scheduling/redaction, participant safeguards, sealed/privileged access, retention and durable BP38/BP39 recovery remain deferred shared-platform work, not blockers to this compact gameplay completion. No Neon writes or production database operations were performed.

## Overall conclusion

The 78 formal criteria remain the sign-off denominator. The existing compact runtimes and 71 focused test methods (9+9+10+10+8+8+9+8) provide useful baseline coverage, but the criterion mapping exposes material untested areas. In particular, BP26's detailed design is substantially wider than its compact runtime and has contradictory implementation-status statements.

**BP25 and BP27 are COMPLETE within their approved compact single-player gameplay scopes**, supported by their recorded focused CI runs. BP20–BP24 remain PARTIAL as documented above. BP27 and BP25 are COMPLETE within their approved compact single-player gameplay scopes. BP26 is COMPLETE within its compact single-player gameplay scope; the broader 12-criterion catalogue still records deferred shared-platform work. Catalogue reduction, gameplay completion, broader shared-platform integration and production persistence are distinct claims; no production Neon changes are recorded.
