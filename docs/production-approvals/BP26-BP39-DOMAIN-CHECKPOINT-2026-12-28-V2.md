# BP26 / BP39 — production domain checkpoint V2

**Approval status:** APPROVED  
**Approval reference:** `CHAT-AUTHORIZATION-2026-12-28-BP26-COMPLETE-INSTALL`  
**Scope:** Capture and validate one new BP39 technical/domain checkpoint manifest after global migration 0022 and BP39 migration 0003.

## Exact production target

- Neon project: `misty-breeze-20463094`
- Branch: `production` (`br-still-cloud-bdvaw8u4`)
- Database: `neondb`
- Repository: `Joshuaogri/saltwater`, `main`

## Purpose

The earlier production domain checkpoint was captured at schema watermark 20, before global migrations 0021/0022. It is stale for the current BP26 runtime. This operation captures one replacement manifest at schema watermark 22, includes the registered BP28 court-proceeding and BP29 sentence-execution record types, and runs BP39 technical and domain-manifest validation.

BP39 migration 0003 now permits the explicitly defined opening world (tick 0, runtime state 0, no player, population 9,500, zero businesses) to pass the technical checkpoint gate. It does not waive the 10,000-business minimum once the world is running or a player is present.

## Exact operation

- Capture one new sw_runtime.checkpoint_manifest row using actor `npc-director:bp26-production-checkpoint`.
- Capture and validate its registered domain-record manifest.
- Verify two BP26 custody groups, one BP28 court-proceeding and one BP29 sentence-execution record group are present with zero records.
- Run sw_runtime.validate_checkpoint_manifest and require all technical gates to pass.
- Mark the new checkpoint `validated`.
- Do not alter, delete or rewrite earlier checkpoints.
- Do not seed any custody episode, handover offer, court proceeding, sentence execution, business, arrest or person record.

## Guardrails

- Read-only preflight requires global migration 22, BP30 8, BP42 17, BP39 3, BP26 contracts 2, BP28 contract 1 and BP29 contract 1.
- Current opening-world invariants must match exactly: runtime state 0, player absent, world tick 0, population 9,500, business count 0, custody/court/sentence records 0.
- Maximum database growth: **1 MiB**.
- One new checkpoint only; idempotent by approval reference.
- No Vercel or Render operation is authorized or required.

This is a fictional game-world recovery manifest. It captures the current empty opening-state domain inventory without inventing game-world business or custody records.
