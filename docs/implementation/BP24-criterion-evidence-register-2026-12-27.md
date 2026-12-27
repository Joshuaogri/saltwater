# BP24 — Forensic Examination
## BP43 formal acceptance evidence register

**Branch:** `main`  
**Production target:** Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Installation result:** PASS  
**Evidence date:** 2026-12-27

## Production installation evidence

| Item | Verified result |
|---|---|
| Global BP38 schema migration | Version 16 — installed |
| BP24 record contract | 1 restricted contract, owner `BP-24` |
| BP42 permission migration | Version 14 — installed |
| BP24 scoped player grants | 49 active grants |
| BP24 canonical examination records | 0 seeded; ready for live game records |
| Production database size at final check | 157,786,112 bytes |
| BP22/BP23/BP24 owner checkpoint validators | PASS |
| BP38 domain-record manifest validator | PASS |
| BP39 required technical gates | 12/12 PASS |
| BP39 business-minimum gate | FAIL — separate BP04 business-registry gate, outside BP24 ownership |
| BP39 overall checkpoint validity | Not yet valid because the separate BP04 business-minimum gate is not passed |

### Guarded production run evidence

- Read-only exact-target preflight: [GitHub Actions run 52171683367](https://github.com/Joshuaogri/saltwater/actions/runs/52171683367) — PASS.
- Guarded production installation and owner verification: [GitHub Actions run 52173579663](https://github.com/Joshuaogri/saltwater/actions/runs/52173579663) — PASS.
- Disposable PostgreSQL migration and persistence acceptance: [GitHub Actions run 52171815838](https://github.com/Joshuaogri/saltwater/actions/runs/52171815838) — PASS, 21 tests.
- BP42 focused regression suite: [GitHub Actions run 52170381672](https://github.com/Joshuaogri/saltwater/actions/runs/52170381672) — PASS.

### Exact production migration identities

| Migration | SHA-256 | Result |
|---|---|---|
| `0016_bp24_forensic_examination_record_contract.sql` | `37a71f7d8619437339c46853f33474aab5ba7bc69702b413c3ebc82b8cbca732` | Applied |
| `0016.json` schema manifest | `e4f7437f82ad03d04f8b0e8ab30f3238f97f6f1bf18d566f2027ea1cf4522da5` | Verified |
| `0014_bp42_bp24_forensic_player_grants.sql` | `72849dd24ae2521175f630c309e2ade7175b5cf631e9f97ba0d956081556c450` | Applied |

Global migration plan SHA-256: `4ad859e309ccc49cfaaf93cb4e9e17a0dd8614dfea5d519a9511174de3d88d43`  
BP42 migration plan SHA-256: `477a70c55bef38fc81f9da5694bf8e9fc012390ba6aad4b5a2b71275bc35c5d1`

## Formal acceptance criteria

### BP24-AT-01 — Submission acceptance
**PASS.** Examination requests require valid BP23 exhibit, submission, exact source version, authority, case and condition references.

Evidence:
- `test_submission_requires_exact_linked_bp23_sources`
- `test_forensic_request_requires_case_and_exhibit_grants`

### BP24-AT-02 — Method and competence
**PASS.** Method/version, equipment, reference standard, examiner competence, validation and limitations are mandatory and linked.

Evidence:
- `test_method_equipment_reference_standard_and_competence_are_required`

### BP24-AT-03 — Sample integrity
**PASS.** Sample quantity, transfer, consumption, subdivision, parent lineage, remaining quantity and exact BP23 version continuity are enforced.

Evidence:
- `test_sample_quantity_chain_rejects_overdraw_and_records_remaining`
- `test_sample_subdivision_lineage_and_no_sampling_decision`
- `test_exact_bp23_source_version_is_refreshed_after_sampling`

### BP24-AT-04 — Results and uncertainty
**PASS.** Observations, results, interpretations, limitations, exclusions and inconclusive outcomes remain distinct; uncertainty is retained and positive results are not forced.

Evidence:
- `test_finding_kinds_uncertainty_and_interpretation_boundary`
- `test_report_requires_review_and_no_forced_positive_result`

### BP24-AT-05 — Quality assurance
**PASS.** Independent reviewer, checklist, validation references, deviations and corrective action are recorded; passing or conditional-passing review is required before review/report progression.

Evidence:
- `test_independent_quality_review_required_before_review_and_report`
- `test_report_requires_review_and_no_forced_positive_result`

### BP24-AT-06 — Report provenance
**PASS.** Reports pin examiner, method/version, findings, quality review and exact exhibit versions. Addenda and corrections preserve superseded report versions.

Evidence:
- `test_report_provenance_and_correction_are_versioned`
- `test_addendum_preserves_prior_report_value`

### BP24-AT-07 — Interpretation boundary
**PASS.** Findings cannot by themselves establish identity, guilt, causation or a court conclusion.

Evidence:
- `test_finding_kinds_uncertainty_and_interpretation_boundary`
- `test_forensic_output_requires_bp42_record_source_and_field_grants`

### BP24-AT-08 — Disclosure and permissions
**PASS.** BP42 action-specific, case, exhibit, source, linked-record and field-level grants are installed. BP14 hidden-truth access is not granted.

Evidence:
- `test_forensic_output_requires_bp42_record_source_and_field_grants`
- `test_forensic_request_requires_case_and_exhibit_grants`
- `test_forensic_show_requires_record_case_and_exhibit_source_grants`
- `test_forensic_mutations_require_action_specific_grants`
- Production BP42 migration 0014 and 49 scoped grants.

### BP24-AT-09 — Persistence and evidence
**PASS for BP24 owner records and recovery manifest.** BP24 records are persisted through BP38 canonical versions, restored after restart, corrected append-only and validated by the BP24 owner checkpoint validator. No production forensic records were fabricated for installation.

Evidence:
- `test_round_trip_restores_all_nested_bp24_records`
- `test_changes_append_canonical_bp38_versions_and_restore_after_restart`
- `test_identical_save_is_idempotent_and_invalid_record_rejected`
- `test_checkpoint_owner_validator_passes_and_fails_closed`
- `test_durable_examination_survives_player_interface_restart`
- `test_save_restore_append_only_correction_and_list` against disposable PostgreSQL.
- Production BP24 owner checkpoint validator and BP38 domain manifest — PASS.

## Test inventory

The disposable acceptance run executed 21 tests across:
- `tests/pkg001/test_bp24_forensic_examination.py` — 12 domain tests.
- `tests/pkg001/test_bp24_forensic_store.py` — 4 store/recovery tests.
- `tests/pkg001/test_bp24_player_interface.py` — 4 player/security tests.
- `tests/pkg001/test_bp24_forensic_postgres.py` — 1 real PostgreSQL integration test.

Disposable validation used the BP38 canonical record schema and BP42 owner migration on an isolated PostgreSQL service. It did not create or modify production data.

## Ownership and outstanding separate gate

BP23 retains ownership of exhibit identity, custody and condition. BP24 owns forensic examination records. BP38 owns immutable canonical versions. BP39 owns checkpoint/recovery manifests. BP42 owns authorisation. BP43 owns this acceptance evidence.

**Separate BP04 note:** the BP39 `business_minimum` gate remains failed and is explicitly outside BP24 ownership. All 12 BP39 required technical gates and the BP24 owner manifest passed. This register does not claim that the separate BP04 business-registry gate or the overall BP39 checkpoint is complete.
