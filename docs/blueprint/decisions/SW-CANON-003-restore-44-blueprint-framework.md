# SW-CANON-003 — Restore the Saltwater BP01–BP44 Framework

**Decision date:** 2026-12-01  
**Authority:** Explicit user direction in the Saltwater project conversation.  
**Status:** APPROVED — canonical blueprint structure restored.  
**Restoration state:** STRUCTURAL RESTORATION COMPLETE (2026-12-01); detailed BP-by-BP implementation and acceptance revalidation remains ongoing.  
**Effective scope:** BP-01 through BP-44 inclusive.  
**Repository:** `Joshuaogri/saltwater`, `main` only.

## 1. Decision

Saltwater returns to its approved **44-blueprint framework**. BP-01–BP-44 are once again the active canonical division structure, specification set, ownership model, implementation roadmap and acceptance framework.

This decision supersedes the 2026-11-30 BP01–BP15 streamlined development scope. The BP01–BP15 consolidation is retained as a dated historical planning artefact and evidence of work performed during that interval; it is no longer the governing division structure or acceptance authority.

No division is added, removed, merged, split, reordered or renamed by this restoration. The approved 44 division titles and ownership boundaries remain those in `SALTWATER-MASTER-BLUEPRINT.md`.

## 2. Preserve original source and traceability

1. The original 52-division source in `docs/governance/SALTWATER_MASTER_BLUEPRINT.json` remains preserved and unchanged.
2. The 52→44 crosswalk remains the lossless traceability bridge from the 52 source divisions to the 44 approved target divisions.
3. The crosswalk's **228/228 source requirement and test IDs mapped** remains the structural baseline. Its 168 requirements and 60 source tests must remain traceable to the 44 target specifications.
4. The restoration does not rewrite source wording, erase crosswalk findings, or treat mapping as implementation or acceptance.
5. All 44 detailed division specifications remain in force. Their requirements, domain ownership, acceptance catalogues, interfaces and evidence must be reconciled against current implementation.

## 3. Treatment of the BP01–BP15 consolidation

The following are retained, but reclassified as historical consolidation records:
- `SALTWATER-STREAMLINED-BP01-15-SCOPE.md`;
- `BP01-15-GAMEPLAY-ACCEPTANCE-DASHBOARD.md`;
- `BP06-15-CONSOLIDATED-REQUIREMENTS-AND-ACCEPTANCE.md`;
- implementation reconciliations that use consolidated BP06–BP15 ownership.

Their source code, migrations, tests, test results and evidence are not deleted. They may support one or more original BP01–BP44 requirements only after an explicit requirement-to-implementation/test/evidence mapping identifies the receiving BP, exact criterion, dependency and current result.

The reduced 33-test suite is **supplementary historical evidence only**. It does not replace, waive, shrink or discharge the acceptance obligations of the 44 approved divisions. In particular, three passing consolidated BP06 tests do not establish completion of the full original BP06 specification or its PERS acceptance catalogue.

## 4. Status and completion rules

For every BP and every criterion, maintain separate states for:
- design/specification approval;
- implementation;
- test execution;
- verification;
- production activation.

Use only evidence that is current, reproducible and tied to the exact requirement, code, test, run and commit. A green workflow, existing code, a prior consolidated test, or a document statement does not automatically verify an entire BP.

Where the 44-division acceptance denominator or traceability is incomplete, report **UNVERIFIED / NOT YET RECONCILED**, not an invented percentage. Preserve partial, failed, blocked and untested results explicitly.

## 5. Required records reconciliation

The following records must agree with this decision:
1. Master blueprint and canonical BP01–BP44 division list.
2. Division specification register and BP01–BP44 completion dashboard.
3. All 44 division specification headers, ownership statements, dependencies and acceptance catalogues.
4. 52→44 crosswalk and whole-blueprint semantic audit.
5. Implementation sequence, dependency plan, approval packages and per-BP implementation reconciliations.
6. Test catalogue, CI workflow ownership, test evidence and current status links.
7. README, website documentation/navigation and any other project overview that describes the active BP structure.
8. Neon schema/migration inventory only as a read-only reconciliation; this decision does not authorise database changes.

Each record must preserve dated historical decisions while clearly identifying the current authority. Do not silently delete historical evidence or rewrite past decisions as though they never occurred.

## 6. Operational constraints

- Work directly on GitHub `main`; do not create branches or pull requests.
- Preserve Saltwater as a fictional, single-player police simulation and retain all approved Saltwater canon.
- Keep Neon PostgreSQL as the persistence platform and GitHub as source/specification/migration history.
- This blueprint restoration authorises documentation and repository reconciliation only. It does **not** authorise Neon schema changes, migrations, seeds, imports, uploads or production data writes.
- Continue to distinguish source-data readiness, disposable acceptance, production deployment and live gameplay readiness.

## 7. Initial verification baseline

At restoration:
- the repository contains all 44 division specification files;
- the source JSON contains 52 source divisions, 168 requirements and 60 tests;
- the crosswalk records all 228 source requirement/test IDs;
- the whole-blueprint semantic audit records specification-level coverage and ownership review as complete, while individual division approval and implementation/test/verification remain separate;
- BP02 and BP04 have previously recorded criterion-level acceptance;
- BP05 has a newer criterion audit of 38/49 verified, 3 partial, 6 externally blocked and 2 interagency items not evidenced;
- BP06–BP44 require a fresh 44-division requirement-to-test-to-implementation/evidence reconciliation. The 15-blueprint minimum-test results are not substitutes.

The initial repository head inspected for this restoration was `8f109db2945f710e047b0ab8d58ebd83e105c28a`. The restoration verification checkpoint immediately before this closeout update was `f39f9cbdaeefd6a657fe7ff3644e6b9e4d25af0f` on `main`.

## 8. Completion of restoration

The framework is restored when all controlling records point to BP01–BP44, all 44 division specifications are active rather than labelled superseded, the historical 15-blueprint records are clearly marked non-authoritative, and the status register/dashboard state the outstanding audit work honestly.

The structural restoration is complete: all 44 division specification files are present; BP06–BP09 have been reactivated as independent original divisions; the 15-division records are explicitly historical; the master, register, 44-division dashboard, crosswalk, README, website documentation and 44-entry website navigation point to BP01–BP44. A JavaScript syntax check passed for the updated website catalogue. The production Neon inventory was checked read-only and recorded in [the inventory report](../../implementation/neon-production-inventory-2026-12-01.md); no database changes were made.

The deeper division-by-division implementation, test and acceptance reconciliation remains ongoing. Structural restoration must not be confused with implementation completion.
