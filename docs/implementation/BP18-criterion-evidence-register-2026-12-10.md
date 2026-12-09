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
| BP18-AT-11 Audit and persistence | PARTIAL | New `persist_role_bp38` adapter writes a typed, idempotent BP38 record snapshot; test 15 | Current BP38 adapter is explicitly in-memory preview/test only. No BP18 Postgres record adapter or BP39 checkpoint/restore/replay wiring exists. |
| BP18-AT-12 Reproducible evidence | PARTIAL | Fifteen focused tests authored in `tests/pkg001/test_bp18_suspects_offenders.py`; local behavioural checks passed during implementation | GitHub Actions run for the latest commit and integrated normal/disputed/mistaken/cross-case/access-denied/recovery paths are still required. |

## Local verification

A local execution of twelve corresponding behavioural checks passed on 2026-12-10. This is development feedback only; it is not a substitute for the repository's GitHub Actions run. The existing fast-feedback workflow includes the `suspects-and-offenders` group.

## Release decision

**BP18 remains PARTIAL and must not be marked complete yet.** The implementation now has a durable BP38 PostgreSQL record-store adapter and schema migration (0099), alongside exact-source BP03 identity binding (against a supplied existing canonical BP03 row), direct BP27 charge-reference, BP42 field-authorisation and BP38 in-memory snapshot adapters, with focused regression coverage authored. BP03 canonical identity materialisation, complete cross-surface/NPC hidden-truth proof, durable BP38 Postgres storage and BP39 checkpoint/restore remain genuine blockers. No production Neon write, migration, seed or import was performed or authorised. The latest GitHub Actions fast-feedback run is pending; its success is not claimed.
