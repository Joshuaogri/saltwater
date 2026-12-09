# BP18 — streamlined criterion evidence register

**Branch:** `main`  
**Formal denominator:** 12 criteria (BP17–BP44 streamlined catalogue)  
**Evidence rule:** implementation, local checks, GitHub Actions, owner integration and durable recovery are distinct. No criterion is marked PASS solely because a test was authored.

| Criterion | Current disposition | Implementation / test reference | Remaining evidence or owner dependency |
|---|---|---|---|
| BP18-AT-01 Person identity | PARTIAL | Explicit unresolved default, positive canonical person_id requirement and append-only bind operation; tests 01, 17, 18 | BP18 now defaults all references to UNRESOLVED and requires an existing BP03 person row (positive person_id plus exact source_ref) before binding; test 17. This is a repository adapter contract, not yet a live database query integration. BP03 opening seed materialisation remains unauthorised. |
| BP18-AT-02 Role separation | PARTIAL | Controlled role vocabulary; tests 02, 07 | Need integrated role-history behaviour across BP17/BP18 and owner-backed charged/acquitted/adjudicated outcomes. |
| BP18-AT-03 Evidence-based basis | PARTIAL | Basis/source/confidence/limitations/scope fields; test 03 | Phrase deny-list is a narrow guard, not an authoritative policy engine or comprehensive source assessment. |
| BP18-AT-04 Status transitions | PARTIAL | Validated append-only transitions and correction events; tests 04, 11, 12 | Full configured authority matrix and legal-event references remain with BP27/BP28 and are not integrated. |
| BP18-AT-05 Alternative explanations | PARTIAL | Append-only alternative explanations; test 05 | Need authorised read integration through BP42 and persistence/recovery of disputed material. |
| BP18-AT-06 Identity resolution | PARTIAL | Explicit unresolved/canonical reference type; test 06 | BP03 alias, mistaken-identity and no-auto-merge reconciliation is not called by this module. |
| BP18-AT-07 Cross-case separation | PARTIAL | Case-bound records and case-scoped view; test 07 | Need integration test proving no cross-case propagation through player/NPC workflows and durable storage. |
| BP18-AT-08 Investigative/legal boundaries | PARTIAL | New `link_bp27_legal_process` requires matching BP27 case/person and CHARGE_AUTHORISED/FILED charge; test 14 | BP16/BP19/BP25 links and full BP27 legal lifecycle remain external owner workflows; BP18 cannot create or decide charges. |
| BP18-AT-09 Disclosure and access | PARTIAL | New `authorised_role_view_bp42` requires BP42 field-level authorisation; test 13; local restricted audience guard; test 09 | Search, reports, exports and BP27 sealing/disclosure must call the same policy; end-to-end application wiring remains outstanding. |
| BP18-AT-10 Hidden-truth protection | PARTIAL | Fixed allow-list BP18 projection and BP42-authorised projection; tests 10 and 13; existing central exact-`bingo` firewall suite | NPC Director knowledge sourcing and all player/NPC/report/export/log/analytics output paths are not yet demonstrated end-to-end. Exact `bingo` reveal gate remains unchanged. |
| BP18-AT-11 Audit and persistence | PARTIAL | `persist_role_bp38` writes a typed BP38 snapshot; `PostgresRecordStore` and migration `0099` now have real disposable-PostgreSQL coverage for creation, replay, conflicting keys, append-only correction history and update/delete rejection (PKG-001 run 48432605354, step 126). | BP18 owner-specific BP39 checkpoint/restore/replay validation and application wiring remain outstanding. No production Neon migration or write was performed. |
| BP18-AT-12 Reproducible evidence | PARTIAL | Eighteen focused BP18 tests in `tests/pkg001/test_bp18_suspects_offenders.py`; fast-feedback run 48432605156 passed, including `fast-suspects-and-offenders`. Disposable PostgreSQL run 48432605354 passed, including the new BP38 integration step 126. | The end-to-end BP18 player/NPC and BP39 restore/replay paths are not yet demonstrated; the current evidence does not justify VERIFIED or complete. |

## Local verification

A local execution of twelve corresponding behavioural checks passed on 2026-12-10. This is development feedback only; it is not a substitute for the repository's GitHub Actions run. The existing fast-feedback workflow includes the `suspects-and-offenders` group.

## Release decision

**BP18 remains PARTIAL and must not be marked complete yet.** The implementation now has a durable BP38 PostgreSQL record-store adapter and migration 0099, with real disposable-PostgreSQL creation, replay, conflicting-key, correction-history and append-only checks passing in run `48432605354`; BP18 focused fast-feedback tests passed in run `48432605156`. Exact-source BP03 identity binding (against a supplied existing canonical BP03 row), BP27 charge-reference and BP42 field-authorisation adapters are implemented. Remaining blockers are BP03 canonical identity materialisation/lookup integration, complete cross-surface and NPC hidden-truth proof, and BP39 owner-specific checkpoint/restore/replay validation. No production Neon write, migration, seed or import was performed or authorised.
