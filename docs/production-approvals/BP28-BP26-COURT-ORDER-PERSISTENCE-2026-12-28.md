# BP28 / BP26 — durable court-order dependency installation

**Approval reference:** `CHAT-AUTHORIZATION-2026-12-28-BP26-COMPLETE-INSTALL`  
**Scope:** global migration 0022 and BP28-owned court-proceeding persistence adapter  
**Target:** Neon project `misty-breeze-20463094`, production branch `br-still-cloud-bdvaw8u4`, database `neondb`  
**Repository:** `Joshuaogri/saltwater`, `main`

## Purpose

BP26 release must be backed by a unique BP28-issued bail/release order for the same person and case. A free-text authority reference must not release a custody episode. BP28 previously held court proceedings only in the player-interface session, so BP26 could not resolve a court order after a runtime restart.

## Exact change

- Add global migration `0022_bp28_court_proceeding_record_contract.sql`.
- Register `courts.court.proceeding` schema version 1, owned by BP-28, in BP38.
- Add `PostgresBP28CourtStore` using the existing BP38 canonical record store.
- Persist the proceeding, hearing, material, verdict, sentence and issued-order history as append-only canonical versions.
- Resolve an order only when exactly one current BP28 proceeding references it.
- Compose the durable BP28 store into the player runtime and BP26 release path.
- BP26 release accepts only a matching BP28 `BAIL` or `RELEASE` order, for the same case and person, issued no later than the release tick.
- BP29 remains the owner of sentence execution; BP26 does not duplicate court or corrections records.

## Production guardrails

- Exact Neon target must be verified before preflight and apply.
- Read-only preflight requires global version 21 (or already-installed 22), BP30 version 8, BP42 version 17, BP39 version 2, BP26 contracts 2, BP29 sentence contract 1, one facility, four cells, and zero custody episodes.
- Apply only global migration 0022; no other migration may be applied by this workflow.
- Maximum database growth: **1 MiB**.
- Maximum migration artifact size: **10 KiB**.
- Postflight must verify global version 22, BP28 court contract 1, BP29 contract 1, BP26 contracts 2, and unchanged BP30/BP42/BP39 owner ledgers.
- No court proceedings, court orders, custody episodes, arrests, detainees or person facts are seeded in production.
- No Vercel or Render operation is authorized or required.

This is fictional game-world persistence only. The migration installs a record contract; gameplay creates actual court proceedings and orders.
