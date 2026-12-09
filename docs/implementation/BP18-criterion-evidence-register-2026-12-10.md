# BP18 — streamlined criterion evidence register

**Branch:** `main`  
**Formal denominator:** 12 criteria (BP17–BP44 streamlined catalogue)  
**Evidence rule:** implementation, local checks, GitHub Actions, owner integration and durable recovery are distinct. No criterion is marked PASS solely because a test was authored.

| Criterion | Current disposition | Implementation / test reference | Remaining evidence or owner dependency |
|---|---|---|---|
| BP18-AT-01 Person identity | PARTIAL | `runtime/bp18_suspects_offenders.py::create_role`; test 01 | BP03 canonical identity existence and unresolved-identity reconciliation are not invoked by BP18. |
| BP18-AT-02 Role separation | PARTIAL | Controlled role vocabulary; tests 02, 07 | Need integrated role-history behaviour across BP17/BP18 and owner-backed charged/acquitted/adjudicated outcomes. |
| BP18-AT-03 Evidence-based basis | PARTIAL | Basis/source/confidence/limitations/scope fields; test 03 | Phrase deny-list is a narrow guard, not an authoritative policy engine or comprehensive source assessment. |
| BP18-AT-04 Status transitions | PARTIAL | Validated append-only transitions and correction events; tests 04, 11, 12 | Full configured authority matrix and legal-event references remain with BP27/BP28 and are not integrated. |
| BP18-AT-05 Alternative explanations | PARTIAL | Append-only alternative explanations; test 05 | Need authorised read integration through BP42 and persistence/recovery of disputed material. |
| BP18-AT-06 Identity resolution | PARTIAL | Explicit unresolved/canonical reference type; test 06 | BP03 alias, mistaken-identity and no-auto-merge reconciliation is not called by this module. |
| BP18-AT-07 Cross-case separation | PARTIAL | Case-bound records and case-scoped view; test 07 | Need integration test proving no cross-case propagation through player/NPC workflows and durable storage. |
| BP18-AT-08 Investigative/legal boundaries | PARTIAL | BP18 remains reference-only; test 08 | Typed owner interfaces to BP16/BP19/BP25/BP27 are not implemented by this baseline. |
| BP18-AT-09 Disclosure and access | PARTIAL | Fail-closed restricted/sealed view helper; test 09 | BP42 must remain authoritative across search, reports and exports; BP27 sealing/disclosure integration is outstanding. |
| BP18-AT-10 Hidden-truth protection | PARTIAL | Fixed allow-list projection; test 10 | No direct generator-truth dependency is present, but end-to-end NPC/player/output-channel firewall evidence is outstanding. Exact `bingo` reveal gate remains unchanged. |
| BP18-AT-11 Audit and persistence | PARTIAL | Immutable events, increasing ticks and source/correction history; test 11 | BP38 record versioning and BP39 durable checkpoint/restore/replay evidence are not connected. |
| BP18-AT-12 Reproducible evidence | PARTIAL | Twelve focused tests authored in `tests/pkg001/test_bp18_suspects_offenders.py`; local behavioural checks passed during implementation | GitHub Actions run for the new commit and integrated normal/disputed/mistaken/cross-case/access-denied/recovery paths are still required. |

## Local verification

A local execution of twelve corresponding behavioural checks passed on 2026-12-10. This is development feedback only; it is not a substitute for the repository's GitHub Actions run. The existing fast-feedback workflow includes the `suspects-and-offenders` group.

## Release decision

**BP18 remains PARTIAL and must not be marked complete yet.** The implementation has been strengthened additively, but the evidence above identifies the remaining owner integrations and durable recovery requirements. No production Neon write, migration, seed or import was performed or authorised.
