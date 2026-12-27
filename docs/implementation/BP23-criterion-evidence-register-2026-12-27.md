# BP23 — Evidence Management Criterion Evidence Register

**Date:** 2026-12-27  
**Branch:** main  
**Implementation state:** 10/10 criteria pass in disposable PostgreSQL and focused CI.  
**Production state:** BP23 migrations are preflighted but not installed. Production-write approval is still required.

## Verification evidence

- [BP21–BP23 canonical record integration acceptance — run 52161778661](https://github.com/Joshuaogri/saltwater/actions/runs/52161778661): passed on commit `1f8888afc691c91aeb7f3a7fd9c40e4f5205e3df`. This run applies the BP23 BP38 contract to disposable PostgreSQL, applies BP42 migration 0013, runs the BP23 domain/store/player tests, and runs real PostgreSQL BP23 save/restore plus BP39 checkpoint/domain-owner validation. The canonical player help was also updated to expose the full accepted BP23 command set.
- [BP42 focused verification — run 52161778710](https://github.com/Joshuaogri/saltwater/actions/runs/52161778710): passed on the same commit. Includes BP23 field-level disclosure/court output, durable player-interface restart, source/scene/case access and transfer authorization tests.
- [BP21 production Neon migration preflight — run 52161464075](https://github.com/Joshuaogri/saltwater/actions/runs/52161464075): passed read-only. Global v14 is verified with only BP23 migration 0015 pending; BP42 v12/13 is verified with only BP23 migration 0013 pending; BP39 v1 is installed and verified.
- [Saltwater Neon migration preflight and parity — run 52161464059](https://github.com/Joshuaogri/saltwater/actions/runs/52161464059): passed read-only, including BP39 and the existing BP22 checkpoint/owner verification.

## Criterion results

| Criterion | Evidence | Disposable result |
|---|---|---|
| BP23-AT-01 — Stable exhibit identity and explicit source, scene and case links | Domain registration tests; BP42 source/scene/case authorization tests; BP38 durable record round-trip | PASS |
| BP23-AT-02 — Recovery time/tick, location, method, collector, condition, packaging and limitations | Recovery-context domain and durable PostgreSQL tests | PASS |
| BP23-AT-03 — Complete custody handovers with parties, time, purpose, condition and acknowledgement | Custody transfer, acceptance/rejection and player authorization tests | PASS |
| BP23-AT-04 — Versioned condition, packaging/seal, tampering, damage and exception history | Seal opening/resealing history, condition records, exception and correction tests | PASS |
| BP23-AT-05 — Authorised opening, sampling, testing, viewing and return with before/after condition | Access-action domain tests and BP42 player command tests | PASS |
| BP23-AT-06 — Digital originals, copies and derivatives distinguished by source references and hashes | SHA-256 validation, derivative lineage, hash-mismatch flag and durable round-trip tests | PASS |
| BP23-AT-07 — Authorised BP24 submission and linked returned report without changing exhibit identity | Authority-required forensic submission and report-linked return tests | PASS |
| BP23-AT-08 — BP27/BP28 authority, disclosure, court production, retention, holds and disposal | Field-limited disclosure/court output, version pinning, hold-blocked disposal and retention-history tests | PASS |
| BP23-AT-09 — Source-linked corrections and exceptions preserve prior values, actor, reason and time | Correction/exception tests plus BP38 append-only version-chain PostgreSQL acceptance | PASS |
| BP23-AT-10 — BP42 action/field controls, BP38 durable versions, BP39 checkpoint/owner validation and BP43 evidence | BP42 focused suite; BP38 PostgreSQL save/restore; BP39 checkpoint capture, domain manifest, owner validator and restore coordinator; this register | PASS |

## Production migration plan — read-only preflight

Production target: Neon project misty-breeze-20463094, branch br-still-cloud-bdvaw8u4 (production), database neondb.

| Migration | Artifact bytes | SHA-256 | Read-only plan SHA-256 |
|---|---:|---|---|
| Global BP23 contract 0015 | 2,357 | 40f231d2a098d486c87c8a23c4d61beb3487e746da784feca9f8badb9cb006cb | 214ca68e581c4be975ed743f52fac50dfa0b6c51c2e8581438ba5ecd9de2227b |
| BP42 permissions 0013 | 6,759 | 3e4731f7c202bf8b51cfac8f4d601fa625bacf62e7afb4af1b1c37fc0ae3ae0e | 6529449bed2737a5578c1a461fb6ef48c60e141b4f657f50fd9706c272735855 |

Preflight database size: **157,745,152 bytes (157.745 MB)**. Both plans reported PASS and no database writes. BP39 v1 is already installed. BP23-specific production checks confirmed: global v14, BP42 v12, BP39 v1; BP23 contract absent, BP42 migration 0013 absent, BP23 production checkpoint absent, and zero BP23 permission grants. The current permission catalogue has 98 active player allow grants and 16 gameplay grants. BP42 0013 will add 51 BP23-scoped grants, 8 shared BP38 canonical-record grants and 1 gameplay grant (60 rows total), for an expected post-install inventory of 158 active player allow grants and 17 gameplay grants. This is the expected pending state; no BP23 production changes have been made.

## Production completion gate

After explicit production-write approval, apply global migration 0015 and BP42 migration 0013 using the exact plan hashes above, verify the ledgers and 51 BP23-scoped plus 8 BP38 canonical-record plus 1 gameplay permission grants, capture a BP39 production checkpoint, and run:

- scripts/verify_bp22_neon_checkpoint.py
- scripts/verify_bp23_neon_checkpoint.py

The BP39 business_minimum gate is a separate BP04 business-registry issue (the current production business registry is empty). It must remain visible and must not be counted as a BP23 evidence-management failure.
